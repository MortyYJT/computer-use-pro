"""Line-delimited approval and pause/resume frames for the local test host."""
import json
import os
import select
import sys
import time


def approval(decision, ticket):
    """Return True, False or None for invalid, stale or absent consent."""
    if (not isinstance(decision, dict) or set(decision) != {"ticket", "approve"}
            or decision["ticket"] != ticket or type(decision["approve"]) is not bool):
        return None
    return decision["approve"]


def read(timeout):
    # Read just one frame. Buffered readline could prefetch a pause sent alongside
    # the approval, making the next select() wait forever for an already-read byte.
    end = time.monotonic() + timeout
    data = bytearray()
    fd = sys.stdin.fileno()
    while len(data) < 4096:
        remaining = end - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            return None
        byte = os.read(fd, 1)
        if not byte:
            return None
        if byte == b"\n":
            try:
                obj = json.loads(data)
                return obj if isinstance(obj, dict) else None
            except (ValueError, UnicodeError):
                return None
        data.extend(byte)
    return None


class Control:
    """One short-lived task. The worker receives only gate signals, never the approval channel."""
    def __init__(self):
        self.enabled = False
        self.ticket = None
        self.held = False
        self.closed = False
        self.reader, self.writer = os.pipe()
        self.buffer = bytearray()

    def poll(self):
        if self.closed:
            return True
        while select.select([sys.stdin], [], [], 0)[0]:
            chunk = os.read(sys.stdin.fileno(), 4096)
            if not chunk or not self.ticket or len(self.buffer) + len(chunk) > 4096:
                self.closed = True
                return True
            self.buffer.extend(chunk)
            while b"\n" in self.buffer:
                line, _, self.buffer = self.buffer.partition(b"\n")
                try:
                    body = json.loads(line)
                except (ValueError, UnicodeError):
                    self.closed = True
                    return True
                expected = "resume" if self.held else "pause"
                if body != {"ticket": self.ticket, "control": expected}:
                    self.closed = True
                    return True
                self.held = not self.held
                os.write(self.writer, b"P" if self.held else b"R")
        return False

    def close(self):
        os.close(self.reader)
        os.close(self.writer)
