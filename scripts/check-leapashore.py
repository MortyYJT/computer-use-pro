"""Start only a disposable PostgreSQL container; never use LeapAshore's dev DB."""
import os
from pathlib import Path
import secrets
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
API = Path(os.environ.get("LEAPASHORE_API", ROOT.parent / "leapashore/api")).resolve()
DOCKER = ["docker", "--host", "unix:///var/run/docker.sock"]
IMAGE = "pgvector/pgvector:pg16"


def run():
    native = "--mac" in sys.argv
    if native and sys.argv[1:] != ["--mac"]:
        raise SystemExit("Use --mac alone for the native session")
    if "--mini" in sys.argv and ({"--hermes", "--local-model"} & set(sys.argv)):
        raise SystemExit("MiniSkydive uses its own offline model adapter. Use --mini alone.")
    python = API / ".venv/bin/python"
    if not python.is_file():
        raise SystemExit("Set LEAPASHORE_API to a prepared LeapAshore API checkout")
    password = secrets.token_hex(20)
    container = subprocess.check_output([
        *DOCKER, "run", "--rm", "-d", "--pull=never", "--label", "cup.ephemeral=1",
        "--tmpfs", "/var/lib/postgresql/data:rw,size=384m", "-p", "127.0.0.1::5432",
        "-e", "POSTGRES_DB=cup_lab", "-e", "POSTGRES_PASSWORD", IMAGE,
    ], env={**os.environ, "POSTGRES_PASSWORD": password}, text=True).strip()
    try:
        port = subprocess.check_output([*DOCKER, "port", container, "5432/tcp"], text=True).strip()
        if not port.startswith("127.0.0.1:") or not port.split(":")[-1].isdigit():
            raise RuntimeError("Expected loopback test DB")
        for _ in range(100):
            if subprocess.run([*DOCKER, "exec", container, "pg_isready", "-h", "127.0.0.1",
                               "-d", "cup_lab", "-U", "postgres"], capture_output=True).returncode == 0:
                break
            time.sleep(0.15)
        else:
            raise RuntimeError("Database startup timeout")
        scratch = ROOT / ".local/build"
        scratch.mkdir(parents=True, exist_ok=True)
        # A clean working directory prevents pydantic-settings reading api/.env.
        with tempfile.TemporaryDirectory(dir=scratch) as wd:
            env = {k: os.environ[k] for k in ("PATH", "HOME", "LANG", "TMPDIR", "CUP_CHROMIUM",
                                              "PLAYWRIGHT_BROWSERS_PATH") if k in os.environ}
            env.update(LEAPASHORE_API=str(API), CUP_LAB="ephemeral",
                       CUP_MINI="1" if "--mini" in sys.argv else "0",
                       CUP_LOCAL_MODEL="1" if "--local-model" in sys.argv else "0",
                       CUP_HERMES="1" if "--hermes" in sys.argv else "0",
                       CUP_LIVE="1" if "--interactive" in sys.argv else "0",
                       CUP_BOOTSTRAP=sys.executable,
                       DATABASE_URL=f"postgresql+psycopg://postgres:{password}@{port}/cup_lab",
                       REDIS_URL="redis://127.0.0.1:1/0", AUTH_ENABLED="false",
                       CHAT_BASE_URL="http://127.0.0.1:1", DOCUMENT_STORAGE_ROOT=wd)
            if env["CUP_HERMES"] == "1":
                env.update({k: os.environ[k] for k in ("HERMES_PYTHON", "HERMES_REPO")
                            if k in os.environ})
            entry = "mac_session.py" if native else "leapashore.py"
            subprocess.run([python, "-IB", ROOT / "bench" / entry], cwd=wd, env=env,
                           check=True, timeout=210 if native else 180)
    finally:
        subprocess.run([*DOCKER, "rm", "-f", container], check=True, stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    run()
