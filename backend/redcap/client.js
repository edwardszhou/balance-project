// Minimal REDCap API client: the calls the relay needs and nothing else.
// API reference: <your REDCap>/api/help/ (e.g. "Export Records", "Import Records", "Import a File").

import fs from "node:fs/promises";
import path from "node:path";

export class RedcapError extends Error {
  constructor(message, { status, retryable }) {
    super(message);
    this.name = "RedcapError";
    this.status = status;
    // Network failures and 5xx are worth retrying; 4xx (bad token, bad field) are not.
    this.retryable = retryable;
  }
}

export class RedcapClient {
  constructor({ url, token, timeoutMs = 30_000, fetchImpl = fetch }) {
    if (!url) throw new Error("REDCap API URL is required");
    if (!token) throw new Error("REDCap API token is required");
    this.url = url;
    this.token = token;
    this.timeoutMs = timeoutMs;
    this.fetch = fetchImpl;
  }

  /** All rows for one record (the record row plus one row per repeating instance). */
  async exportRecord(recordId, fields = []) {
    const params = { content: "record", action: "export", type: "flat", "records[0]": recordId };
    fields.forEach((field, i) => (params[`fields[${i}]`] = field));
    return this.#send(new URLSearchParams(this.#base(params)));
  }

  /** Imports flat rows. Blank values never overwrite existing data. */
  async importRecords(rows) {
    const params = {
      content: "record",
      action: "import",
      type: "flat",
      overwriteBehavior: "normal",
      forceAutoNumber: "false",
      returnContent: "count",
      data: JSON.stringify(rows),
    };
    return this.#send(new URLSearchParams(this.#base(params)));
  }

  /** Uploads a file into a File Upload field of a repeating instance. */
  async importFile({ record, field, repeatInstance, filePath, fileName }) {
    const form = new FormData();
    for (const [key, value] of Object.entries(this.#base({ content: "file", action: "import", record, field }))) {
      form.append(key, value);
    }
    if (repeatInstance) form.append("repeat_instance", String(repeatInstance));
    const bytes = await fs.readFile(filePath);
    form.append("file", new Blob([bytes], { type: "text/csv" }), fileName || path.basename(filePath));
    return this.#send(form);
  }

  #base(params) {
    return { token: this.token, format: "json", returnFormat: "json", ...params };
  }

  async #send(body) {
    let response;
    try {
      response = await this.fetch(this.url, {
        method: "POST",
        body,
        headers: { Accept: "application/json" },
        signal: AbortSignal.timeout(this.timeoutMs),
      });
    } catch (err) {
      throw new RedcapError(`REDCap unreachable: ${err.message}`, { status: 0, retryable: true });
    }

    const text = await response.text();
    let json = null;
    try {
      json = text ? JSON.parse(text) : null;
    } catch {
      // File import returns an empty body; anything else non-JSON is reported below.
    }

    if (!response.ok) {
      const message = json?.error || text.slice(0, 300) || response.statusText;
      throw new RedcapError(`REDCap ${response.status}: ${message}`, {
        status: response.status,
        retryable: response.status >= 500 || response.status === 429,
      });
    }
    return json;
  }
}
