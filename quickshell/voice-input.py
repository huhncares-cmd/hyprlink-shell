#!/usr/bin/env python3
"""Push-to-talk voice capture and transcription for the Quickshell AI Sidebar.

Usage:
  voice-input.py --start   # begins recording 16 kHz mono WAV via pw-record / parecord
  voice-input.py --stop    # stops recording, transcribes audio, prints {"ok": true, "text": "..."}
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ai_storage as store  # noqa: E402
import qs_common as qc  # noqa: E402

PID_PATH = qc.RUNTIME_DIR / "voice-rec.pid"
WAV_PATH = qc.RUNTIME_DIR / "voice-rec.wav"


def start_recording() -> dict:
    stop_process_only()
    WAV_PATH.unlink(missing_ok=True)
    if shutil.which("pw-record"):
        cmd = ["pw-record", "--rate", "16000", "--channels", "1", "--format", "s16", str(qc.runtime_path(WAV_PATH.name))]
    elif shutil.which("parecord"):
        cmd = ["parecord", "--rate=16000", "--channels=1", "--format=s16le", "--file-format=wav", str(qc.runtime_path(WAV_PATH.name))]
    else:
        return {"ok": False, "error": "Weder pw-record noch parecord installiert."}
    proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    qc.write_text(qc.runtime_path(PID_PATH.name), str(proc.pid), mode=0o600)
    return {"ok": True, "recording": True, "pid": proc.pid}


def stop_process_only() -> None:
    try:
        pid = int(PID_PATH.read_text().strip())
        os.kill(pid, signal.SIGINT)
        for _ in range(15):
            try:
                os.kill(pid, 0)
                time.sleep(0.05)
            except OSError:
                break
    except (OSError, ValueError):
        pass
    PID_PATH.unlink(missing_ok=True)


def _transcribe_local_whisper(wav: Path) -> str | None:
    if shutil.which("whisper-cli"):
        model = next(
            (p for p in (
                qc.DATA_DIR / "ggml-base.bin",
                qc.DATA_DIR / "ggml-small.bin",
                qc.HOME / ".local/share/whisper/ggml-base.bin",
                Path("/usr/share/whisper.cpp/ggml-base.bin"),
            ) if p.is_file()),
            None,
        )
        if model:
            res = qc.run(["whisper-cli", "-m", str(model), "-f", str(wav), "-l", "auto", "-nt"], timeout=60)
            if res and res.returncode == 0 and res.stdout.strip():
                return res.stdout.strip()
    if shutil.which("whisper"):
        out_dir = qc.private_dir(qc.RUNTIME_DIR / "whisper-out")
        res = qc.run(["whisper", str(wav), "--model", "base", "--output_format", "txt", "--output_dir", str(out_dir)], timeout=90)
        txt = out_dir / f"{wav.stem}.txt"
        if res and res.returncode == 0 and txt.is_file():
            text = txt.read_text(encoding="utf-8", errors="replace").strip()
            shutil.rmtree(out_dir, ignore_errors=True)
            if text:
                return text
    return None


def _transcribe_gemini(wav: Path, api_key: str) -> str | None:
    b64 = base64.b64encode(wav.read_bytes()).decode()
    payload = {
        "contents": [{
            "role": "user",
            "parts": [
                {"text": "Transkribiere diese Sprachaufnahme exakt wortwörtlich in der gesprochenen Sprache. Gib NUR den transkribierten Text zurück, ohne Anführungszeichen oder Kommentare."},
                {"inline_data": {"mime_type": "audio/wav", "data": b64}},
            ],
        }]
    }
    for model in ("gemini-2.5-flash", "gemini-3.5-flash", "gemini-3-flash-preview"):
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={api_key}"
        proc = subprocess.run(
            ["/usr/bin/curl", "-4", "-sS", "--max-time", "30", "-X", "POST", url, "-H", "Content-Type: application/json", "--data-binary", "@-"],
            input=json.dumps(payload).encode(),
            capture_output=True,
            timeout=35,
        )
        if proc.returncode != 0:
            continue
        try:
            data = json.loads(proc.stdout.decode(errors="replace"))
            parts = ((data.get("candidates") or [{}])[0].get("content") or {}).get("parts") or []
            text = "".join(p.get("text", "") for p in parts if not p.get("thought")).strip()
            if text:
                return text
        except ValueError:
            continue
    return None


def _transcribe_openai(wav: Path, api_key: str) -> str | None:
    proc = subprocess.run(
        [
            "/usr/bin/curl", "-4", "-sS", "--max-time", "30",
            "-X", "POST", "https://api.openai.com/v1/audio/transcriptions",
            "-H", f"Authorization: Bearer {api_key}",
            "-F", "model=whisper-1",
            "-F", f"file=@{wav}",
        ],
        capture_output=True,
        timeout=35,
    )
    if proc.returncode != 0:
        return None
    try:
        return (json.loads(proc.stdout.decode(errors="replace")).get("text") or "").strip() or None
    except ValueError:
        return None


def stop_and_transcribe() -> dict:
    stop_process_only()
    if not WAV_PATH.is_file() or WAV_PATH.stat().st_size < 1024:
        return {"ok": False, "error": "Keine Sprache aufgenommen."}

    cfg = store.load_config()
    keys = cfg.get("api_keys") or {}
    text = _transcribe_local_whisper(WAV_PATH)
    if not text and keys.get("gemini_api"):
        text = _transcribe_gemini(WAV_PATH, keys["gemini_api"])
    if not text and keys.get("openai_api"):
        text = _transcribe_openai(WAV_PATH, keys["openai_api"])

    WAV_PATH.unlink(missing_ok=True)
    if text:
        return {"ok": True, "text": text}
    return {"ok": False, "error": "Transkription fehlgeschlagen (whisper.cpp installieren oder Gemini-/OpenAI-Key hinterlegen)."}


def main() -> None:
    p = argparse.ArgumentParser(description="Quickshell AI Voice Input")
    p.add_argument("--start", action="store_true")
    p.add_argument("--stop", action="store_true")
    args = p.parse_args()
    res = start_recording() if args.start else stop_and_transcribe()
    print(json.dumps(res, ensure_ascii=False))


if __name__ == "__main__":
    main()
