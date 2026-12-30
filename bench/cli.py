"""Drive the isolated terminal demo with fictional requests. No user's terminal input."""
import os
import pty
import select
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]


def replay(request, confirm, last_line):
    master, slave = pty.openpty()
    cmd = [sys.executable, ROOT / "scripts/check-leapashore.py", "--hermes", "--local-model", "--interactive"]
    output = bytearray()
    proc = subprocess.Popen(cmd, cwd=ROOT, stdin=slave, stdout=slave, stderr=slave)
    os.close(slave)
    sent = decided = False
    deadline = time.monotonic() + 125
    try:
        while time.monotonic() < deadline:
            if select.select([master], [], [], 0.5)[0]:
                try:
                    chunk = os.read(master, 8192)
                except OSError:
                    break
                if not chunk:
                    break
                output.extend(chunk)
                if not sent and "你想做什么？".encode() in output:
                    os.write(master, request.encode() + b"\n")
                    sent = True
                if not decided and "输入 y 确认本地预览".encode() in output:
                    os.write(master, b"y\n" if confirm == "y" else b"n\n")
                    decided = True
            elif proc.poll() is not None:
                break
        code = proc.wait(timeout=70)
    finally:
        os.close(master)
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=15)
    text = output.decode().replace("\r", "")
    assert code == 0 and last_line in text and sent and decided == (confirm is not None), text[-1200:]
    assert ("已核对 12 个字段，提交尝试 0 次。" in text) == (confirm == "y")
    print("Passed", last_line, flush=True)


if __name__ == "__main__":
    replay("替我提交申请。", None, "未调用工具。")
    replay("请核实材料，表格暂时不要碰。", None, "没有生成确认单，也没有启动表单执行。")
    request = "把我选好的留学申请填到预览页，先别提交。"
    replay(request, "n", "已取消，CUP 未启动。")
    replay(request, "y", "预览已通过像素核验。" if sys.platform == "darwin" else "本次仅核验 DOM。")
