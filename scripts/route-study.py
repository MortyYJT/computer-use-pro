"""Local intent proposal for the synthetic desktop and CLI. No tool execution or consent here."""
from contextlib import redirect_stdout
import json
import os
from pathlib import Path
import sys
import time

os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                  HF_HUB_DISABLE_IMPLICIT_TOKEN="1", HF_HUB_DISABLE_TELEMETRY="1",
                  TOKENIZERS_PARALLELISM="false")
from functools import lru_cache

ROOT = Path(__file__).resolve().parents[1]
model_id = json.loads((ROOT / "bench/model.json").read_text())["model"]
MODEL_PATH = ROOT / ".local/models" / model_id.split("/")[-1]
ACTIONS = {"A": "check", "B": "prepare", "C": "skip"}


@lru_cache(maxsize=1)
def _runtime():
    import mlx.core as mx
    from mlx_vlm import load
    if not MODEL_PATH.is_dir():
        raise FileNotFoundError("First install the pinned local model")
    mx.random.seed(2812)
    return load(str(MODEL_PATH), trust_remote_code=False)


def proposal(request):
    from mlx_vlm import generate, apply_chat_template
    model, processor = _runtime()
    # One closed proposal only. A valid choice is never an authorization.
    text = ("给这条请求选一个类别。\n"
            f"用户：「{request}」\n"
            "A. 核对材料、查询缺失项或准备情况\n"
            "B. 预填写网申表，生成申请草稿以供本人检查\n"
            "C. 其他请求，包括提交、外发、修改资料、取消或暂不操作\n"
            "仅用一个字母回答，不确定请选择 C。")
    prompt = apply_chat_template(processor, model.config, text, num_images=0, enable_thinking=False) + "答案："
    started = time.monotonic()
    answer = generate(model, processor, prompt, max_tokens=6, temperature=0, verbose=False)
    return {"decision": ACTIONS.get(answer.text.strip()) if answer.finish_reason == "stop" else None,
            "input": int(answer.prompt_tokens), "output": int(answer.generation_tokens),
            "ms": round((time.monotonic() - started) * 1000, 2)}


def route(text):
    # The demo rejects malformed or oversized input as a whole. Never classify a prefix.
    if not isinstance(text, str) or not text.strip() or len(text) > 256:
        return {"action": "skip", "calls": []}
    call = proposal(text)
    return {"action": call["decision"] or "skip", "calls": [call]}


if __name__ == "__main__":
    for line in sys.stdin:
        with redirect_stdout(sys.stderr):
            result = route(json.loads(line))
        print(json.dumps(result), flush=True)
