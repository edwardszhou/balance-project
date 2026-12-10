// Validates the `metadata` part the app sends with each session upload
// (see ios/BalanceProject/Services/RelayClient.swift, UploadMetadata).

import { TESTS, TEST_STATUS } from "../redcap/mapping.js";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// REDCap record names: keep to letters, digits, spaces, underscores and hyphens.
export const PARTICIPANT_ID = /^[A-Za-z0-9 _-]{1,64}$/;
const TEST_IDS = new Set(TESTS.map((t) => t.id));
const EVENT_KINDS = new Set(["start_pressed", "countdown_start", "start_beep", "end_beep", "done_pressed", "timeout", "skipped"]);

const isDate = (v) => typeof v === "string" && !Number.isNaN(Date.parse(v));

export function validateMetadata(m) {
  const errors = [];
  if (!m || typeof m !== "object") return ["metadata must be a JSON object"];

  if (!UUID.test(m.sessionUuid || "")) errors.push("sessionUuid must be a UUID");
  if (!PARTICIPANT_ID.test(m.participantId || "")) errors.push("participantId is missing or has invalid characters");
  if (!isDate(m.startDate)) errors.push("startDate must be an ISO date");
  if (!isDate(m.endDate)) errors.push("endDate must be an ISO date");
  if (typeof m.isComplete !== "boolean") errors.push("isComplete must be a boolean");
  if (!Array.isArray(m.trials) || m.trials.length > TESTS.length) {
    errors.push(`trials must be an array of at most ${TESTS.length}`);
    return errors;
  }

  const seen = new Set();
  m.trials.forEach((t, i) => {
    const where = `trials[${i}]`;
    if (!TEST_IDS.has(t?.testId)) return errors.push(`${where}.testId must be one of ${[...TEST_IDS].join(", ")}`);
    if (seen.has(t.testId)) errors.push(`${where}.testId ${t.testId} appears twice`);
    seen.add(t.testId);
    if (!(t.status in TEST_STATUS)) errors.push(`${where}.status must be one of ${Object.keys(TEST_STATUS).join(", ")}`);
    if (!Array.isArray(t.events ?? [])) errors.push(`${where}.events must be an array`);
    for (const e of t.events ?? []) {
      if (!EVENT_KINDS.has(e?.kind) || !isDate(e?.time)) {
        errors.push(`${where}.events has an invalid entry`);
        break;
      }
    }
  });
  return errors;
}
