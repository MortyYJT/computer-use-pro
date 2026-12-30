"""One local CUP worker per confirmed preview. No listener or desktop permissions."""
import json
import os
from contextlib import suppress
from pathlib import Path
import signal
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
MINI = ROOT / ".local/mini/MiniSkydive-f64c0325d63e551028caa061f39ce9ee43fbe7ef"


def worker_env():
    if os.environ.get("CUP_LAB") != "ephemeral":
        raise ValueError("synthetic-lab-only")
    # No DB URL, cookies, credentials, remote endpoints or model-supplied commands.
    return {key: os.environ[key] for key in ("PATH", "HOME", "TMPDIR", "LANG",
            "PLAYWRIGHT_BROWSERS_PATH", "CUP_LAB") if key in os.environ}


def run_mini_preview(values, *, reverse=False, audit=None, evidence=False, disconnected=None, control_fd=None):
    args = [MINI / ".venv/bin/python", "-IB", ROOT / "scripts/mini_preview.py"]
    if reverse:
        args.append("--reverse")
    if evidence:
        args.append("--evidence")
    env = worker_env()
    # A native caller receives only enumerated progress messages on a second
    # pipe. The model process never receives the host's confirmation channel.
    fd = os.dup(sys.stdout.fileno()) if disconnected is not None else None
    if fd is not None:
        env["CUP_STAGE_FD"] = str(fd)
    if control_fd is not None:
        env["CUP_CONTROL_FD"] = str(control_fd)
    try:
        process = subprocess.Popen(args, env=env, start_new_session=True, text=True,
                                   pass_fds=tuple(f for f in (fd, control_fd) if f is not None),
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    finally:
        if fd is not None:
            os.close(fd)
    with process as proc:
        try:
            payload = json.dumps(values)
            end = time.monotonic() + 65
            while True:
                if disconnected is not None and disconnected():
                    raise InterruptedError("client-stopped")
                try:
                    output, _ = proc.communicate(payload, timeout=0.025 if disconnected else 65)
                    break
                except subprocess.TimeoutExpired:
                    if disconnected is None or time.monotonic() >= end:
                        raise
                    payload = None
        except (subprocess.TimeoutExpired, KeyboardInterrupt, InterruptedError):
            with suppress(ProcessLookupError):
                os.killpg(proc.pid, signal.SIGKILL)
            proc.communicate()
            raise
        if proc.returncode:
            print("CUP worker exited", proc.returncode, file=sys.stderr)
            raise ValueError("mini-worker-failed")
    report = json.loads(output)
    if not isinstance(report, dict) or not isinstance(report.get("audit"), dict):
        raise ValueError("invalid-worker-receipt")
    if audit:
        audit(report["audit"])
    return report.get("outcome")
