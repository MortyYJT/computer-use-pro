"""Exercise stale or out-of-scope actions in a disposable browser, without a model."""
import asyncio
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from mini_preview import Portal, WIDTH, HEIGHT, async_playwright
from skydive_agent.types import ActionCommand


async def check():
    passed = []

    def expect(name, ok):
        if not ok:
            raise AssertionError(name)
        passed.append(name)

    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        try:
            async def prepare():
                context = await browser.new_context(service_workers="block",
                                                    viewport={"width": WIDTH, "height": HEIGHT})
                page = await context.new_page()
                values = {"program": "测试项目", "school": "测试校"}
                portal = Portal(page, "测试校 · 测试项目", values)
                await portal.open(False)
                for key in portal.labels:
                    values.setdefault(key, "示例 " + key)
                return portal, page

            async def point(page, index):
                box = await page.locator("#sheet button").nth(index).bounding_box()
                return ActionCommand("click", {"x": round(box["x"] + box["width"] / 2),
                    "y": round(box["y"] + box["height"] / 2)}, "fixture")

            gate, page = await prepare()
            a, b = await point(page, 0), await point(page, 1)
            expect("wrong-target-rejected", not (await gate.execute(b, None)).ok and not gate.clicks)
            expect("unexpected-verb-rejected", not (await gate.execute(
                   ActionCommand("type", {"text": "示例"}, "fixture"), None)).ok and not gate.clicks)
            await page.locator("#sheet button").first.evaluate("el => el.replaceWith(el.cloneNode(true))")
            expect("same-label-replacement-rejected", not (await gate.execute(a, None)).ok and not gate.clicks)
            await page.context.close()

            gate, page = await prepare()
            a = await point(page, 0)
            await page.locator("#sheet button").last.evaluate("(el, text) => el.innerText = text", gate.target)
            expect("ambiguous-target-rejected", not (await gate.execute(a, None)).ok and not gate.clicks)
            await page.evaluate("fetch('/unexpected').catch(() => null)")
            expect("extra-request-blocked", gate.unexpected == 1 and
                   (await gate.execute(a, None)).error == "outside-scope" and not gate.clicks)
            await page.context.close()

            gate, page = await prepare()
            a = await point(page, 0)
            if not (await gate.execute(a, None)).ok:
                raise AssertionError("fixture preview failed")
            await gate.after_action(2)
            expect("preview-intact", await gate.verify())
            expect("replayed-click-blocked", not (await gate.execute(a, None)).ok and gate.clicks == 1)
            await page.locator("header").evaluate("el => el.style.visibility = 'hidden'")
            expect("changed-frame-rejected", not await gate.verify())
            await page.locator("header").evaluate("el => el.style.visibility = 'visible'")
            await page.locator(".preview dd").evaluate_all("""([a,b]) => {
              const first = a.innerText
              a.innerText = b.innerText
              b.innerText = first
            }""")
            await gate.after_action(3)
            expect("swapped-values-rejected", not await gate.verify())
        finally:
            await browser.close()
    return passed


if __name__ == "__main__":
    print(json.dumps(asyncio.run(check())))
