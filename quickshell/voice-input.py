#!/usr/bin/env python3
"""Push-to-talk voice capture and transcription for the Quickshell AI Sidebar.

Usage:
  voice-input.py --start    # begins recording 16 kHz mono WAV via pw-record / parecord
  voice-input.py --stop     # stops recording, transcribes audio, prints {"ok": true, "text": "..."}
  voice-input.py --cancel   # stops recording and throws it away

Without whisper on this computer the recording has to go to Google or OpenAI. That only happens
with --online, which the sidebar passes when it is allowed in the settings of the assistant.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ai_storage as store  # noqa: E402
import qs_common as qc  # noqa: E402

PID_PATH = qc.RUNTIME_DIR / "voice-rec.pid"
WAV_PATH = qc.RUNTIME_DIR / "voice-rec.wav"


# The sidebar stops earlier. This is for a recorder that was left alone, and it ends the file properly.
MAX_SECONDS = 185


def _local_whisper() -> bool:
    return bool(shutil.which("whisper") or (shutil.which("whisper-cli") and _whisper_model()))


def _online_service(keys: dict) -> str:
    return "Google" if keys.get("gemini_api") else "OpenAI" if keys.get("openai_api") else ""


def start_recording(online: bool = False) -> dict:
    stop_process_only()
    service = ""
    if not _local_whisper():
        service = _online_service(store.load_config().get("api_keys") or {})
        if not service:
            return {"ok": False, "error": qc.tr("Voice input needs whisper.cpp, or an API key for Gemini or OpenAI.")}
        if not online:
            return {"ok": False, "error": qc.tr("Your voice would go to {service}. Allow it in the settings of the assistant, or install whisper.cpp.", service=service)}
    WAV_PATH.unlink(missing_ok=True)
    if shutil.which("pw-record"):
        cmd = ["pw-record", "--rate", "16000", "--channels", "1", "--format", "s16", str(qc.runtime_path(WAV_PATH.name))]
    elif shutil.which("parecord"):
        cmd = ["parecord", "--rate=16000", "--channels=1", "--format=s16le", "--file-format=wav", str(qc.runtime_path(WAV_PATH.name))]
    else:
        return {"ok": False, "error": qc.tr("Neither pw-record nor parecord is installed.")}
    if shutil.which("timeout"):
        cmd = ["timeout", "--signal=INT", str(MAX_SECONDS), *cmd]
    proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    qc.write_text(qc.runtime_path(PID_PATH.name), str(proc.pid), mode=0o600)
    return {"ok": True, "recording": True, "pid": proc.pid, "service": service}


def stop_process_only() -> None:
    try:
        pid = int(PID_PATH.read_text().strip())
        if pid > 1:
            # Only our own recorder: by now the number can belong to any other program.
            args = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0")
            if os.fsencode(WAV_PATH) in args:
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


_MAX_WAV_BYTES = 15 * 1024 * 1024
_MAX_HTTP_BYTES = 2 * 1024 * 1024


def _whisper_model() -> Path | None:
    places = (
        qc.DATA_DIR / "ggml-base.bin",
        qc.DATA_DIR / "ggml-small.bin",
        qc.HOME / ".local/share/whisper/ggml-base.bin",
        Path("/usr/share/whisper.cpp/ggml-base.bin"),
    )
    return next((p for p in places if p.is_file()), None)


def _transcribe_local_whisper(wav: Path) -> str | None:
    if shutil.which("whisper-cli"):
        model = _whisper_model()
        if model:
            res = qc.run(["whisper-cli", "-m", str(model), "-f", str(wav), "-l", "auto", "-nt"], timeout=60)
            if res and res.returncode == 0 and res.stdout.strip():
                return res.stdout.strip()
    if shutil.which("whisper"):
        out_dir = qc.private_dir(qc.RUNTIME_DIR / "whisper-out")
        try:
            res = qc.run(["whisper", str(wav), "--model", "base", "--output_format", "txt", "--output_dir", str(out_dir)], timeout=90)
            txt = out_dir / f"{wav.stem}.txt"
            if res and res.returncode == 0 and txt.is_file():
                text = txt.read_text(encoding="utf-8", errors="replace").strip()
                if text:
                    return text
        finally:
            shutil.rmtree(out_dir, ignore_errors=True)
    return None


def _gemini_models(cfg: dict) -> list[str]:
    """The model of the assistant first. The other is Google's name for its newest small one."""
    chosen = str((cfg.get("provider_models") or {}).get("gemini_api") or "")
    usable = re.fullmatch(r"gemini-[a-z0-9.-]{1,60}", chosen) and chosen != "gemini-search"
    return list(dict.fromkeys([*([chosen] if usable else []), "gemini-flash-latest"]))


