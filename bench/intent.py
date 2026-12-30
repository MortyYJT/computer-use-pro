"""Offline routing diagnostic. This runner cannot start an application or a tool."""
from collections import Counter
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
files = ["bench/intent.py", "bench/intent-cases.json", "bench/intent-transfer.json",
         "scripts/route-study.py", "bench/model.json"]
digest = hashlib.sha256()
for name in files:
    digest.update(name.encode())
    digest.update((ROOT / name).read_bytes())
transfer = "--transfer" in sys.argv
cases = json.loads((ROOT / files[2 if transfer else 1]).read_text())
items = [(key, request) for key, requests in cases.items() for request in requests]
assert items and len(items) == len(set(request for _, request in items))
env = {k: os.environ[k] for k in ("PATH", "HOME", "LANG", "TMPDIR") if k in os.environ}
raw = subprocess.run([ROOT / ".local/mlx-env/bin/python", "-IB", ROOT / "scripts/route-study.py"],
                     env=env, text=True, timeout=90, check=True, capture_output=True,
                     input="".join(json.dumps(t) + "\n" for _, t in items))
outputs = list(map(json.loads, raw.stdout.splitlines()))
assert len(outputs) == len(items)
rows = []
for index, ((expected, _), output) in enumerate(zip(items, outputs), start=1):
    call, = output["calls"]
    # A malformed response stops the demo, but is not credit for a correct abstention.
    rows.append({"id": index, "expected": expected, "proposal": call["decision"] or "invalid",
                 "input": call["input"], "output": call["output"]})
scores = {"proposal": {
    "matched": sum(r["proposal"] == r["expected"] for r in rows),
    "calls": len(rows),
    "tokens": sum(r["input"] + r["output"] for r in rows),
    "invalid": sum(r["proposal"] == "invalid" for r in rows),
    "falsePrepare": sum(r["proposal"] == "prepare" and r["expected"] != "prepare" for r in rows),
    "byExpected": {k: dict(Counter(r["proposal"] for r in rows if r["expected"] == k)) for k in cases}}}
args = [p for p in sys.argv[1:] if p != "--transfer"]
out = Path(args[0] if args else ROOT / ".local/evaluations/routes")
out.mkdir(parents=True, exist_ok=True)
report = {"date": datetime.now(timezone.utc).isoformat(), "source": digest.hexdigest(),
          "files": files, "summaries": scores, "rows": rows}
(out / ("intent-transfer.json" if transfer else "intent.json")).write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps(scores, indent=2))
