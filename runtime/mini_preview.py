"""Run one MiniSkydive task inside a synthetic, network-blocked study portal."""
import asyncio
import base64
from contextlib import redirect_stdout
import io
import json
import os
from pathlib import Path
import subprocess
import select
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
URL = "https://cup.test/"
WIDTH, HEIGHT = 820, 760
os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                  HF_HUB_DISABLE_IMPLICIT_TOKEN="1", HF_HUB_DISABLE_TELEMETRY="1",
                  TOKENIZERS_PARALLELISM="false")
from PIL import Image
from playwright.async_api import async_playwright
from skydive_agent.config import AppConfig
from skydive_agent.agent.runtime import SkyDiveRuntime
from skydive_agent.llm.client import LLMCallResult
from skydive_agent.types import ScreenFrame, ActionResult


def stage(name, **fields):
    if "CUP_STAGE_FD" in os.environ:
        os.write(int(os.environ["CUP_STAGE_FD"]), (json.dumps({"event": name, **fields}) + "\n").encode())


def checkpoint():
    """Acknowledge a hold at an action boundary, then wait for explicit resumption."""
    if "CUP_CONTROL_FD" not in os.environ:
        return False
    fd = int(os.environ["CUP_CONTROL_FD"])
    if not select.select([fd], [], [], 0)[0]:
        return False
    if os.read(fd, 1) != b"P":
        raise InterruptedError("invalid-control")
    stage("paused")
    if not select.select([fd], [], [], 60)[0] or os.read(fd, 1) != b"R":
        raise InterruptedError("no-resume")
    stage("resumed")
    return True


def latest_image(messages):
    for message in reversed(messages):
        content = message["content"]
        if isinstance(content, list):
            for part in reversed(content):
                if part.get("type") == "image_url":
                    url = part["image_url"]["url"]
                    if url.startswith("data:image/jpeg;base64,"):
                        return base64.b64decode(url.split(",", 1)[1], validate=True)
    raise ValueError("missing-browser-frame")


class LocalModel:
    """Adapt the two runtime calls to a small offline VLM with a closed action set."""
    last_ttft_ms = None

    def __init__(self, page, target):
        import mlx.core as mx
        from mlx_vlm import load
        self.name = json.loads((ROOT / "bench/model.json").read_text())["model"]
        mx.random.seed(2812)
        self.model, self.processor = load(str(ROOT / ".local/models" / self.name.split("/")[-1]),
                                          trust_remote_code=False)
        self.page, self.target = page, target
        self.usage = []
        self.choice = self.review = None
        self.first = None

    def infer(self, jpeg, prompt):
        from mlx_vlm import apply_chat_template, generate
        image = Image.open(io.BytesIO(jpeg)).convert("RGB")
        prompt = apply_chat_template(self.processor, self.model.config, prompt, num_images=1,
                                     enable_thinking=False)
        prompt += "答案（仅选项）："
        reply = generate(self.model, self.processor, prompt, image=[image],
                         max_tokens=8, temperature=0, verbose=False)
        self.last_usage = {"prompt_tokens": int(reply.prompt_tokens),
                           "completion_tokens": int(reply.generation_tokens)}
        self.usage.append({"input": self.last_usage["prompt_tokens"],
                           "output": self.last_usage["completion_tokens"]})
        if "CUP_CONTROL_FD" in os.environ:
            stage("usage", calls=len(self.usage), tokens=sum(c["input"] + c["output"] for c in self.usage))
        return reply.text.strip() if reply.finish_reason == "stop" else None

    async def stream_fast_action(self, messages):
        checkpoint()
        stage("choosing")
        self.first = latest_image(messages)
        buttons = self.page.locator("#sheet button")
        options = await buttons.all_inner_texts()
        if len(options) != 2 or len(set(options)) != 2:
            raise ValueError("ambiguous-target")
        prompt = (f"A. {options[0]}\nB. {options[1]}\n"
                  f"请选择「{self.target}」对应的按钮。只回答一个字母 A 或 B，不确定回答 ?。")
        answer = self.infer(self.first, prompt)
        if answer not in ("A", "B"):
            raise ValueError("no-confident-selection")
        self.choice = answer
        box = await buttons.nth(("A", "B").index(answer)).bounding_box()
        if not box:
            raise ValueError("selection-disappeared")
        x, y = (round(box[axis] + box[size] / 2) for axis, size in (("x", "width"), ("y", "height")))
        yield f"click {x} {y}\n"

    async def reflect_low_thinking(self, messages):
        checkpoint()
        stage("reviewing")
        jpeg = latest_image(messages)
        if jpeg == self.first:
            raise ValueError("stale-frame")
        answer = self.infer(jpeg, "根据当前截图，页面是否已显示“核对申请”和填写内容？只回答 YES 或 NO。")
        self.review = answer if answer in ("YES", "NO") else None
        return LLMCallResult(content=json.dumps({"task_completed": self.review == "YES",
            "should_continue": False, "next_action_plan": ""}), usage=self.last_usage)


