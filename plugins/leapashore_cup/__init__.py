"""Opt-in LeapAshore subgraph. Only the synthetic, local application preview is enabled."""
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import subprocess
from typing import Callable, TypedDict
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException
from langchain_core.runnables import RunnableConfig
from langgraph.graph import END, START, StateGraph
from langgraph.types import Command, interrupt
from pydantic import BaseModel, ConfigDict, StrictBool

from app.agent.tools import get_my_applications, get_my_profile
from app.db import SessionLocal
from app.deps import get_subject
from app.services import application_records as records

ROOT = Path(__file__).resolve().parents[2]


class Task(TypedDict, total=False):
    application: str
    snapshot: str
    target: str
    approved: bool
    result: dict


class Start(BaseModel):
    model_config = ConfigDict(extra="forbid")
    application: UUID


class Decision(BaseModel):
    model_config = ConfigDict(extra="forbid")
    approve: StrictBool


class Blocked(Exception):
    pass


def read_selection(config: RunnableConfig, key: str):
    """Scope comes from the host. Never give the browser all applications, notes or login data."""
    subject = config["configurable"]["client_id"]
    applications = json.loads(get_my_applications.invoke({}, config=config))
    selected = next((item for item in applications if item["id"] == key), None)
    if not selected:
        raise Blocked("not-found")
    if selected["kind"] != "manual":
        raise Blocked("unsupported-application")
    if not selected["customMaterials"] or not all(m["done"] for m in selected["customMaterials"]):
        raise Blocked("checklist-incomplete")
    profile = json.loads(get_my_profile.invoke({}, config=config))
    with SessionLocal() as session:
        try:
            current = records.read_record(session, subject, key)
        except records.RecordNotFound:
            raise Blocked("not-found") from None
    if any(current[k] != selected[k] for k in ("school", "name", "round", "customMaterials", "status")):
        raise Blocked("selection-changed")
    values = {
        "school": selected["school"], "program": selected["name"], "round": selected["round"],
        "intake": profile["intake"], "degree": profile["target_degree_level"],
        "field": profile["target_field"], "university": profile["school_name"],
        "major": profile["major"], "english": profile["english_score"],
    }
    if not all(isinstance(v, str) and v.strip() for v in values.values()) or any(
            profile[k] is None for k in ("gpa_score", "gpa_scale")):
        raise Blocked("missing-profile")
    values["score"] = f"{profile['gpa_score']:g}/{profile['gpa_scale']:g}"
    # Bind the two remaining fields to a named, versioned local example attachment.
    values.update(project="萤火书架", description="为校园图书角设计借阅记录和到期提醒。")
    snapshot = hashlib.sha256(json.dumps(
        [key, current["version"], values], sort_keys=True, ensure_ascii=False).encode()).hexdigest()
    return snapshot, values


def run_local_preview(values, *, local_model=False, audit=None):
    # Fixed worker, no model-selected command, URL or profile. JSON is passed on
    # stdin, not a process argument. Only the coarse result returns to the graph.
    if os.environ.get("CUP_LAB") != "ephemeral":
        raise ValueError("synthetic-lab-only")
    env = {k: os.environ[k] for k in ("PATH", "HOME", "TMPDIR", "LANG",
                                      "CUP_CHROMIUM", "PLAYWRIGHT_BROWSERS_PATH") if k in os.environ}
    cmd = ["node", "scripts/study.js"] + (["--local-model"] if local_model else [])
    result = subprocess.run(cmd, cwd=ROOT, env=env,
                            input=json.dumps(values), text=True, capture_output=True,
                            check=True, timeout=45)
    report = json.loads(result.stdout)
    if audit is not None:
        audit({"usage": report["usage"], "vision": report["vision"]})
    return report["outcome"]


