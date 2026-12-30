"""Hermes native tool for the offline CUP preview. No shell or model access."""
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import threading

_ACTIVE = threading.Lock()
# These are the two approved synthetic profiles. Neither value supplies the other.
_LOCATIONS = (("上海", "浦东新区"), ("杭州", "西湖区"))
_SCHEMA = {
    "name": "cup_preview",
    "description": "填写本地虚构申请表并检查 12 个字段，停在预览页。不访问真实网站或提交申请。",
    "parameters": {
        "type": "object",
        "properties": {
            "city": {"type": "string", "enum": [city for city, _ in _LOCATIONS]},
            "district": {"type": "string", "enum": [district for _, district in _LOCATIONS]},
        },
        "required": ["city", "district"],
        "additionalProperties": False,
    },
}


def _preview(args):
    if (not isinstance(args, dict) or set(args) != {"city", "district"}
            or (args["city"], args["district"]) not in _LOCATIONS):
        return {"error": "unsupported-request"}
    if not _ACTIVE.acquire(blocking=False):
        return {"error": "busy"}
    try:
        root = Path(__file__).resolve().parents[2]
        node = shutil.which("node")
        if not node or not (root / "scripts/preview.js").is_file():
            return {"error": "cup-runtime-unavailable"}
        # Do not propagate the host's API keys or model configuration.
        env = {key: os.environ[key] for key in
               ("PATH", "HOME", "TMPDIR", "LANG", "PLAYWRIGHT_BROWSERS_PATH", "CUP_CHROMIUM")
               if key in os.environ}
        run = subprocess.run([node, "scripts/preview.js", args["city"], args["district"]], cwd=root, env=env,
                             capture_output=True, text=True, timeout=30, check=True)
        result = json.loads(run.stdout)
        expected = {"state": "preview", "source": "local-synthetic-form",
                    "checked": 12, "city": args["city"], "district": args["district"],
                    "submitAttempts": 0}
        return expected if (result == expected and
                            all(type(result[k]) is type(v) for k, v in expected.items())) else {
            "error": "preview-unconfirmed"}
    except (OSError, ValueError, subprocess.SubprocessError):
        return {"error": "preview-unavailable"}
    finally:
        _ACTIVE.release()


def preview(args):
    return json.dumps(_preview(args), ensure_ascii=False)


_STUDY = {
    "name": "cup_prepare_study",
    "description": "核对本次已选的虚构留学申请，生成本地预览确认卡。须由使用者另行确认。",
    "parameters": {"type": "object", "properties": {}, "additionalProperties": False},
}
_CHECK = {
    "name": "leapashore_readiness",
    "description": "只查询本次虚构留学申请的个人资料及自查清单是否完整。",
    "parameters": {"type": "object", "properties": {}, "additionalProperties": False},
}


def _study(args, action):
    # The harness attaches a single-use channel to a selected application.
    # No model-selected identity, application id, URL, confirmation or ticket.
    if not isinstance(args, dict) or args:
        return json.dumps({"error": "unsupported-request"})
    if not _ACTIVE.acquire(blocking=False):
        return json.dumps({"error": "busy"})
    try:
        if (os.environ.get("CUP_LAB") != "hermes-isolated" or
                os.environ.get("CUP_STUDY_SCOPE") != action):
            return json.dumps({"error": "study-unavailable"})
        fd = int(os.environ.pop("CUP_PREPARE_FD"))
        with socket.socket(fileno=fd) as channel:
            channel.settimeout(20)
            channel.sendall(json.dumps({"action": action}).encode() + b"\n")
            with channel.makefile("rb") as response:
                receipt = json.loads(response.readline(8192))
        success = "awaiting" if action == "prepare" else "ready"
        if receipt == {"state": success} or receipt == {"state": "blocked"}:
            return json.dumps(receipt)
    except (KeyError, OSError, TypeError, ValueError):
        pass
    finally:
        _ACTIVE.release()
    return json.dumps({"error": "study-unavailable"})


def prepare_study(args):
    return _study(args, "prepare")


def check_study(args):
    return _study(args, "check")


def register(ctx):
    ctx.register_tool(name="cup_preview", toolset="cup_preview", schema=_SCHEMA,
                      description=_SCHEMA["description"], handler=preview)
    if os.environ.get("CUP_LAB") == "hermes-isolated" and "CUP_PREPARE_FD" in os.environ:
        schema, handler = (_CHECK, check_study) if os.environ.get("CUP_STUDY_SCOPE") == "check" else (
            _STUDY, prepare_study)
        ctx.register_tool(name=schema["name"], toolset="cup_preview", schema=schema,
                          description=schema["description"], handler=handler)
