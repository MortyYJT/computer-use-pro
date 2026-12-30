"""Optional, one-time download for the local synthetic MLX evaluation."""
import hashlib
import json
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
manifest = json.loads((root / "bench/model.json").read_text())
target = root / ".local/models" / manifest["model"].split("/")[-1]
target.mkdir(parents=True, exist_ok=True)


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


base = f'https://modelscope.cn/models/{manifest["model"]}/resolve/{manifest["revision"]}'
for name, expected in manifest["sha256"].items():
    if name != Path(name).name or Path(name).suffix not in {".safetensors", ".json", ".jinja"}:
        raise ValueError("Unexpected model file")
    final = target / name
    if final.is_file() and digest(final) == expected:
        continue
    print("Downloading", name, flush=True)
    tmp = final.with_suffix(final.suffix + ".part")
    subprocess.run(["curl", "--disable", "--fail", "--silent", "--show-error", "--location",
                    "--retry", "2", "--proto", "=https", "--connect-timeout", "12", "--max-time", "600",
                    "--output", str(tmp), f"{base}/{name}"], check=True)
    if digest(tmp) != expected:
        raise ValueError("Unexpected hash for " + name)
    tmp.replace(final)
print("Model files verified")
