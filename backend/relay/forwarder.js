// Moves stored sessions into REDCap.
//
// Safe to run more than once for the same session: the instance is found by its
// session_uuid, so a retry after a partial failure updates the same instance
// instead of creating a duplicate.

import fs from "node:fs/promises";
import path from "node:path";
import { buildSessionRow } from "../redcap/mapping.js";

export class Forwarder {
  constructor({ sessions, redcap, instrument, storageDir, keepFiles = false, log = console }) {
    this.sessions = sessions; // Mongo collection
    this.redcap = redcap;
    this.instrument = instrument;
    this.storageDir = storageDir;
    this.keepFiles = keepFiles;
    this.log = log;
    // Serialize forwarding so two sessions for one participant can't claim the same instance.
    this.queue = Promise.resolve();
  }

  sessionDir(uuid) {
    return path.join(this.storageDir, "sessions", uuid);
  }

  /** Participant lookup used by the login screen. Returns null when the ID is unknown. */
  async participant(participantId) {
    const rows = await this.redcap.exportRecord(participantId, ["record_id", "session_uuid"]);
    if (!rows?.length) return null;
    return { participantId, nextSessionNumber: this.#maxInstance(rows) + 1 };
  }

  forward(doc) {
    const run = this.queue.then(() => this.#forward(doc));
    this.queue = run.catch(() => {});
    return run;
  }

  /** Retries every session still waiting for REDCap. */
  async retryPending() {
    const pending = await this.sessions.find({ status: "pending" }).sort({ receivedAt: 1 }).toArray();
    for (const doc of pending) {
      try {
        await this.forward(doc);
      } catch (err) {
        if (err.retryable === false) continue; // already recorded on the doc
        break; // REDCap is down; try again next interval
      }
    }
  }

  async #forward(doc) {
    const { metadata } = doc;
    const id = doc._id;
    try {
      const rows = await this.redcap.exportRecord(metadata.participantId, ["record_id", "session_uuid"]);
      if (!rows?.length) {
        const err = new Error(`Participant ${metadata.participantId} is not in REDCap`);
        err.retryable = false;
        throw err;
      }

      const existing = rows.find(
        (r) => r.redcap_repeat_instrument === this.instrument && r.session_uuid === metadata.sessionUuid,
      );
      const instance = existing ? Number(existing.redcap_repeat_instance) : this.#maxInstance(rows) + 1;

      // Claim the instance first (with session_uuid) so a retry finds it.
      await this.redcap.importRecords([buildSessionRow(metadata, { instrument: this.instrument, instance })]);

      for (const [testId, fileName] of Object.entries(doc.files || {})) {
        await this.redcap.importFile({
          record: metadata.participantId,
          field: `${testId}_file`,
          repeatInstance: instance,
          filePath: path.join(this.sessionDir(id), fileName),
          fileName: `${metadata.participantId}_s${instance}_${testId}.csv`,
        });
      }

      await this.redcap.importRecords([{
        record_id: metadata.participantId,
        redcap_repeat_instrument: this.instrument,
        redcap_repeat_instance: String(instance),
        [`${this.instrument}_complete`]: "2",
      }]);

      await this.sessions.updateOne(
        { _id: id },
        { $set: { status: "forwarded", redcapInstance: instance, forwardedAt: new Date(), lastError: null }, $inc: { attempts: 1 } },
      );
      if (!this.keepFiles) await fs.rm(this.sessionDir(id), { recursive: true, force: true });
      this.log.info?.(`session ${id} → REDCap record ${metadata.participantId} instance ${instance}`);
      return instance;
    } catch (err) {
      const status = err.retryable === false ? "failed" : "pending";
      await this.sessions.updateOne(
        { _id: id },
        { $set: { status, lastError: err.message, lastAttemptAt: new Date() }, $inc: { attempts: 1 } },
      );
      this.log.warn?.(`session ${id} not forwarded (${status}): ${err.message}`);
      throw err;
    }
  }

  #maxInstance(rows) {
    return rows
      .filter((r) => r.redcap_repeat_instrument === this.instrument)
      .reduce((max, r) => Math.max(max, Number(r.redcap_repeat_instance) || 0), 0);
  }
}
