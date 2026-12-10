#!/usr/bin/env python3
"""Render the Balance Track voice prompts to audio clips.

Reads   ios/BalanceProject/Resources/Voice/voice_script.json
Writes  ios/BalanceProject/Resources/Voice/<clip id>.m4a   (AAC, mono, 44.1 kHz)
Caches  scripts/voice/manifest.json   (text hash per clip, so only changed clips re-render)

Providers
  say         macOS built-in voice. Free, offline; use for placeholder/dev clips.
  openai      OpenAI TTS (needs OPENAI_API_KEY).
  elevenlabs  ElevenLabs TTS (needs ELEVENLABS_API_KEY and --voice <voice id>).

Every clip is post-processed with ffmpeg: leading/trailing silence trimmed and
loudness normalized to -16 LUFS, so all prompts play at the same volume.

Examples
  python3 scripts/voice/generate_voice.py                       # placeholders with `say`
  python3 scripts/voice/generate_voice.py --provider openai --voice sage --force
  python3 scripts/voice/generate_voice.py --only t2_done t3_done
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
VOICE_DIR = REPO / "ios" / "BalanceProject" / "Resources" / "Voice"
SCRIPT_PATH = VOICE_DIR / "voice_script.json"
MANIFEST_PATH = Path(__file__).resolve().parent / "manifest.json"

DEFAULT_VOICES = {"say": "Samantha", "openai": "sage", "elevenlabs": None}


def clip_hash(text: str, provider: str, voice: str | None, rate: float) -> str:
    key = json.dumps([text, provider, voice, rate], ensure_ascii=False)
    return hashlib.sha256(key.encode()).hexdigest()[:16]


# ---------------------------------------------------------------- providers

def render_say(text: str, voice: str, rate: float, out_wav: Path) -> None:
    words_per_minute = str(int(175 * rate))
    aiff = out_wav.with_suffix(".aiff")
    subprocess.run(["say", "-v", voice, "-r", words_per_minute, "-o", str(aiff), text], check=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(aiff), str(out_wav)], check=True)


def render_openai(text: str, voice: str, rate: float, out_wav: Path) -> None:
    key = os.environ.get("OPENAI_API_KEY") or sys.exit("OPENAI_API_KEY is not set")
    body = {
        "model": "gpt-4o-mini-tts",
        "voice": voice,
        "input": text,
        "response_format": "wav",
        "speed": rate,
        "instructions": "Calm, warm, clear and unhurried. You are guiding an older adult through a balance test at home.",
    }
    req = urllib.request.Request(
        "https://api.openai.com/v1/audio/speech",
        data=json.dumps(body).encode(),
        headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        out_wav.write_bytes(resp.read())


def render_elevenlabs(text: str, voice: str, rate: float, out_wav: Path) -> None:
    key = os.environ.get("ELEVENLABS_API_KEY") or sys.exit("ELEVENLABS_API_KEY is not set")
    if not voice:
        sys.exit("--voice <ElevenLabs voice id> is required for the elevenlabs provider")
    body = {
        "text": text,
        "model_id": "eleven_multilingual_v2",
        "voice_settings": {"stability": 0.7, "similarity_boost": 0.8, "speed": rate},
    }
    req = urllib.request.Request(
        f"https://api.elevenlabs.io/v1/text-to-speech/{voice}?output_format=mp3_44100_128",
        data=json.dumps(body).encode(),
        headers={"xi-api-key": key, "Content-Type": "application/json"},
    )
    mp3 = out_wav.with_suffix(".mp3")
    with urllib.request.urlopen(req, timeout=120) as resp:
        mp3.write_bytes(resp.read())
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(mp3), str(out_wav)], check=True)


PROVIDERS = {"say": render_say, "openai": render_openai, "elevenlabs": render_elevenlabs}


# ---------------------------------------------------------------- pipeline

def finalize(raw_wav: Path, out_m4a: Path) -> float:
    """Trim silence, normalize loudness, encode AAC. Returns duration in seconds."""
    filters = ",".join([
        "silenceremove=start_periods=1:start_threshold=-50dB",
        "areverse",
        "silenceremove=start_periods=1:start_threshold=-50dB",
        "areverse",
        "loudnorm=I=-16:TP=-1.5:LRA=11",
    ])
    subprocess.run([
        "ffmpeg", "-loglevel", "error", "-y", "-i", str(raw_wav),
        "-af", filters, "-ac", "1", "-ar", "44100", "-c:a", "aac", "-b:a", "96k", str(out_m4a),
    ], check=True)
    probe = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(out_m4a)],
        check=True, capture_output=True, text=True,
    )
    return round(float(probe.stdout.strip()), 3)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--provider", choices=PROVIDERS, default="say")
    parser.add_argument("--voice", help="Provider voice name or id (defaults: say=Samantha, openai=sage)")
    parser.add_argument("--rate", type=float, default=0.9, help="Speaking speed multiplier (default 0.9)")
    parser.add_argument("--only", nargs="*", help="Only render these clip ids")
    parser.add_argument("--force", action="store_true", help="Re-render even if the text has not changed")
    args = parser.parse_args()

    for tool in ("ffmpeg", "ffprobe"):
        if not shutil.which(tool):
            sys.exit(f"{tool} is required (brew install ffmpeg)")

    voice = args.voice or DEFAULT_VOICES[args.provider]
    script = json.loads(SCRIPT_PATH.read_text())
    manifest = json.loads(MANIFEST_PATH.read_text()) if MANIFEST_PATH.exists() else {}
    render = PROVIDERS[args.provider]

    ids = [c["id"] for c in script["clips"]]
    if len(ids) != len(set(ids)):
        sys.exit("voice_script.json has duplicate clip ids")
    unknown = set(args.only or []) - set(ids)
    if unknown:
        sys.exit(f"Unknown clip ids: {', '.join(sorted(unknown))}")

    rendered = skipped = 0
    with tempfile.TemporaryDirectory() as tmp:
        for clip in script["clips"]:
            cid, text = clip["id"], clip["text"]
            if args.only and cid not in args.only:
                continue
            out = VOICE_DIR / f"{cid}.m4a"
            h = clip_hash(text, args.provider, voice, args.rate)
            if not args.force and out.exists() and manifest.get(cid, {}).get("hash") == h:
                skipped += 1
                continue
            raw = Path(tmp) / f"{cid}.wav"
            render(text, voice, args.rate, raw)
            duration = finalize(raw, out)
            manifest[cid] = {"hash": h, "provider": args.provider, "voice": voice, "duration": duration, "text": text}
            rendered += 1
            print(f"  {cid:<28} {duration:5.2f}s")

    # Drop clips that no longer exist in the script.
    for stale in set(manifest) - set(ids):
        manifest.pop(stale)
        (VOICE_DIR / f"{stale}.m4a").unlink(missing_ok=True)
        print(f"  removed stale clip {stale}")

    MANIFEST_PATH.write_text(json.dumps(dict(sorted(manifest.items())), indent=2, ensure_ascii=False) + "\n")
    total = sum(v["duration"] for v in manifest.values())
    print(f"Rendered {rendered}, unchanged {skipped}. Total spoken audio: {total:.0f}s")


if __name__ == "__main__":
    main()
