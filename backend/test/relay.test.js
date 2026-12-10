// End-to-end test of the relay against the mock REDCap and a local Mongo.
// Requires `docker compose up -d`. Run with `npm test`.

import { after, before, describe, test } from "node:test";
import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { MongoClient } from "mongodb";
import { createMockRedcap } from "../mock-redcap/app.js";
import { RedcapClient } from "../redcap/client.js";
import { createRelayApp } from "../relay/app.js";
import { Forwarder } from "../relay/forwarder.js";

const TOKEN = "test-token";
const INSTRUMENT = "balance_session";
const quiet = { info() {}, warn() {}, error() {} };

let tmp, mongo, sessions, mockServer, relayServer, relayUrl, mockUrl, forwarder, redcapUp;

function listen(app) {
  return new Promise((resolve) => {
    const server = app.listen(0, "127.0.0.1", () => resolve(server));
  });
}

function metadata(overrides = {}) {
  const start = new Date("2026-12-03T14:00:00.000Z");
  const at = (s) => new Date(start.getTime() + s * 1000).toISOString();
  return {
    sessionUuid: crypto.randomUUID().toUpperCase(),
    participantId: "1001",
    startDate: at(0),
    endDate: at(300),
    timeZone: "America/New_York",
    isComplete: true,
    appVersion: "1.0 (1)",
    deviceModel: "iPhone16,1",
    headphones: "AirPods Pro",
    trials: [
      {
        testId: "t1", number: 1, name: "Standing Balance: Eyes Open", status: "completed", attempts: 1,
        airpodsSamples: 750, phoneSamples: 3000,
        events: [
          { kind: "start_pressed", time: at(10), attempt: 1 },
          { kind: "start_beep", time: at(30), attempt: 1 },
          { kind: "end_beep", time: at(60), attempt: 1 },
        ],
      },
      {
        testId: "t4", number: 4, name: "Five Times Sit-to-Stand", status: "completed", attempts: 2,
        events: [
          { kind: "start_beep", time: at(100), attempt: 1 },
          { kind: "timeout", time: at(130), attempt: 1 },
          { kind: "start_beep", time: at(150), attempt: 2 },
          { kind: "done_pressed", time: at(162.5), attempt: 2 },
        ],
      },
      { testId: "t2", number: 2, name: "Standing Balance: Eyes Closed", status: "skipped", attempts: 0, events: [] },
    ],
    ...overrides,
  };
}

function post(meta, files = { t1: "source,timestamp\nairpods,1\n", t4: "source,timestamp\nphone,2\n" }) {
  const form = new FormData();
  form.append("metadata", JSON.stringify(meta));
  for (const [name, csv] of Object.entries(files)) form.append(name, new Blob([csv], { type: "text/csv" }), `${name}.csv`);
  return fetch(`${relayUrl}/sessions`, { method: "POST", body: form });
}

async function redcapRows(record) {
  return (await fetch(`${mockUrl}/debug/records`).then((r) => r.json())).filter((r) => r.record_id === record);
}

before(async () => {
  tmp = await fs.mkdtemp(path.join(os.tmpdir(), "balance-relay-"));
  mongo = new MongoClient(process.env.BALANCE_MONGO_URL || "mongodb://localhost:27018", { serverSelectionTimeoutMS: 3000 });
  await mongo.connect();
  const db = mongo.db(`balance_track_test_${Date.now()}`);
  sessions = db.collection("sessions");

  mockServer = await listen(createMockRedcap({ dir: path.join(tmp, "redcap"), token: TOKEN, participants: ["1001", "1002"] }));
  mockUrl = `http://127.0.0.1:${mockServer.address().port}`;

  // Lets a test take REDCap "offline" without stopping the server.
  redcapUp = true;
  const flakyFetch = (url, init) => (redcapUp ? fetch(url, init) : Promise.reject(new Error("connect ECONNREFUSED")));

  forwarder = new Forwarder({
    sessions,
    redcap: new RedcapClient({ url: `${mockUrl}/api`, token: TOKEN, fetchImpl: flakyFetch }),
    instrument: INSTRUMENT,
    storageDir: path.join(tmp, "storage"),
    log: quiet,
  });
  relayServer = await listen(createRelayApp({ sessions, forwarder, storageDir: path.join(tmp, "storage"), log: quiet }));
  relayUrl = `http://127.0.0.1:${relayServer.address().port}`;
});

