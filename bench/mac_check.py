"""Exercise the exact app-to-host protocol against disposable LeapAshore test databases."""
from datetime import datetime, timezone
import base64
import hashlib
import json
from pathlib import Path
import subprocess
import select
import sys

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = (ROOT / "macos/LeapAshore/Resources/Demo.json").read_bytes()
SAMPLES = json.loads(FIXTURE)["applications"]
DIGEST = hashlib.sha256(FIXTURE).hexdigest()
LAUNCHER = [sys.executable, "-IB", ROOT / "scripts/check-leapashore.py", "--mac"]
FULL = ["awaiting", "checking", "loading", "choosing", "filling", "reviewing", "verified"]


def require(condition, context):
    if not condition:
        raise AssertionError(context)


def run(sample, action):
    expected = {
        "approve": FULL,
        "hold-and-resume": FULL[:3] + ["paused", "resumed"] + FULL[3:],
        "approve-and-pause": FULL[:3] + ["paused", "stopped"],
        "hold-during-inference": FULL[:4] + ["paused", "resumed"] + FULL[4:],
        "hold-and-stop": FULL[:3] + ["paused", "stopped"],
        "bad-control": FULL[:3] + ["stopped"],
        "cancel": ["awaiting", "declined"],
        "incomplete": ["blocked"],
        "wrong-ticket": ["awaiting", "expired"],
        "stale-fixture": ["blocked"],
        "not-a-sample": ["blocked"],
        "close-on-load": ["awaiting", "checking", "loading", "stopped"],
        "close-before-approval": ["awaiting", "expired"],
        "extra-values": ["blocked"],
    }[action]
    ticket = None
    seen = []
    result = {"case": action, "sample": sample["id"], "events": seen}
    with subprocess.Popen(LAUNCHER, cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True) as process:
        def send(**body):
            process.stdin.write(json.dumps(body) + "\n")
            process.stdin.flush()

        payload = dict(application=sample["id"], checked=[f"c-{i}" for i in range(len(sample["items"]))],
                       fixture=DIGEST)
        if action == "incomplete":
            payload["checked"].pop()
        if action == "not-a-sample":
            payload["application"] = "custom"
        if action == "stale-fixture":
            payload["fixture"] = "changed"
        if action == "extra-values":
            payload["notes"] = "not part of the contract"
        if action.startswith("hold-") or action in ("bad-control", "approve-and-pause"):
            payload["protocol"] = 2
        send(**payload)
        for line in process.stdout:
            event = json.loads(line)
            name = event["event"]
            if name == "usage":
                require(event["calls"] in (1, 2) and event["tokens"] > 0, "missing model accounting")
                result["observedTokens"] = event["tokens"]
                continue
            seen.append(name)
            require(seen == expected[:len(seen)], (action, seen, event.get("reason")))
            if name == "awaiting":
                ticket = event["ticket"]
                require(ticket and event["target"] == sample["school"] + " · " + sample["name"] and
                        event["fields"] == 12, "wrong approval card")
                if action == "close-before-approval":
                    process.stdin.close()
                elif action == "approve-and-pause":
                    # A single pipe write must not strand the second frame in a read-ahead buffer.
                    process.stdin.write(json.dumps({"ticket": ticket, "approve": True}) + "\n" +
                                        json.dumps({"ticket": ticket, "control": "pause"}) + "\n")
                    process.stdin.flush()
                else:
                    send(ticket="different" if action == "wrong-ticket" else ticket, approve=action != "cancel")
            if name == "loading" and action == "close-on-load":
                process.stdin.close()
            if ((name == "loading" and action in ("hold-and-stop", "hold-and-resume"))
                    or (name == "choosing" and action == "hold-during-inference")):
                send(ticket=ticket, control="pause")
            if name == "loading" and action == "bad-control":
                send(ticket="other", control="resume")
            if name == "paused":
                require(not select.select([process.stdout], [], [], 0.25)[0], "work advanced during pause")
                if action in ("hold-and-stop", "approve-and-pause"):
                    process.stdin.close()
                else:
                    send(ticket=ticket, control="resume")
            if name == "blocked":
                result["reason"] = event["reason"]
            if name == "verified":
                require(event["ticket"] == ticket and event["target"] == sample["school"] + " · " + sample["name"],
                        "wrong task")
                require(event["runtime"] == "SkyDiveRuntime" and event["verified"] is True
                        and event["checked"] == 12 and event["submitAttempts"] == 0 and event["calls"] == 2,
                        "invalid receipt")
                if action in ("hold-and-resume", "hold-during-inference"):
                    require(result.get("observedTokens") == event["tokens"], "usage mismatch")
                frames = [base64.b64decode(s, validate=True) for s in event["frames"]]
                require(len(set(frames)) == len(frames) == 2 and all(f.startswith(b"\xff\xd8") for f in frames),
                        "missing browser frames")
                result.update({key: event[key] for key in (
                    "checked", "submitAttempts", "calls", "tokens", "elapsedMs", "model", "runtime")})
        require(process.wait() == 0 and seen == expected, (action, seen))
    print(sample["id"], action, "→", seen[-1], file=sys.stderr, flush=True)
    return result


def main():
    results = [run(SAMPLES[0], action) for action in (
        "extra-values", "stale-fixture", "not-a-sample", "incomplete",
        "approve-and-pause", "hold-and-resume", "hold-during-inference", "hold-and-stop", "bad-control",
        "cancel", "wrong-ticket", "close-before-approval", "close-on-load")]
    results.extend(run(sample, "approve") for sample in SAMPLES)
    print(json.dumps({"date": datetime.now(timezone.utc).isoformat(), "fixture": DIGEST,
                      "scope": "synthetic macOS stdio protocol, temporary database per case",
                      "passed": len(results), "results": results}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