def _transcribe_gemini(wav: Path, api_key: str, models: list[str]) -> str | None:
    b64 = base64.b64encode(wav.read_bytes()).decode()
    payload = {
        "contents": [{
            "role": "user",
            "parts": [
                {"text": "Transcribe this voice recording verbatim in the spoken language. Return ONLY the transcribed text, without quotes or commentary."},
                {"inline_data": {"mime_type": "audio/wav", "data": b64}},
            ],
        }]
    }
    body = json.dumps(payload).encode("utf-8")
    for model in models:
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
        req = urllib.request.Request(
            url,
            data=body,
            headers={
                "Content-Type": "application/json",
                "x-goog-api-key": api_key,
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                data = json.loads(resp.read(_MAX_HTTP_BYTES).decode("utf-8", errors="replace"))
            parts = ((data.get("candidates") or [{}])[0].get("content") or {}).get("parts") or []
            text = "".join(p.get("text", "") for p in parts if not p.get("thought")).strip()
            if text:
                return text
        except (urllib.error.URLError, OSError, ValueError):
            continue
    return None


def _transcribe_openai(wav: Path, api_key: str) -> str | None:
    boundary = f"----HyprLinkVoice{secrets.token_hex(12)}"
    wav_bytes = wav.read_bytes()
    body = b"".join([
        f"--{boundary}\r\n".encode("ascii"),
        b'Content-Disposition: form-data; name="model"\r\n\r\n',
        b"whisper-1\r\n",
        f"--{boundary}\r\n".encode("ascii"),
        b'Content-Disposition: form-data; name="file"; filename="voice.wav"\r\n',
        b"Content-Type: audio/wav\r\n\r\n",
        wav_bytes,
        b"\r\n",
        f"--{boundary}--\r\n".encode("ascii"),
    ])
    req = urllib.request.Request(
        "https://api.openai.com/v1/audio/transcriptions",
        data=body,
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": f"multipart/form-data; boundary={boundary}",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return (json.loads(resp.read(_MAX_HTTP_BYTES).decode("utf-8", errors="replace")).get("text") or "").strip() or None
    except (urllib.error.URLError, OSError, ValueError):
        return None


def stop_and_transcribe(online: bool = False) -> dict:
    stop_process_only()
    try:
        if not WAV_PATH.is_file():
            return {"ok": False, "error": qc.tr("No speech recorded.")}
        sz = WAV_PATH.stat().st_size
        if sz < 1024:
            return {"ok": False, "error": qc.tr("No speech recorded.")}
        if sz > _MAX_WAV_BYTES:
            return {"ok": False, "error": qc.tr("Recording exceeds 15 MiB limit.")}

        text = _transcribe_local_whisper(WAV_PATH)
        if not text and online:
            cfg = store.load_config()
            keys = cfg.get("api_keys") or {}
            if keys.get("gemini_api"):
                text = _transcribe_gemini(WAV_PATH, keys["gemini_api"], _gemini_models(cfg))
            if not text and keys.get("openai_api"):
                text = _transcribe_openai(WAV_PATH, keys["openai_api"])

        if text:
            return {"ok": True, "text": text}
        return {"ok": False, "error": qc.tr("The recording could not be turned into text.")}
    finally:
        WAV_PATH.unlink(missing_ok=True)


def cancel() -> dict:
    stop_process_only()
    WAV_PATH.unlink(missing_ok=True)
    return {"ok": True, "cancelled": True}


def main() -> None:
    p = argparse.ArgumentParser(description="Quickshell AI Voice Input")
    p.add_argument("--start", action="store_true")
    p.add_argument("--stop", action="store_true")
    p.add_argument("--cancel", action="store_true")
    p.add_argument("--online", action="store_true", help="the recording may go to Google or OpenAI")
    args = p.parse_args()
    res = start_recording(args.online) if args.start else cancel() if args.cancel else stop_and_transcribe(args.online)
    print(json.dumps(res, ensure_ascii=False))


if __name__ == "__main__":
    main()
