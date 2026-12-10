# Balance Project
Using AirPods to detect balance changes.

The participant app is **Balance Track**: a guided, voice-led session of five balance
tests whose recordings upload automatically to the study's REDCap project.

```
iPhone app ──HTTPS──▶ relay (backend/) ──REDCap API──▶ NYU REDCap
                         │
                         └── local MongoDB: upload log + files waiting for REDCap
```

## Building the iOS App Locally

### Requirements:
* macOs with Xcode installed
* iPhone running iOS 18.6 or later (connected to Mac via cable)
* AirPods Pro 2 or 3 (connected to iPhone via Bluetooth)
* Apple Developer account

### Build Steps: 
1. Clone the repository from GitHub.
2. Open ios/BalanceProject.xcodeproj in Xcode.
3. Select your connected iPhone as run destination (top middle of window): \
`Balance Project > Your iPhone`
4. Select project in navigator (left sidebar), then find **Targets → Signing & Capabilities**
5. Check automatically manage signing, and click **Team → Add an Account** and add your Apple account as a team. \
If necessary, change your bundle identifier to be unique.
6. Run app (`Cmd + R`) to build the app on your iPhone
7. On your iPhone, navigate to **Settings → General → VPN & Device Management** and trust the developer account.

## Launching the Data Analysis Portal

### Setup:
```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

### Run:
```bash
streamlit run app.py
```

## Voice prompts

The app plays the recorded clips in `ios/BalanceProject/Resources/Voice2/`. Their
`voice_clips.json` maps each clip id to a recording, or a slice of one (`start`/`end` in
seconds), and holds the `marks` the app syncs to: the countdown numbers, the beep times
that are logged for analysis, and the ear-check beeps inside `Welcome.mp3`. When a
recording is replaced, re-measure its splice points and marks. The order clips play in is in
`ios/BalanceProject/Session/TestDefinitions.swift`.

The only clip still taken from the older generated set is `retry_no_done.m4a` in
`Resources/Voice/`, which `generate_voice.py` renders from `voice_script.json`:

```bash
# Placeholder clips with the macOS voice (free, offline)
python3 scripts/voice/generate_voice.py
# Final clips with a neural voice; only changed lines re-render
OPENAI_API_KEY=... python3 scripts/voice/generate_voice.py --provider openai --voice sage --force
```
Requires `ffmpeg` (`brew install ffmpeg`). Clips are trimmed and loudness-normalized.

## Relay backend + REDCap

The relay holds the REDCap API token so it never ships inside the app. For now it runs
locally with its own MongoDB; it will move to NYU-hosted infrastructure (behind HTTPS).

```bash
cd backend
cp .env.example .env
npm install
docker compose up -d        # local MongoDB on port 27018
npm run mock-redcap         # fake REDCap on :8080 (participants 1001, 1002, 1003, test)
npm run dev                 # relay on :3000
npm test                    # end-to-end tests (needs the docker Mongo)
```

Point the app at the relay with `BalanceRelayURL` in `ios/BalanceProject/Info.plist`
(`http://localhost:3000` works in the Simulator; on a phone use your Mac's LAN IP).

**Setting up the real REDCap project:** upload `backend/redcap/data_dictionary.csv`
(regenerate with `npm run redcap:dictionary`), enable `balance_session` as a repeating
instrument, add each participant's ID as a record, and create an API token with
import/export rights. Put the API URL and token in `backend/.env`.

The old free-recording server (`/app-sessions`, `/optitrack-sessions` on the shared
MongoDB) is kept as `npm run legacy`; Balance Track does not use it.
