// Runs the mock REDCap API locally: npm run mock-redcap
import path from "node:path";
import { config as loadEnv } from "dotenv";
import { createMockRedcap } from "./app.js";

loadEnv();
const port = Number(process.env.MOCK_REDCAP_PORT || 8080);
const participants = (process.env.MOCK_REDCAP_PARTICIPANTS || "1001,1002,1003,test")
  .split(",").map((s) => s.trim()).filter(Boolean);

createMockRedcap({
  dir: path.resolve(process.env.MOCK_REDCAP_DIR || "./.local/mock-redcap"),
  token: process.env.MOCK_REDCAP_TOKEN || "local-dev-token",
  participants,
}).listen(port, () => {
  console.log(`Mock REDCap on http://localhost:${port}/api/ (participants: ${participants.join(", ")})`);
  console.log(`Inspect stored rows at http://localhost:${port}/debug/records`);
});
