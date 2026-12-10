// How an uploaded session maps onto the REDCap project.
//
// One REDCap record per participant (record_id = the ID the researchers hand out),
// with a repeating instrument holding one instance per session. The instance
// number is the session number (1, 2, 3, …).
//
// The data dictionary uploaded to REDCap is generated from FIELDS below
// (`npm run redcap:dictionary`), so this file is the single source of truth.

export const TESTS = [
  { id: "t1", label: "Test 1: Standing Balance, Eyes Open" },
  { id: "t2", label: "Test 2: Standing Balance, Eyes Closed" },
  { id: "t3", label: "Test 3: Tandem Stance, Eyes Open" },
  { id: "t4", label: "Test 4: Five Times Sit-to-Stand" },
  { id: "t5", label: "Test 5: Modified Timed Up and Go" },
];

export const TEST_STATUS = { completed: 1, skipped: 2, timed_out: 3 };
const STATUS_CHOICES = "1, Completed | 2, Skipped | 3, Not finished (Done never pressed)";

// [variable, type, label, extras]
export function fieldSpecs(instrument) {
  const specs = [
    { name: "record_id", form: "participant", type: "text", label: "Participant ID" },
    { name: "session_uuid", form: instrument, type: "text", label: "Session UUID (from the app)", annotation: "@READONLY" },
    { name: "session_number", form: instrument, type: "text", label: "Session number", validation: "integer" },
    { name: "session_start", form: instrument, type: "text", label: "Session start (UTC)", validation: "datetime_seconds_ymd" },
    { name: "session_end", form: instrument, type: "text", label: "Session end (UTC)", validation: "datetime_seconds_ymd" },
    { name: "session_timezone", form: instrument, type: "text", label: "Participant time zone" },
    { name: "session_finished", form: instrument, type: "yesno", label: "Participant reached the end of the session" },
    { name: "app_version", form: instrument, type: "text", label: "App version" },
    { name: "device_model", form: instrument, type: "text", label: "iPhone model" },
    { name: "headphones", form: instrument, type: "text", label: "Headphones" },
  ];
  for (const test of TESTS) {
    const header = test.label;
    specs.push(
      { name: `${test.id}_status`, form: instrument, type: "dropdown", label: "Status", choices: STATUS_CHOICES, section: header },
      { name: `${test.id}_attempts`, form: instrument, type: "text", label: "Attempts", validation: "integer" },
      { name: `${test.id}_duration`, form: instrument, type: "text", label: "Measured duration (s): start beep to end beep / Done", validation: "number" },
      { name: `${test.id}_airpods_samples`, form: instrument, type: "text", label: "AirPods samples", validation: "integer" },
      { name: `${test.id}_phone_samples`, form: instrument, type: "text", label: "iPhone samples", validation: "integer" },
      { name: `${test.id}_events`, form: instrument, type: "notes", label: "Event timeline (JSON: start press, countdown, beeps, Done)" },
      { name: `${test.id}_file`, form: instrument, type: "file", label: "Motion data (CSV)" },
    );
  }
  return specs;
}

/** "2026-12-03T14:05:09.123Z" → "2026-12-03 14:05:09" (UTC), REDCap's datetime_seconds_ymd. */
export function redcapDateTime(iso) {
  return new Date(iso).toISOString().slice(0, 19).replace("T", " ");
}

function measuredDuration(events) {
  const last = (kinds) => [...events].reverse().find((e) => kinds.includes(e.kind));
  const start = last(["start_beep"]);
  const end = last(["end_beep", "done_pressed"]);
  if (!start || !end) return "";
  const seconds = (new Date(end.time) - new Date(start.time)) / 1000;
  return seconds > 0 ? seconds.toFixed(2) : "";
}

/** The instance row for one session (files are uploaded separately). */
export function buildSessionRow(metadata, { instrument, instance }) {
  const row = {
    record_id: metadata.participantId,
    redcap_repeat_instrument: instrument,
    redcap_repeat_instance: String(instance),
    session_uuid: metadata.sessionUuid,
    session_number: String(instance),
    session_start: redcapDateTime(metadata.startDate),
    session_end: redcapDateTime(metadata.endDate),
    session_timezone: metadata.timeZone || "",
    session_finished: metadata.isComplete ? "1" : "0",
    app_version: metadata.appVersion || "",
    device_model: metadata.deviceModel || "",
    headphones: metadata.headphones || "",
  };
  for (const trial of metadata.trials) {
    const p = trial.testId;
    const events = trial.events || [];
    row[`${p}_status`] = String(TEST_STATUS[trial.status]);
    row[`${p}_attempts`] = String(trial.attempts ?? "");
    row[`${p}_duration`] = measuredDuration(events);
    row[`${p}_airpods_samples`] = String(trial.airpodsSamples ?? "");
    row[`${p}_phone_samples`] = String(trial.phoneSamples ?? "");
    row[`${p}_events`] = events.length ? JSON.stringify(events) : "";
  }
  return row;
}
