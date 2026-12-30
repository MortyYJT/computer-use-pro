"""Run only LeapAshore's read-only re-scoring tests with external services disabled."""
from pathlib import Path
import os
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
API = Path(os.environ.get("LEAPASHORE_API", ROOT.parent / "leapashore/api")).resolve()
SUITES = ["test_memory_retention.py", "test_retrieval_slices.py", "test_tool_eval_heldout.py"]
CODE = """import sys, pytest
sys.path.insert(0, sys.argv[1])
raise SystemExit(pytest.main(sys.argv[2:]))"""
scratch = ROOT / ".local/build"
scratch.mkdir(exist_ok=True, parents=True)
with tempfile.TemporaryDirectory(dir=scratch) as wd:
    env = {k: os.environ[k] for k in ("PATH", "HOME", "LANG", "TMPDIR") if k in os.environ}
    env.update(PYTEST_DISABLE_PLUGIN_AUTOLOAD="1", CHAT_BASE_URL="http://127.0.0.1:1",
               REDIS_URL="redis://127.0.0.1:1", DATABASE_URL="postgresql+psycopg://127.0.0.1:1/cup_unused",
               DOCUMENT_STORAGE_ROOT=wd, AUTH_ENABLED="false", HF_HUB_OFFLINE="1")
    subprocess.run([API / ".venv/bin/python", "-IB", "-c", CODE, API,
                    "--rootdir", wd, "-c", os.devnull, "-p", "no:cacheprovider", "--noconftest",
                    "-q", "--disable-warnings", *[API / "tests" / name for name in SUITES]],
                   env=env, cwd=wd, check=True, timeout=100)
