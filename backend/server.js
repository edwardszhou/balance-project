// Balance Track relay: receives sessions from the app, keeps them in a local
// database until REDCap has them, and holds the REDCap API token.
//
// Local:  docker compose up -d   (Mongo)
//         npm run mock-redcap     (fake REDCap on :8080, until NYU provides a dev project)
//         npm run dev
// Production will run on NYU-hosted infrastructure behind HTTPS.

import { MongoClient } from "mongodb";
import { config } from "./config.js";
import { RedcapClient } from "./redcap/client.js";
import { createRelayApp } from "./relay/app.js";
import { Forwarder } from "./relay/forwarder.js";

async function start() {
  const mongo = new MongoClient(config.mongoUrl, { serverSelectionTimeoutMS: 5000 });
  await mongo.connect();
  const db = mongo.db(config.dbName);
  const sessions = db.collection("sessions");
  await sessions.createIndex({ status: 1, receivedAt: 1 });
  await sessions.createIndex({ participantId: 1 });
  console.log(`Connected to ${config.mongoUrl}/${config.dbName}`);

  const forwarder = new Forwarder({
    sessions,
    redcap: new RedcapClient({ url: config.redcap.url, token: config.redcap.token }),
    instrument: config.redcap.instrument,
    storageDir: config.storageDir,
    keepFiles: config.keepFilesAfterForward,
  });

  const app = createRelayApp({ sessions, forwarder, storageDir: config.storageDir, appApiKey: config.appApiKey });

  setInterval(() => forwarder.retryPending().catch((err) => console.warn(`retry loop: ${err.message}`)), config.retryIntervalMs);
  forwarder.retryPending().catch(() => {});

  app.listen(config.port, () => {
    console.log(`Balance Track relay on :${config.port} → REDCap ${config.redcap.url}`);
  });
}

start().catch((err) => {
  console.error(err);
  process.exit(1);
});
