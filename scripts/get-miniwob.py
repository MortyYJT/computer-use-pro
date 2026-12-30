"""Fetch only the pinned PyPI distribution. Extract six resources into a private lab directory."""
import hashlib
import json
from pathlib import Path
import subprocess
from zipfile import ZipFile

root = Path(__file__).resolve().parents[1]
source = json.loads((root / "bench/miniwob-assets.json").read_text())
base = root / ".local/bench/miniwob"
base.mkdir(parents=True, exist_ok=True)
cache = root / ".local/build"
cache.mkdir(parents=True, exist_ok=True)
wheel = cache / f"miniwob-{source['release']}.whl"


def sha(data):
    return hashlib.sha256(data).hexdigest()


if not wheel.exists() or sha(wheel.read_bytes()) != source["sha256"]:
    tmp = wheel.with_suffix(".part")
    subprocess.run(["curl", "--disable", "--fail", "--proto", "=https", "--silent", "--show-error",
                    "--connect-timeout", "10", "--retry", "2", "--max-time", "120", "--output",
                    tmp, source["wheel"]], check=True)
    if sha(tmp.read_bytes()) != source["sha256"]:
        raise SystemExit("Unexpected wheel digest")
    tmp.replace(wheel)

with ZipFile(wheel) as archive:
    for name, digest in source["resources"].items():
        destination = (base / name).resolve()
        if base.resolve() not in destination.parents:
            raise SystemExit("Unexpected destination")
        data = archive.read("miniwob/html/" + name)
        if sha(data) != digest:
            raise SystemExit("Unexpected resource digest")
        destination.parent.mkdir(exist_ok=True, parents=True)
        destination.write_bytes(data)
print("Verified MiniWoB++", source["release"], "resources", len(source["resources"]))
