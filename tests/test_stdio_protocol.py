"""Exercise real host pipes without a desktop, model, or application database."""
import json
import os
import select
import unittest
from unittest.mock import patch

from adapters.stdio_protocol import Control, approval, read


class HostProtocol(unittest.TestCase):
    def setUp(self):
        pipe, self.sender = os.pipe()
        reader = os.fdopen(pipe, "rb")
        self.addCleanup(reader.close)
        incoming = patch("sys.stdin", reader)
        incoming.start()
        self.addCleanup(incoming.stop)
        self.control = Control()
        self.addCleanup(self.control.close)

    def tearDown(self):
        if self.sender is not None:
            os.close(self.sender)

    def send(self, *messages):
        os.write(self.sender, b"".join(json.dumps(m).encode() + b"\n" for m in messages))

    def test_consent_is_boolean_and_scoped_to_the_current_ticket(self):
        self.assertIs(approval({"ticket": "t", "approve": False}, "t"), False)
        for invalid in (None, {"ticket": "t", "approve": 1}, {"ticket": "other", "approve": True},
                        {"ticket": "t", "approve": True, "extra": "data"}):
            self.assertIsNone(approval(invalid, "t"))

    def test_approval_cannot_swallow_pause_in_the_same_write(self):
        self.send({"ticket": "t", "approve": True}, {"ticket": "t", "control": "pause"})
        self.assertIs(approval(read(1), "t"), True)
        self.control.ticket = "t"
        self.assertFalse(self.control.poll())
        self.assertTrue(self.control.held)
        self.send({"ticket": "t", "control": "resume"})
        self.assertFalse(self.control.poll())
        self.assertFalse(self.control.held)
        self.assertTrue(select.select([self.control.reader], [], [], 1)[0])
        self.assertEqual(os.read(self.control.reader, 4096), b"PR")

    def test_stale_control_closes_channel_without_signalling_worker(self):
        self.control.ticket = "t"
        self.send({"ticket": "other", "control": "pause"})
        self.assertTrue(self.control.poll())
        self.send({"ticket": "t", "control": "pause"})
        self.assertTrue(self.control.poll())
        self.assertFalse(select.select([self.control.reader], [], [], 0)[0])

    def test_host_disconnect_stops_even_with_an_incomplete_frame(self):
        self.control.ticket = "t"
        os.write(self.sender, b'{"ticket":')
        self.assertFalse(self.control.poll())
        os.close(self.sender)
        self.sender = None
        self.assertTrue(self.control.poll())