after(async () => {
  relayServer?.close();
  mockServer?.close();
  await sessions?.db.dropDatabase();
  await mongo?.close();
  await fs.rm(tmp, { recursive: true, force: true });
});

describe("participant login", () => {
  test("known ID returns the next session number", async () => {
    const res = await fetch(`${relayUrl}/participants/1002`);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { participantId: "1002", nextSessionNumber: 1 });
  });

  test("unknown ID is 404", async () => {
    assert.equal((await fetch(`${relayUrl}/participants/9999`)).status, 404);
  });
});

describe("session upload", () => {
  let first;

  test("is forwarded to REDCap as instance 1 with fields and files", async () => {
    first = metadata();
    const res = await post(first);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { status: "forwarded", sessionNumber: 1 });

    const [row] = (await redcapRows("1001")).filter((r) => r.redcap_repeat_instrument === INSTRUMENT);
    assert.equal(row.redcap_repeat_instance, "1");
    assert.equal(row.session_uuid, first.sessionUuid.toUpperCase());
    assert.equal(row.session_start, "2026-12-03 14:00:00");
    assert.equal(row.session_end, "2026-12-03 14:05:00");
    assert.equal(row.t1_status, "1");
    assert.equal(row.t1_duration, "30.00");
    assert.equal(row.t2_status, "2");
    assert.equal(row.t4_attempts, "2");
    assert.equal(row.t4_duration, "12.50"); // last start beep → Done
    assert.equal(row.t1_file, "1001_s1_t1.csv");
    assert.equal(row.balance_session_complete, "2");

    const csv = await fetch(`${mockUrl}/api`, {
      method: "POST",
      body: new URLSearchParams({ token: TOKEN, content: "file", action: "export", record: "1001", field: "t4_file", repeat_instance: "1" }),
    }).then((r) => r.text());
    assert.equal(csv, "source,timestamp\nphone,2\n");
  });

  test("re-uploading the same session does not create a duplicate", async () => {
    const res = await post(first);
    assert.equal(res.status, 200);
    assert.equal((await res.json()).sessionNumber, 1);
    assert.equal((await redcapRows("1001")).filter((r) => r.redcap_repeat_instrument === INSTRUMENT).length, 1);
  });

  test("the next session becomes instance 2", async () => {
    const res = await post(metadata());
    assert.equal((await res.json()).sessionNumber, 2);
    const login = await fetch(`${relayUrl}/participants/1001`).then((r) => r.json());
    assert.equal(login.nextSessionNumber, 3);
  });

  test("unknown participant is rejected", async () => {
    const res = await post(metadata({ participantId: "nobody" }));
    assert.equal(res.status, 404);
  });

  test("invalid metadata is rejected", async () => {
    const res = await post(metadata({ trials: [{ testId: "t9", status: "completed" }] }));
    assert.equal(res.status, 400);
  });

  test("while REDCap is down the session is queued, then forwarded by the retry loop", async () => {
    redcapUp = false;
    const meta = metadata({ participantId: "1002" });
    const res = await post(meta);
    assert.equal(res.status, 202);
    assert.deepEqual(await res.json(), { status: "queued", sessionNumber: null });
    assert.equal((await sessions.findOne({ _id: meta.sessionUuid.toLowerCase() })).status, "pending");

    redcapUp = true;
    await forwarder.retryPending();
    const doc = await sessions.findOne({ _id: meta.sessionUuid.toLowerCase() });
    assert.equal(doc.status, "forwarded");
    assert.equal(doc.redcapInstance, 1);
    assert.equal((await redcapRows("1002")).find((r) => r.redcap_repeat_instance === "1").t1_file, "1002_s1_t1.csv");
  });
});