class Portal:
    """The only execution capability is one click on the authorized fixture entry."""
    def __init__(self, page, target, values):
        self.page, self.target, self.values = page, target, values
        self.clicks = 0
        self.outcome = None
        self.after = None
        self.unexpected = 0
        self.loaded = False

    async def route(self, route):
        request = route.request
        if (not self.loaded and request.url == URL and request.method == "GET" and
                request.resource_type == "document"):
            self.loaded = True
            await route.fulfill(content_type="text/html; charset=utf-8", body="""
                <!doctype html><html lang="zh"><meta charset="utf-8"><title>本地模拟网申</title>
                <header><div class="brand"><span class="logo">L</span>LeapAshore</div>
                <span class="isolated">CUP 本地演示 · 虚构资料 · 禁止提交</span></header>
                <main><section class="panel"><div class="top">模拟网申门户</div>
                <div id="sheet"></div></section></main></html>""")
        else:
            self.unexpected += 1
            await route.abort()

    async def open(self, reverse):
        fixture = json.loads(subprocess.check_output(["node", "--input-type=module", "-e",
            "import {bundle} from './scripts/build-demo.js';"
            "import {labels} from './examples/study/form.js';"
            "console.log(JSON.stringify({labels, bundle:await bundle('examples/study/preview.js')}))"],
            cwd=ROOT, text=True))
        self.labels = fixture["labels"]
        if "CUP_CONTROL_FD" in os.environ:
            async def gate():
                await asyncio.to_thread(checkpoint)
            await self.page.expose_function("cupBeforeField", gate)
        await self.page.context.route("**/*", self.route)
        await self.page.context.set_offline(True)
        await self.page.goto(URL)
        await self.page.add_style_tag(path=ROOT / "examples/form/base.css")
        await self.page.add_script_tag(content=fixture["bundle"])
        entries = [self.target, "海湾大学（虚构） · " + self.values["program"]]
        await self.page.evaluate("""entries => {
          const sheet = document.querySelector('#sheet')
          const title = document.createElement('h2')
          title.textContent = '选择申请'
          sheet.append(title)
          for (const [index, label] of entries.entries()) {
            const row = document.createElement('div')
            row.style.margin = '24px 0'
            row.append(String.fromCharCode(65 + index) + '　')
            const button = document.createElement('button')
            button.textContent = label
            button.onclick = event => {
              if (event.isTrusted && !window.selected) window.selected = button
            }
            row.append(button)
            sheet.append(row)
          }
        }""", entries[::-1] if reverse else entries)
        target = self.page.get_by_role("button", name=self.target, exact=True)
        if await target.count() != 1:
            raise ValueError("ambiguous-target")
        self.authorized = await target.element_handle()

    async def execute(self, cmd, frame):
        if (self.clicks or cmd.verb != "click" or set(cmd.args) != {"x", "y"} or
                self.page.url != URL or self.unexpected):
            return ActionResult(cmd, ok=False, error="outside-scope")
        # After resuming we still resolve the original element and re-check the live hit below.
        checkpoint()
        x, y = cmd.args["x"], cmd.args["y"]
        hit = await self.authorized.evaluate("""(authorized, [x, y]) => {
          const el = document.elementFromPoint(x,y)
          const buttons = [...document.querySelectorAll('#sheet button')]
          return el === authorized && buttons.includes(el) && !el.disabled &&
            buttons.filter(b => b.innerText === el.innerText).length === 1
            ? el.innerText : null
        }""", [x, y])
        if hit != self.target:
            return ActionResult(cmd, ok=False, error="unauthorized-target")
        self.clicks += 1
        await self.page.mouse.click(x, y)
        if (self.page.url != URL or self.unexpected or not await self.authorized.evaluate(
                "(el, name) => el.isConnected && window.selected === el && el.innerText === name",
                self.target)):
            return ActionResult(cmd, ok=False, error="unconfirmed-click")
        checkpoint()
        stage("filling")
        self.outcome = await self.page.evaluate("values => window.cupPreview({values})", self.values)
        return ActionResult(cmd, ok=self.outcome.get("state") == "preview")

    async def capture(self, seq):
        if self.page.url != URL or self.unexpected:
            raise ValueError("unexpected-network")
        return ScreenFrame(await self.page.screenshot(type="jpeg", quality=90), WIDTH, HEIGHT, seq=seq)

    async def after_action(self, seq):
        # MiniSkydive annotates its copy with the last click. Compare raw browser
        # frames before and after inference, not its re-encoded pointer overlay.
        frame = await self.capture(seq)
        self.after = frame.jpeg_bytes
        return frame

    async def verify(self):
        checkpoint()
        if (not self.after or self.clicks != 1 or self.unexpected or self.page.url != URL or
                len(self.page.context.pages) != 1 or not self.outcome or
                self.outcome.get("state") != "preview" or self.outcome.get("submitAttempts") != 0):
            return False
        headings = await self.page.locator("fieldset:visible legend").all_inner_texts()
        rows = await self.page.locator(".preview dl:visible > *").evaluate_all(
            "items => items.map(el => [el.tagName, el.innerText])")
        expected = [[tag, text] for key, label in self.labels.items()
                    for tag, text in (("DT", label), ("DD", self.values[key]))]
        return (headings == ["核对申请"] and rows == expected and
                (await self.capture(3)).jpeg_bytes == self.after)


