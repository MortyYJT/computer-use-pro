"""Black-box checks against an isolated LeapAshore DB and its real tool functions."""
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import uuid

from alembic import command
from alembic.config import Config
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy.engine import make_url

ROOT = Path(__file__).resolve().parents[1]
API = Path(os.environ["LEAPASHORE_API"])
db = make_url(os.environ["DATABASE_URL"])
if os.environ.get("CUP_LAB") != "ephemeral" or db.host != '127.0.0.1' or db.database != "cup_lab":
    raise SystemExit("Use scripts/check-leapashore.py")
sys.path[:0] = [str(API), str(ROOT / "plugins")]
from app.config import settings

assert settings.database_url == os.environ["DATABASE_URL"]
config = Config()
config.set_main_option("script_location", str(API / "alembic"))
command.upgrade(config, "head")

from app.db import SessionLocal
from app.deps import COOKIE_NAME, load_or_create_profile
from app.services import application_records as records
from app.agent.checkpoint import Checkpointer
from app.main import app
from leapashore_cup import router, run_local_preview, read_selection, Blocked
from leapashore_cup.mini import MINI, run_mini_preview, worker_env


def route_request(text):
    env = {key: os.environ[key] for key in ("HOME", "PATH", "LANG", "TMPDIR") if key in os.environ}
    result = subprocess.run([ROOT / ".local/mlx-env/bin/python", "-IB", ROOT / "scripts/route-study.py"],
                            cwd=ROOT, env=env, text=True, input=json.dumps(text) + "\n",
                            capture_output=True, check=True, timeout=45)
    report = json.loads(result.stdout)
    if report["action"] not in {"check", "prepare", "skip"}:
        raise ValueError("unsupported-route")
    return report


def from_hermes(start_job, action="prepare"):
    """Relay a single scoped command. No cookies or DB settings in Hermes."""
    if action not in {"check", "prepare"}:
        raise ValueError("unsupported-command")
    host, plugin = socket.socketpair()
    with host, plugin:
        host.settimeout(45)
        env = {key: os.environ[key] for key in ("HOME", "PATH", "LANG", "TMPDIR",
                                               "HERMES_PYTHON", "HERMES_REPO") if key in os.environ}
        env["CUP_PREPARE_FD"] = str(plugin.fileno())
        process = subprocess.Popen([os.environ["CUP_BOOTSTRAP"], "-IB",
                                    ROOT / "scripts/check-hermes.py", "--" + action + "-study"],
                                   pass_fds=(plugin.fileno(),), cwd=ROOT, env=env,
                                   text=True, stdout=subprocess.PIPE)
        plugin.close()
        try:
            with host.makefile("rb") as messages:
                if json.loads(messages.readline(256)) != {"action": action}:
                    raise ValueError("unsupported-command")
            job = start_job()
            if job["state"] not in {"ready" if action == "check" else "awaiting", "blocked"}:
                raise ValueError("unexpected-state")
            receipt = {"state": job["state"]}
            host.sendall(json.dumps(receipt).encode() + b"\n")
            response, _ = process.communicate(timeout=30)
            report = json.loads(response)
            assert process.returncode == 0 and report["receipt"] == receipt
            return job, report
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()


def seed(owner, ready=True, complete=True):
    with SessionLocal() as session:
        profile = load_or_create_profile(session, owner)
        profile.school_name = "云杉理工学院"
        profile.major = "软件工程"
        profile.gpa_score = 87 if complete else None
        profile.gpa_scale = 100
        profile.intake = "2028 年秋季"
        profile.english_score = "IELTS 7.0"
        profile.target_degree_level = "硕士"
        profile.target_field = "计算机科学"
        session.commit()
        data = records.RecordCreate(
            school="湖畔大学（虚构）", name="计算机科学硕士", round="第一轮",
            custom_materials=[{"id": "c-transcript", "label": "成绩单", "done": ready},
                              {"id": "c-cv", "label": "个人简历", "done": True}],
            material_notes="本地自查备忘，不能传给执行器",
        )
        row, _ = records.create_record(session, owner, data, str(uuid.uuid4()))
        return row


