"""Offline benchmark proposals from one model. No permission to execute actions."""
import base64
from contextlib import redirect_stdout
import io
import json
import os
from pathlib import Path
import sys
import time

os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                  HF_HUB_DISABLE_IMPLICIT_TOKEN="1", HF_HUB_DISABLE_TELEMETRY="1",
                  TOKENIZERS_PARALLELISM="false")
from PIL import Image
from mlx_vlm import load, generate, apply_chat_template
import mlx.core as mx

root = Path(__file__).resolve().parents[1]
name = json.loads((root / "bench/model.json").read_text())["model"]
path = root / ".local/models" / name.split("/")[-1]
if not path.is_dir():
    raise FileNotFoundError("Use scripts/get-model.py before offline inference")


def infer(message, *, image=None, limit=8):
    prompt = apply_chat_template(processor, model.config, message, num_images=int(image is not None),
                                 enable_thinking=False)
    result = generate(model, processor, prompt, image=[image] if image else None, max_tokens=limit,
                      temperature=0, verbose=False)
    usage = {"input": int(result.prompt_tokens), "output": int(result.generation_tokens),
             "cached": int(result.cached_tokens), "stop": result.finish_reason}
    return result.text.strip() if result.finish_reason == "stop" else None, usage


def choose(question):
    target, other = question["target"], question["other"]
    if target == other or not all(isinstance(s, str) and s.strip() for s in (target, other)):
        raise ValueError("invalid-fields")
    data = {"目标用途": target, "另一用途": other}
    image = None
    if "image" in question:
        image = Image.open(io.BytesIO(base64.b64decode(question["image"], validate=True))).convert("RGB")
        options = "图中与这两个用途对应的同一行候选框，左为 A，右为 B。"
    else:
        a, b = question["options"]
        data.update(A=a, B=b)
        options = "候选框的标签见 A 和 B。"
    if "original" in question:
        data["目标材料"] = question["original"]
    message = (options + "判断哪个候选框对应目标用途。只回答 A 或 B，无法确定回答 ?。\n"
               + json.dumps(data, ensure_ascii=False))
    answer, usage = infer(message, image=image)
    return {"choice": answer if answer in ("A", "B") else None, **usage}


def buttons(question):
    labels = question["labels"]
    data = {"instruction": question["instruction"], "buttons": dict(enumerate(labels, 1))}
    message = ("Read the instruction and select visible buttons in the requested order. "
               "Return only a JSON array of their integer IDs. Return [] if uncertain.\n"
               + json.dumps(data, ensure_ascii=False))
    answer, usage = infer(message, limit=48)
    try:
        ids = json.loads(answer) if answer else None
    except json.JSONDecodeError:
        ids = None
    if not isinstance(ids, list) or not all(type(i) is int and 1 <= i <= len(labels) for i in ids):
        ids = []
    return {"steps": [labels[i - 1] for i in ids], **usage}


with redirect_stdout(sys.stderr):
    mx.random.seed(2812)
    model, processor = load(str(path), trust_remote_code=False)
print(json.dumps({"ready": True, "model": name}), flush=True)
for line in sys.stdin:
    try:
        started = time.monotonic()
        with redirect_stdout(sys.stderr):
            question = json.loads(line)
            response = buttons(question) if question.get("kind") == "buttons" else choose(question)
        response["modelMs"] = round((time.monotonic() - started) * 1000, 2)
    except Exception as exc:
        response = {"error": type(exc).__name__}
    print(json.dumps(response), flush=True)