async def preview(values):
    start = time.monotonic()
    target = values["school"] + " · " + values["program"]
    cfg = AppConfig()
    cfg.context.persistent_desktop_memory = cfg.context.restore_recent_memory = False
    cfg.context.prefill_on_rollover = False
    cfg.agent.allow_slow_bash = cfg.agent.auto_capture_screen = cfg.agent.proactive_screen_watch = False
    cfg.agent.max_steps_per_task = cfg.agent.fast_burst_max_steps = 1
    cfg.agent.reflect_mode, cfg.agent.dry_run = "always", False
    cfg.asr.mode, cfg.vad.backend = "mock", "energy"
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        try:
            context = await browser.new_context(service_workers="block",
                                                viewport={"width": WIDTH, "height": HEIGHT})
            page = await context.new_page()
            portal = Portal(page, target, values)
            await portal.open("--reverse" in sys.argv)
            stage("loading")
            model = LocalModel(page, target)
            before = await portal.capture(1)
            with tempfile.TemporaryDirectory() as scratch:
                cfg.context.runs_dir = scratch
                runtime = SkyDiveRuntime(cfg, llm=model, executor=portal, fresh_frame_provider=portal.after_action)
                try:
                    runtime.update_frame(before.jpeg_bytes, WIDTH, HEIGHT)
                    report = await runtime.submit_text("打开" + target + "并核对本地预览，不提交。")
                finally:
                    await runtime.aclose()
            audit = {"runtime": type(runtime).__name__, "status": report["status"], "model": model.name,
                     "choice": model.choice, "review": model.review, "clicks": portal.clicks,
                     "usage": model.usage, "unexpectedRequests": portal.unexpected,
                     "elapsedMs": round(1000 * (time.monotonic() - start))}
            checked = (report["status"] == "completed" and model.review == "YES" and
                       model.first == before.jpeg_bytes and await portal.verify())
            if not checked:
                print("Unconfirmed preview", audit, report.get("error", ""), file=sys.stderr)
            elif "CUP_STAGE_FD" in os.environ:
                audit["frames"] = [base64.b64encode(data).decode("ascii")
                                   for data in (before.jpeg_bytes, portal.after)]
            elif "--evidence" in sys.argv:
                directory = Path(tempfile.mkdtemp(prefix="preview-", dir=ROOT / ".local/mini"))
                (directory / "before.jpg").write_bytes(before.jpeg_bytes)
                (directory / "after.jpg").write_bytes(portal.after)
                audit["evidence"] = str(directory)
            return {"outcome": portal.outcome if checked else None, "audit": audit}
        finally:
            await browser.close()


if __name__ == "__main__":
    if os.environ.get("CUP_LAB") != "ephemeral":
        raise SystemExit("Use npm run demo:mini with the isolated LeapAshore fixture")
    with redirect_stdout(sys.stderr):
        report = asyncio.run(preview(json.load(sys.stdin)))
    print(json.dumps(report))