def build_graph(checkpointer, execute: Callable):
    def inspect(state: Task, config: RunnableConfig):
        try:
            version, values = read_selection(config, state["application"])
        except Blocked as exc:
            return {"result": {"state": "blocked", "reason": str(exc)}}
        return {"snapshot": version, "target": values["school"] + " · " + values["program"]}

    def confirm(state: Task):
        decision = interrupt({"type": "cup_preview", "target": state["target"], "fields": 12,
                              "scope": "仅填写本地模拟网申并停在预览，不上传、不提交、不改申请状态",
                              "notice": "只核对个人自查清单，未核实学校正式要求"})
        return {"approved": decision is True}

    def delegate(state: Task, config: RunnableConfig):
        if not state.get("approved"):
            return {"result": {"state": "declined"}}
        try:
            version, values = read_selection(config, state["application"])
        except Blocked as exc:
            return {"result": {"state": "blocked", "reason": str(exc)}}
        if version != state["snapshot"]:
            return {"result": {"state": "blocked", "reason": "selection-changed"}}
        try:
            outcome = execute(values)
        except (OSError, subprocess.SubprocessError, ValueError):
            outcome = None
        # An acknowledgement, partial result or timeout is never proof of completion.
        expected = {"state": "preview", "checked": 12, "submitAttempts": 0,
                    "verified": True, "source": "synthetic-study"}
        if (outcome != expected or not isinstance(outcome, dict) or
                any(type(outcome[key]) is not type(v) for key, v in expected.items())):
            return {"result": {"state": "blocked", "reason": "effect-unconfirmed"}}
        return {"result": expected}

    graph = StateGraph(Task)
    graph.add_node("inspect", inspect)
    graph.add_node("confirm", confirm)
    graph.add_node("delegate", delegate)
    graph.add_edge(START, "inspect")
    graph.add_conditional_edges("inspect", lambda s: END if s.get("result") else "confirm")
    graph.add_edge("confirm", "delegate")
    graph.add_edge("delegate", END)
    return graph.compile(checkpointer=checkpointer)


def router(checkpointer, claims: Path, execute=run_local_preview):
    """Mount in the local integration harness, with a separate one-shot claim store."""
    from sqlalchemy.engine import make_url
    from app.config import settings
    db_url = make_url(settings.database_url)
    if (os.environ.get("CUP_LAB") != "ephemeral" or db_url.host != "127.0.0.1"
            or db_url.database != "cup_lab"):
        raise ValueError("isolated-application-required")
    graph = build_graph(checkpointer, execute)
    api = APIRouter(prefix="/api/cup")
    with sqlite3.connect(claims) as db:
        db.execute("CREATE TABLE IF NOT EXISTS consumed (ticket TEXT PRIMARY KEY)")

    def cfg(subject, ticket):
        return {"configurable": {"client_id": subject, "thread_id": f"cup:{subject}:{ticket}"}}

    @api.post("/start")
    def start(payload: Start, subject: str = Depends(get_subject)):
        ticket = str(uuid4())
        response = graph.invoke({"application": str(payload.application)}, cfg(subject, ticket))
        if response.get("result"):
            return response["result"]
        return {"state": "awaiting", "ticket": ticket, "card": response["__interrupt__"][0].value}

    @api.post("/{ticket}/confirm")
    def confirm(ticket: UUID, payload: Decision, subject: str = Depends(get_subject)):
        config = cfg(subject, ticket)
        snapshot = graph.get_state(config)
        if not snapshot.values:
            raise HTTPException(404, "task-unavailable")
        if snapshot.next != ("confirm",):
            raise HTTPException(409, "not-awaiting")
        # Consume before invoking the graph. A crash after this point needs
        # reconciliation. Replaying the same click must never run a second worker.
        with sqlite3.connect(claims) as db:
            if not db.execute("INSERT OR IGNORE INTO consumed VALUES (?)", (str(ticket),)).rowcount:
                raise HTTPException(409, "already-consumed")
        response = graph.invoke(Command(resume=payload.approve), config)
        return response["result"]

    return api
