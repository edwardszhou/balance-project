// The relay's HTTP API for the iOS app.
//
//   GET  /participants/:id   login check → { participantId, nextSessionNumber } or 404
//   POST /sessions           multipart: `metadata` (JSON) + one CSV per test (t1 … t5)
//                            200 { status: "forwarded", sessionNumber }  in REDCap now
//                            202 { status: "queued", sessionNumber: null } stored; REDCap retried later
//
// The REDCap API token lives only here, never in the app.

import express from "express";
import fs from "node:fs/promises";
import path from "node:path";
import multer from "multer";
import { TESTS } from "../redcap/mapping.js";
import { PARTICIPANT_ID, validateMetadata } from "./validate.js";

const MAX_FILE_BYTES = 50 * 1024 * 1024;

export function createRelayApp({ sessions, forwarder, storageDir, appApiKey, log = console }) {
  const app = express();
  const incoming = path.join(storageDir, "incoming");
  const upload = multer({
    dest: incoming,
    limits: { fileSize: MAX_FILE_BYTES, files: TESTS.length, fields: 1, fieldSize: 2 * 1024 * 1024 },
  }).fields(TESTS.map((t) => ({ name: t.id, maxCount: 1 })));

  app.get("/health", (req, res) => res.json({ ok: true }));

  app.use((req, res, next) => {
    if (appApiKey && req.get("X-API-Key") !== appApiKey) {
      return res.status(401).json({ message: "Missing or invalid API key." });
    }
    next();
  });

  app.get("/participants/:id", async (req, res) => {
    const id = req.params.id.trim();
    if (!PARTICIPANT_ID.test(id)) return res.status(404).json({ message: "Unknown participant ID." });
    try {
      const participant = await forwarder.participant(id);
      if (!participant) return res.status(404).json({ message: "Unknown participant ID." });
      res.json(participant);
    } catch (err) {
      log.warn?.(`participant lookup failed: ${err.message}`);
      res.status(503).json({ message: "The study database is unavailable. Please try again later." });
    }
  });

  app.post("/sessions", (req, res) => {
    upload(req, res, async (uploadErr) => {
      const files = Object.values(req.files || {}).flat();
      const discard = () => Promise.all(files.map((f) => fs.rm(f.path, { force: true })));

      if (uploadErr) {
        await discard();
        return res.status(400).json({ message: `Upload rejected: ${uploadErr.message}` });
      }

      let metadata;
      try {
        metadata = JSON.parse(req.body?.metadata ?? "");
      } catch {
        await discard();
        return res.status(400).json({ message: "metadata must be valid JSON" });
      }
      const errors = validateMetadata(metadata);
      if (errors.length) {
        await discard();
        return res.status(400).json({ message: errors.join("; ") });
      }

      const id = metadata.sessionUuid.toLowerCase();
      try {
        // Same session uploaded again (the app retried after a lost response).
        const existing = await sessions.findOne({ _id: id });
        if (existing) {
          await discard();
          return existing.status === "forwarded"
            ? res.json({ status: "forwarded", sessionNumber: existing.redcapInstance })
            : res.status(202).json({ status: "queued", sessionNumber: null });
        }

        // Reject unknown participants up front when REDCap can tell us; if REDCap is
        // down, accept and let the forwarder sort it out later.
        try {
          if (!(await forwarder.participant(metadata.participantId))) {
            await discard();
            return res.status(404).json({ message: "Unknown participant ID." });
          }
        } catch (err) {
          log.warn?.(`participant check skipped, REDCap unavailable: ${err.message}`);
        }

        const dir = forwarder.sessionDir(id);
        await fs.mkdir(dir, { recursive: true });
        const stored = {};
        for (const file of files) {
          const name = `${file.fieldname}.csv`;
          await fs.rename(file.path, path.join(dir, name));
          stored[file.fieldname] = name;
        }

        const doc = {
          _id: id,
          participantId: metadata.participantId,
          metadata,
          files: stored,
          status: "pending",
          attempts: 0,
          receivedAt: new Date(),
        };
        await sessions.insertOne(doc);

        try {
          const instance = await forwarder.forward(doc);
          res.json({ status: "forwarded", sessionNumber: instance });
        } catch {
          // Stored safely; the retry loop will forward it.
          res.status(202).json({ status: "queued", sessionNumber: null });
        }
      } catch (err) {
        await discard();
        log.error?.(`failed to store session ${id}: ${err.stack || err}`);
        res.status(500).json({ message: "Could not store the session. Please try again." });
      }
    });
  });

  return app;
}
