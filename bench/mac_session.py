"""One native review/approval/run cycle. Only the bundled synthetic cases can be requested."""
import hashlib
import json
import sys
import uuid
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parents[1] / "adapters")]
from stdio_protocol import Control, approval, read
# Same isolated FastAPI, migrations and checkpoint store used by test:mini.
from leapashore import ROOT, COOKIE_NAME, Checkpointer, TestClient, app, router, run_mini_preview

FIXTURE = ROOT / "bench/fixtures/applications.json"


def send(event, **fields):
    print(json.dumps({"event": event, **fields}, ensure_ascii=False), flush=True)


def session(host, store, user):
    request = read(10)
    if request and type(request.get("protocol")) is int and request.get("protocol") == 2:
        request.pop("protocol")
        controls.enabled = True
    if not request or set(request) != {"application", "checked", "fixture"}:
        return send("blocked", reason="invalid-request")
    source = FIXTURE.read_bytes()
    if hashlib.sha256(source).hexdigest() != request["fixture"]:
        return send("blocked", reason="fixture-changed")
    data = json.loads(source)
    sample = next((r for r in data["applications"] if r["id"] == request["application"]), None)
    checked = request["checked"]
    if (not sample or not isinstance(checked, list) or not all(type(k) is str for k in checked)
            or len(checked) != len(set(checked))
            or not set(checked) <= {f"c-{i}" for i in range(len(sample["items"]))}):
        return send("blocked", reason="unsupported-application")
    checklist = [{"id": f"c-{i}", "label": label, "done": f"c-{i}" in request["checked"]}
                 for i, label in enumerate(sample["items"])]
    profile = host.get("/api/profile").raise_for_status().json()
    host.patch("/api/profile", json={**data["profile"], "baseVersion": profile["version"]}).raise_for_status()
    record = host.post("/api/application-records", headers={"Idempotency-Key": str(uuid.uuid4())}, json={
        "school": sample["school"], "name": sample["name"], "round": sample["round"],
        "status": sample["status"], "customMaterials": checklist,
    }).raise_for_status().json()

    job = host.post("/api/cup/start", json={"application": record["id"]}).raise_for_status().json()
    if job.get("state") != "awaiting":
        return send("blocked", reason=job.get("reason", "not-ready"))
    ticket = job["ticket"]
    send("awaiting", ticket=ticket, target=job["card"]["target"], fields=job["card"]["fields"])
    decision = approval(read(90), ticket)
    approved = decision is True
    if approved:
        if controls.enabled:
            controls.ticket = ticket
        send("checking", ticket=ticket)
    result = host.post(f"/api/cup/{ticket}/confirm", json={"approve": approved}).raise_for_status().json()
    if not approved:
        return send("declined" if decision is False else "expired", ticket=ticket)
    if controls.poll() or controls.held:
        return send("stopped", ticket=ticket)
    saved = store.get_tuple({"configurable": {"thread_id": f"cup:{user}:{ticket}", "checkpoint_ns": ""}})
    if (not saved or saved.checkpoint["channel_values"].get("result") != result or
            result.get("state") != "preview" or len(audits) != 1):
        return send("blocked", reason="effect-unconfirmed")
    after = host.get("/api/application-records").raise_for_status().json()
    if len(after) != 1 or after[0]["version"] != record["version"] or after[0]["status"] != record["status"]:
        return send("blocked", reason="selection-changed")
    audit = audits[0]
    if (audit.get("runtime") != "SkyDiveRuntime" or audit.get("status") != "completed" or
            audit.get("clicks") != 1 or audit.get("review") != "YES" or audit.get("unexpectedRequests") != 0):
        return send("blocked", reason="effect-unconfirmed")
    send("verified", ticket=ticket, target=job["card"]["target"], checked=result["checked"],
         submitAttempts=result["submitAttempts"], verified=result["verified"], frames=audit["frames"],
         calls=len(audit["usage"]), tokens=sum(r["input"] + r["output"] for r in audit["usage"]),
         elapsedMs=audit["elapsedMs"], model=audit["model"], runtime=audit["runtime"])


if __name__ == "__main__":
    controls = Control()
    audits = []
    store = Checkpointer()
    user = str(uuid.uuid4())

    def execute(values):
        if controls.poll():
            raise InterruptedError("client-stopped")
        return run_mini_preview(values, audit=audits.append, disconnected=controls.poll,
                                control_fd=controls.reader if controls.enabled else None)

    app.include_router(router(store, Path.cwd() / "native.sqlite", execute))
    try:
        with TestClient(app, cookies={COOKIE_NAME: user}) as host:
            session(host, store, user)
    except BrokenPipeError:
        pass
    finally:
        controls.close()
        store.close()