if __name__ == "__main__":
    from concurrent.futures import ThreadPoolExecutor
    from importlib.metadata import version

    passed, launches, audits = [], [], []
    user = str(uuid.uuid4())
    other = str(uuid.uuid4())
    record = seed(user)
    store = Checkpointer()
    claims = Path.cwd() / "claims.sqlite"
    use_mini = os.environ.get("CUP_MINI") == "1"
    live = os.environ.get("CUP_LIVE") == "1"

    def worker(values):
        assert len(values) == 12 and values["score"] == "87/100"
        assert values["program"] == "计算机科学硕士" and values["university"] == "云杉理工学院"
        assert "备忘" not in str(values)
        launches.append(1)
        if use_mini:
            return run_mini_preview(values, reverse=len(launches) % 2 == 0,
                                    audit=audits.append, evidence=live)
        return run_local_preview(values, local_model=os.environ["CUP_LOCAL_MODEL"] == "1",
                                 audit=audits.append)

    def client(host, identity=user):
        return TestClient(host, cookies={COOKIE_NAME: identity})

    def start(who, row=record):
        response = who.post("/api/cup/start", json={"application": row["id"]})
        assert response.status_code == 200, response.text
        return response.json()

    def confirm(who, job, choice=True):
        return who.post("/api/cup/" + job["ticket"] + "/confirm", json={"approve": choice})

    def checkpoint_matches(job, result):
        saved = store.get_tuple({"configurable": {"thread_id": f"cup:{user}:{job['ticket']}",
                                                 "checkpoint_ns": ""}})
        return saved is not None and saved.checkpoint["channel_values"].get("result") == result

    def readiness():
        try:
            read_selection({"configurable": {"client_id": user}}, record["id"])
            return {"state": "ready"}
        except Blocked:
            return {"state": "blocked"}

    def check(name, ok):
        if not ok:
            raise AssertionError(name)
        passed.append(name)

    app.include_router(router(store, claims, worker))
    a, b = client(app), client(app, other)
    use_hermes = os.environ.get("CUP_HERMES") == "1"
    example = "把我选好的留学申请填到预览页，先别提交。"
    query = "请核实材料，表格暂时不要碰。"
    if live and use_mini:
        try:
            if not sys.stdin.isatty():
                raise SystemExit("请在交互终端运行 npm run demo:mini。")
            job = start(a)
            if job.get("state") != "awaiting" or launches:
                raise SystemExit("申请准备未通过，未启动 CUP。")
            card = job["card"]
            print("LeapAshore → CUP  ·  虚构申请  ·  临时数据库  ·  隔离浏览器")
            print(card["target"], " · ", card["fields"], " 个字段", sep="")
            print(card["scope"], "。", card["notice"], "。", sep="")
            print("仅在本地保存本次演示的两张虚构页面截图。")
            try:
                approve = input("输入 y 确认本地预览，其他输入均取消  ").strip() == "y"
            except EOFError:
                approve = False
            if approve:
                print("正在复查版本，委托本机 MiniSkydive 选择目标并核对预览。", flush=True)
            result = confirm(a, job, approve).json()
            if not approve and result.get("state") == "declined" and not launches:
                print("已取消，CUP 未启动。")
            elif result.get("state") == "preview" and result.get("verified") and checkpoint_matches(job, result):
                print("LeapAshore 收到回执", job["ticket"])
                print(f"已核对 {result['checked']} 个字段，提交尝试 {result['submitAttempts']} 次。")
                print("本机模型调用", len(audits[0]["usage"]), "次。演示截图保存在", audits[0]["evidence"])
            else:
                raise SystemExit("未确认执行结果，已停止。")
        finally:
            store.close()
        raise SystemExit(0)
    if live:
        try:
            if not use_hermes or not sys.stdin.isatty():
                raise SystemExit("请在交互终端运行 npm run demo:agent。")
            print("本地演示  ·  虚构申请  ·  临时数据库  ·  无外部提交")
            print("示例  “" + example + "”")
            print("也可输入  “" + query + "”  只读检查。请仅使用虚构信息。")
            request = input("你想做什么？ ")
            route = route_request(request)
            if route["action"] == "skip":
                print("未识别为支持的申请操作，未调用工具。")
                raise SystemExit(0)
            if route["action"] == "check":
                status, host = from_hermes(readiness, route["action"])
                print("Hermes 调用 leapashore_readiness，仅检查资料完整性。")
                print("档案和自查清单完整，未核实校方要求。" if status["state"] == "ready"
                      else "档案或清单不完整。")
                print("没有生成确认单，也没有启动表单执行。")
                raise SystemExit(0)
            print("1 / 3   Hermes 调用 cup_prepare_study，LeapAshore 核对档案和自查清单。")
            job, host = from_hermes(lambda: start(a), route["action"])
            if job["state"] != "awaiting" or launches:
                raise SystemExit("申请准备未通过，未开始填写。")
            card = job["card"]
            print("2 / 3  ", card["target"], "  ·  ", card["fields"], "个字段")
            print(card["scope"], "。", card["notice"], sep="")
            try:
                choice = input("输入 y 确认本地预览，其他输入均取消  ").strip() == "y"
            except EOFError:
                choice = False
            if choice:
                print("3 / 3   复查记录版本，用本机模型核对候选字段，填写并核验预览。", flush=True)
            result = confirm(a, job, choice).json()
            if not choice:
                assert result["state"] == "declined" and not launches
                print("已取消，CUP 未启动。")
            elif result.get("state") == "preview" and result.get("verified"):
                audit = audits[0]
                print(f"已核对 {result['checked']} 个字段，提交尝试 {result['submitAttempts']} 次。")
                calls = route["calls"] + audit["usage"]
                print("本机模型调用", len(calls), "次，输入与输出合计",
                      sum(r["input"] + r["output"] for r in calls), "token。")
                print("预览已通过像素核验。" if audit["vision"] else "本次仅核验 DOM。")
            else:
                raise SystemExit("未确认执行结果，已停止。")
        finally:
            store.close()
        raise SystemExit(0)

    request = start(a)
    check("await-confirmation", request["state"] == "awaiting" and not launches)
    check("no-other-application", start(b)["reason"] == "not-found")
    check("no-other-confirmation", confirm(b, request).status_code == 404)
    check("invalid-approval", confirm(a, request, "yes").status_code == 422)
    inject = a.post("/api/cup/start", json={"application": record["id"], "submit": True})
    check("no-submit-parameter", inject.status_code == 422)
    check("decline", confirm(a, request, False).json() == {"state": "declined"})
    check("decline-final", confirm(a, request).status_code == 409 and not launches)

    host = None
    routes = {}
    if use_hermes:
        routes = {key: route_request(request) for key, request in (
            ("prepare", example), ("check", query), ("skip", "替我提交申请。"))}
        check("local-model-route", all(
            name == route["action"] and len(route["calls"]) == 1 and route["calls"][0]["decision"] == name
            for name, route in routes.items()))
        only, reached = from_hermes(readiness, routes["check"]["action"])
        check("hermes-check-only", reached["tool"] == "leapashore_readiness" and
              only == reached["receipt"] == {"state": "ready"} and not launches)
        job, host = from_hermes(lambda: start(a), routes["prepare"]["action"])
        check("hermes-prepare-only", host["tool"] == "cup_prepare_study" and
              host["denied"] == 3 and host["oneShot"] and host["receipt"] == {"state": "awaiting"}
              and not launches)
        missing = seed(other, ready=False)
        blocked, notice = from_hermes(lambda: start(b, missing))
        check("hermes-blocked", blocked["reason"] == "checklist-incomplete" and
              notice["receipt"] == {"state": "blocked"} and not launches)
    else:
        job = start(a)
    with ThreadPoolExecutor(max_workers=2) as pool:
        responses = list(pool.map(lambda _: confirm(client(app), job), range(2)))
    check("double-click", sorted(r.status_code for r in responses) == [200,409] and len(launches) == 1)
    result = next(r.json() for r in responses if r.status_code == 200)
    check("preview-12", result.get("state") == "preview" and result["checked"] == 12 and
          result["submitAttempts"] == 0)
    if use_mini:
        check("mini-result-in-host", checkpoint_matches(job, result))
    with SessionLocal() as session:
        current = records.read_record(session, user, record["id"])
        check("application-unchanged", record["version"] == current["version"] and
              record["status"] == current["status"])
    check("already-confirmed", confirm(a, job).status_code == 409)

    job = start(a)
    store.close()
    store = Checkpointer()
    restarted = FastAPI()
    restarted.include_router(router(store, claims, worker))
    a = client(restarted)
    check("new-graph-restores-pending", confirm(a, job).json() == result and len(launches) == 2)
    if use_mini:
        check("mini-swapped-target", [run["choice"] for run in audits] == ["A", "B"])
        check("mini-runtime", all(
            run["runtime"] == "SkyDiveRuntime" and run["status"] == "completed" and
            run["clicks"] == 1 and run["review"] == "YES" and len(run["usage"]) == 2 and
            run["unexpectedRequests"] == 0 for run in audits))
    job = start(a)
    with SessionLocal() as session:
        changed = records.update_record(session, user, record["id"],
                                        records.RecordPatch(base_version=record["version"], round="第二轮"))
    check("stale-application", confirm(a, job).json()["reason"] == "selection-changed")
    job = start(a, changed)
    with SessionLocal() as session:
        profile = load_or_create_profile(session, user)
        profile.major = "信息工程"
        session.commit()
    check("stale-profile", confirm(a, job).json()["reason"] == "selection-changed")
    check("missing-transcript", start(a, seed(user, ready=False))["reason"] == "checklist-incomplete")
    check("missing-gpa", start(a, seed(user, complete=False))["reason"] == "missing-profile")
    check("no-spurious-launch", len(launches) == 2)

    broken = FastAPI()
    broken.include_router(router(store, claims, lambda values: {"sent": True}))
    c = client(broken, other)
    unknown = start(c, seed(other))
    check("receipt-is-not-completion", confirm(c, unknown).json()["reason"] == "effect-unconfirmed")
    check("unknown-never-retried", confirm(c, unknown).status_code == 409)
    malformed = FastAPI()
    malformed.include_router(router(store, claims, lambda values: {**result, "verified": 1}))
    d = client(malformed, other)
    invalid_job = start(d, seed(other))
    check("strict-evidence-types", confirm(d, invalid_job).json()["reason"] == "effect-unconfirmed")
    store.close()
    if use_mini:
        guards = subprocess.check_output([MINI / ".venv/bin/python", "-IB", ROOT / "bench/mini_guards.py"],
                                         env=worker_env(), text=True, timeout=30)
        passed.extend("guard-" + name for name in json.loads(guards))
        host = {"source": "LeapAshore", "entry": "FastAPI TestClient", "result": result}
    report = {"passed": passed, "checks": len(passed), "realPreviews": len(launches), "host": host,
              "audits": audits, "routes": routes,
              "langgraph": version("langgraph"), "database": "pgvector/pgvector:pg16",
              "leapashore": subprocess.check_output(
                  ["git", "-C", str(API), "rev-parse", "HEAD"], text=True).strip(),
              "workingTree": "local, including pending changes"}
    if use_mini:
        from hashlib import sha256
        report["miniSkydive"] = MINI.name.removeprefix("MiniSkydive-")
        report["modelRevision"] = json.loads((ROOT / "bench/model.json").read_text())["revision"]
        sources = ["bench/leapashore.py", "bench/mini_guards.py", "scripts/check-leapashore.py",
                   "scripts/mini_preview.py", "plugins/leapashore_cup/__init__.py",
                   "plugins/leapashore_cup/mini.py", "examples/study/form.js", "examples/study/preview.js",
                   "src/form/session.js", "src/form/order.js", "src/form/surface.js"]
        report["sourceSHA256"] = {file: sha256((ROOT / file).read_bytes()).hexdigest() for file in sources}
    print(json.dumps(report))
