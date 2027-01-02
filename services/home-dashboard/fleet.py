"""Nook's private report socket. nginx supplies the Tailscale peer, never the client."""
from http.server import BaseHTTPRequestHandler
import json
import os
from pathlib import Path
import re
from socketserver import UnixStreamServer
import time

STATES = {"manual", "automatic", "held", "disabled", "pending", "failed", "unknown", "maintenance"}


def valid_system(report):
    return (isinstance(report, dict)
            and isinstance(report["revision"], str)
            and re.fullmatch(r"[a-f0-9]{40}|uncommitted", report["revision"])
            and isinstance(report["system"], str)
            and re.fullmatch(r"[0-9a-z]{32}", report["system"])
            and (report["generation"] is None or
                 (type(report["generation"]) is int and 0 < report["generation"] < 10**9)))


def valid(report):
    return (isinstance(report, dict)
            and report.keys() == {"revision", "system", "generation", "reboot", "state"}
            and valid_system(report)
            and (report["reboot"] is None or type(report["reboot"]) is bool)
            and isinstance(report["state"], str) and report["state"] in STATES)


def valid_record(data):
    def timestamp(value):
        return type(value) is int and 0 < value < 2**40

    if not isinstance(data, dict):
        return False
    fields = data.copy()
    history = fields.pop("history", None)
    return (timestamp(fields.pop("seen", None)) and valid(fields)
            and isinstance(history, list) and 1 <= len(history) <= 10
            and all(isinstance(item, dict)
                    and item.keys() == {"revision", "system", "generation", "seen"}
                    and timestamp(item["seen"]) and valid_system(item)
                    for item in history))


def record(previous, report, now):
    # Heartbeats update freshness without filling the history. Record rollbacks too.
    history = previous.get("history", [])
    if not history or any(history[0][key] != report[key] for key in ("system", "generation", "revision")):
        history = [{key: report[key] for key in ("revision", "generation", "system")} | {"seen": now}, *history[:9]]
    return {**report, "seen": now, "history": history}


class Reports(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, body=b""):
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        # Headers and body can arrive separately. Closing on the headers alone
        # can break the sender's write before it receives our 403.
        body = self.rfile.read(length) if 0 < length <= 1024 else b""
        host = self.server.peers.get(self.headers.get("X-Forge-Peer"))
        if self.path != "/forge/report" or not host:
            return self.reply(403)
        if not body or len(body) != length:
            return self.reply(400)
        try:
            report = json.loads(body)
            if not valid(report):
                return self.reply(400)
        except (ValueError, RecursionError):
            return self.reply(400)
        path = self.server.directory / f"{host}.json"
        data = record(self.server.reports.get(host, {}), report, int(time.time()))
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(data))
        tmp.replace(path)
        self.server.reports[host] = data
        self.reply(204)

    def do_GET(self):
        if self.path != "/forge/status" or self.headers.get("X-Forge-Peer") != self.server.reader:
            return self.reply(403)
        self.reply(200, json.dumps(self.server.reports).encode())


class Collector(UnixStreamServer):
    def __init__(self, path, directory, peers, reader):
        self.directory = directory
        self.reader = reader
        self.peers = peers
        self.reports = {}
        for host in peers.values():
            try:
                data = json.loads((directory / f"{host}.json").read_text())
                if valid_record(data):
                    self.reports[host] = data
            except (OSError, ValueError, RecursionError):
                continue
        path.unlink(missing_ok=True)
        super().__init__(str(path), Reports)
        path.chmod(0o660)

    def get_request(self):
        connection, address = super().get_request()
        connection.settimeout(4)
        return connection, address


if __name__ == "__main__":
    with Collector(Path("/run/forge-reports/api.sock"), Path("/var/lib/forge-reports"),
                   json.loads(os.environ["FORGE_PEERS"]), os.environ["FORGE_READER"]) as server:
        server.serve_forever()
