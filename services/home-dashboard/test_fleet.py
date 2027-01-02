import http.client
import io
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import threading
import time
import unittest
from unittest.mock import Mock, patch

import fleet
import report
import server


SAMPLE = {"revision": "a" * 40, "generation": 12, "system": "1" * 32,
          "state": "automatic", "reboot": False}


class FleetTests(unittest.TestCase):
    def test_denied_post_consumes_only_a_bounded_body_before_replying(self):
        for length, consumed in [("3", 3), ("0", 0), ("1025", 0), ("invalid", 0)]:
            with self.subTest(length=length):
                request = Mock(path="/forge/report", server=Mock(peers={}),
                               headers={"X-Forge-Peer": "unknown", "Content-Length": length},
                               rfile=io.BytesIO(b"bad trailing bytes"))
                request.reply.side_effect = lambda status: self.assertEqual(request.rfile.tell(), consumed)
                fleet.Reports.do_POST(request)
                request.reply.assert_called_once_with(403)

    def test_strict_payload(self):
        self.assertTrue(fleet.valid(SAMPLE))
        self.assertTrue(fleet.valid(SAMPLE | {"revision": "uncommitted", "reboot": None, "generation": None}))
        for invalid in [{"name": "another"}, {"revision": "main"}, {"system": "/etc/passwd"},
                        {"seen": 123}, {"generation": True}, {"reboot": "yes"}, {"state": ["ok"]}]:
            self.assertFalse(fleet.valid(SAMPLE | invalid))

    def test_history_includes_rollback_but_not_heartbeats(self):
        initial = fleet.record({}, SAMPLE, 10)
        current = fleet.record(initial, SAMPLE | {"state": "pending"}, 11)
        self.assertEqual(current["seen"], 11)
        self.assertEqual(current["history"], initial["history"])
        for n in range(13, 30):
            current = fleet.record(current, SAMPLE | {"generation": n}, n)
        restored = fleet.record(current, SAMPLE, 30)
        self.assertEqual([r["generation"] for r in restored["history"]], [12, *range(29, 20, -1)])

    def test_profile_and_boot_drift(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            system = root / "system-17-link"
            profile = root / "system"
            system.mkdir()
            profile.symlink_to(system.name)
            self.assertEqual(report.generation(system, profile), 17)
            self.assertIsNone(report.generation(root, profile))
            self.assertIsNone(report.reboot_needed(system, root / "missing"))
            self.assertFalse(report.reboot_needed(system, system))
            self.assertFalse(report.reboot_needed(system, root))
            (system / "kernel").touch()
            self.assertTrue(report.reboot_needed(system, root))

    def test_comin_status(self):
        with patch.object(report.sys, "platform", "linux"), patch.dict(os.environ, FORGE_COMIN="1"), \
                patch.object(Path, "exists", lambda path: path.name == "enable-comin"), \
                patch.object(subprocess, "run") as run:
            run.return_value.returncode = 1
            self.assertEqual(report.mode(), "failed")
            run.return_value.returncode = 0
            run.return_value.stdout = b"Confirmation needed for deploying"
            run.return_value.stderr = b""
            self.assertEqual(report.mode(), "pending")
            run.return_value.stdout = b"No confirmation required"
            self.assertEqual(report.mode(), "automatic")

    def test_invalid_cached_reports_are_ignored(self):
        row = fleet.record({}, SAMPLE, 100)
        self.assertTrue(fleet.valid_record(row))
        self.assertFalse(fleet.valid_record(None))
        self.assertFalse(fleet.valid_record({}))
        for invalid in [{"seen": "old"}, {"history": [None]}, {"history": []},
                        {"history": [{"seen": 90}]}, {"state": "ok"}, {"unexpected": True}]:
            self.assertFalse(fleet.valid_record(row | invalid))

    def test_private_export_treats_inactive_stale_and_unreported_separately(self):
        hosts = {"one": {"active": True}, "future": {"active": False}, "two": {"active": True}}
        now = int(time.time())
        with tempfile.TemporaryDirectory() as tmp, patch.object(server, "STATUS", Path(tmp)), patch.dict(
                os.environ, FORGE_HOSTS=json.dumps(hosts)):
            self.assertIsNone(server.deployments(now)["release"])
            (Path(tmp) / "release").write_text("a" * 40 + "\trefs/heads/forge-release\n")
            row = fleet.record({}, SAMPLE, now)
            (Path(tmp) / "reports.json").write_text(json.dumps({"one": row, "future": row, "two": {}, "unlisted": row}))
            view = server.deployments(now + 2)
            self.assertEqual(view["release"], SAMPLE["revision"])
            self.assertFalse(view["machines"][0]["stale"])
            self.assertEqual(len(view["machines"]), 3)
            for machine in view["machines"][1:]:
                self.assertNotIn("report", machine)
            later = server.deployments(now + 700)
            self.assertIsNone(later["release"])
            self.assertTrue(later["machines"][0]["stale"])
            self.assertEqual(later["machines"][0]["report"]["revision"], SAMPLE["revision"])

    def test_peer_is_the_only_identity_and_history_survives_restart(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / "api.sock"

            def send(peer, payload=None, expected=403):
                conn = http.client.HTTPConnection("localhost")
                conn.sock = socket.socket(socket.AF_UNIX)
                conn.sock.connect(str(path))
                try:
                    headers = {"X-Forge-Peer": peer, "X-Forwarded-For": "reader"}
                    if payload is None:
                        conn.request("GET", "/forge/status", headers=headers)
                    else:
                        conn.request("POST", "/forge/report", json.dumps(payload), headers)
                    response = conn.getresponse()
                    self.assertEqual(response.status, expected)
                    return response.read()
                finally:
                    conn.close()

            with fleet.Collector(path, root, {"writer": "one"}, "reader") as collector:
                worker = threading.Thread(target=collector.serve_forever, daemon=True)
                worker.start()
                try:
                    send("unknown", SAMPLE)
                    send("writer", SAMPLE | {"host": "another"}, 400)
                    send("writer", SAMPLE, 204)
                    send("writer")
                    data = json.loads(send("reader", expected=200))
                    self.assertEqual(list(data), ["one"])
                finally:
                    collector.shutdown()
                    worker.join()
            with fleet.Collector(path, root, {"writer": "one"}, "reader") as collector:
                self.assertEqual(collector.reports, data)
