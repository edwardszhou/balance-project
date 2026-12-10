// Writes redcap/data_dictionary.csv from mapping.js. Upload it in REDCap under
// Project Setup → Data Dictionary, then enable "balance_session" as a repeating
// instrument (Project Setup → Enable optional modules → Repeating instruments).

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { config } from "../config.js";
import { fieldSpecs } from "./mapping.js";

const COLUMNS = [
  "Variable / Field Name", "Form Name", "Section Header", "Field Type", "Field Label",
  "Choices, Calculations, OR Slider Labels", "Field Note", "Text Validation Type OR Show Slider Number",
  "Text Validation Min", "Text Validation Max", "Identifier?", "Branching Logic (Show field only if...)",
  "Required Field?", "Custom Alignment", "Question Number (surveys only)", "Matrix Group Name",
  "Matrix Ranking?", "Field Annotation",
];

const quote = (value = "") => `"${String(value).replaceAll('"', '""')}"`;

const rows = fieldSpecs(config.redcap.instrument).map((f) =>
  [
    f.name, f.form, f.section, f.type, f.label, f.choices, "", f.validation,
    "", "", f.name === "record_id" ? "y" : "", "", "", "", "", "", "", f.annotation,
  ].map(quote).join(","),
);

const out = path.join(path.dirname(fileURLToPath(import.meta.url)), "data_dictionary.csv");
fs.writeFileSync(out, [COLUMNS.map(quote).join(","), ...rows].join("\n") + "\n");
console.log(`Wrote ${rows.length} fields to ${out}`);
