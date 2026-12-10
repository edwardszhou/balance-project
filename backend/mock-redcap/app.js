// A small stand-in for the REDCap API, for local development and tests until
// NYU provides a REDCap development project. It implements only what the relay
// uses: record export/import (flat JSON, repeating instruments) and file import/export.
//
// Data is kept in <dir>/db.json, uploaded files in <dir>/files/.

import express from "express";
import fs from "node:fs";
import path from "node:path";
import multer from "multer";

export function createMockRedcap({ dir, token, participants = [] }) {
  fs.mkdirSync(path.join(dir, "files"), { recursive: true });
  const dbPath = path.join(dir, "db.json");
  const db = fs.existsSync(dbPath) ? JSON.parse(fs.readFileSync(dbPath, "utf8")) : { rows: [] };
  const persist = () => fs.writeFileSync(dbPath, JSON.stringify(db, null, 2));

  const key = (r) => `${r.record_id}|${r.redcap_repeat_instrument || ""}|${r.redcap_repeat_instance || ""}`;
  const find = (r) => db.rows.find((x) => key(x) === key(r));

  for (const id of participants) {
    if (!find({ record_id: id })) db.rows.push({ record_id: id, redcap_repeat_instrument: "", redcap_repeat_instance: "" });
  }
  persist();

  const app = express();
  const upload = multer({ dest: path.join(dir, "incoming") });
  const fail = (res, status, error) => res.status(status).json({ error });
  const list = (value) => (Array.isArray(value) ? value : typeof value === "string" && value ? value.split(",") : []);

  app.get("/debug/records", (req, res) => res.json(db.rows));

  app.post("/api", express.urlencoded({ extended: true, limit: "20mb" }), upload.single("file"), (req, res) => {
    const p = req.body || {};
    if (p.token !== token) return fail(res, 403, "You do not have permissions to use the API");

    if (p.content === "version") return res.type("text").send("14.0.0-mock");

    if (p.content === "record" && p.data !== undefined) {
      let rows;
      try {
        rows = JSON.parse(p.data);
      } catch {
        return fail(res, 400, "The data being imported is not formatted correctly");
      }
      const records = new Set();
      for (const incoming of rows) {
        if (!incoming.record_id) return fail(res, 400, "record_id is required");
        const target = find(incoming);
        if (target) {
          // overwriteBehavior=normal: blank values don't overwrite
          for (const [k, v] of Object.entries(incoming)) if (v !== "" && v != null) target[k] = v;
        } else {
          db.rows.push({ redcap_repeat_instrument: "", redcap_repeat_instance: "", ...incoming });
        }
        records.add(incoming.record_id);
      }
      persist();
      return res.json({ count: records.size });
    }

    if (p.content === "record") {
      const ids = list(p.records);
      const fields = list(p.fields);
      const meta = ["record_id", "redcap_repeat_instrument", "redcap_repeat_instance"];
      const rows = db.rows
        .filter((r) => !ids.length || ids.includes(r.record_id))
        .map((r) => (fields.length ? Object.fromEntries([...meta, ...fields].map((f) => [f, r[f] ?? ""])) : r));
      return res.json(rows);
    }

    if (p.content === "file") {
      const instance = p.repeat_instance || "1";
      const row = db.rows.find(
        (r) => r.record_id === p.record && String(r.redcap_repeat_instance) === String(instance) && r.redcap_repeat_instrument,
      );
      if (!row) return fail(res, 400, `The record '${p.record}' (instance ${instance}) does not exist`);
      const stored = path.join(dir, "files", `${p.record}__${instance}__${p.field}`);

      if (p.action === "import") {
        if (!req.file) return fail(res, 400, "No valid file was uploaded");
        fs.renameSync(req.file.path, stored);
        row[p.field] = req.file.originalname;
        persist();
        return res.status(200).send("");
      }
      if (p.action === "export") {
        if (!fs.existsSync(stored)) return fail(res, 400, "There is no file to download for this record");
        return res.type("text/csv").send(fs.readFileSync(stored));
      }
    }

    return fail(res, 400, `Unsupported request in mock REDCap (content=${p.content}, action=${p.action})`);
  });

  return app;
}
