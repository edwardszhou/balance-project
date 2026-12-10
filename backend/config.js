import path from "node:path";
import { config as loadEnv } from "dotenv";

loadEnv();

const env = process.env;

export const config = {
  port: Number(env.PORT || 3000),

  // Local database only (docker compose, port 27018). The old shared MONGO_DSN and
  // any generic MONGO_URL in the shell are deliberately not read.
  mongoUrl: env.BALANCE_MONGO_URL || "mongodb://localhost:27018",
  dbName: env.BALANCE_DB_NAME || "balance_track",

  storageDir: path.resolve(env.STORAGE_DIR || "./.local/storage"),
  keepFilesAfterForward: env.KEEP_FILES_AFTER_FORWARD === "true",

  redcap: {
    url: env.REDCAP_API_URL || "http://localhost:8080/api/",
    token: env.REDCAP_API_TOKEN || "local-dev-token",
    instrument: env.REDCAP_INSTRUMENT || "balance_session",
  },

  appApiKey: env.APP_API_KEY || "",
  retryIntervalMs: Number(env.RETRY_INTERVAL_MS || 60_000),
};
