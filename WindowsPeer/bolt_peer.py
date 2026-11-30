"""Bolt's local, paired Windows companion; not an internet listener."""
from __future__ import annotations

import argparse
import csv
import ctypes
import hmac
import json
import os
import re
import secrets
import subprocess
import sys
import time
from collections import deque
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

ACTIONS = {"open_calculator": "calc.exe", "open_notepad": "notepad.exe"}
GAME_OR_CLIENT = {
    "cod.exe", "codhq.exe", "steam.exe", "epicgameslauncher.exe",
    "fortniteclient-win64-shipping.exe", "valorant-win64-shipping.exe",
    "r5apex.exe", "cs2.exe", "overwatch.exe", "battle.net.exe",
}
PAIR_KEY = re.compile(r"[a-f0-9]{64}\Z")
REQUEST_ID = re.compile(r"[a-f0-9]{32}\Z")

class WindowsDesktop:
    @staticmethod
    def _system_exe(name: str) -> Path:
        return Path(os.environ["SystemRoot"]) / "System32" / name

    def busy(self) -> bool | None:
        try:
            response = subprocess.run(
                [str(self._system_exe("tasklist.exe")), "/FO", "CSV", "/NH"],
                check=True, capture_output=True, timeout=5, text=True,
                errors="replace", creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            names = {line[0].strip().lower() for line in csv.reader(response.stdout.splitlines())
                     if len(line) >= 2 and line[0].lower().endswith(".exe")}
            return bool(names & GAME_OR_CLIENT) if names else None
        except (KeyError, OSError, subprocess.SubprocessError):
            return None

    def launch(self, action: str) -> None:
        exe = self._system_exe(ACTIONS[action])
        if not exe.is_file():
            raise OSError("App is unavailable")
        subprocess.Popen([str(exe)], cwd=str(exe.parent), close_fds=True, shell=False)

class _PeerServer(HTTPServer):
    allow_reuse_address = False

class _PeerRequest(BaseHTTPRequestHandler):
    server_version = "BoltPeer/1"
    sys_version = ""

    def setup(self):
        self.request.settimeout(4)
        super().setup()

    def log_message(self, _format, *_args):
        return

    def send_json(self, code: int, data: dict):
        body = json.dumps(data, separators=(",", ":")).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def verify(self) -> bool:
        supplied = self.headers.get_all("Authorization") or []
        if len(supplied) == 1 and hmac.compare_digest(supplied[0].encode("latin-1"), self.server.auth):
            return True
        self.send_json(401, {"error": "pairing_required"})
        return False

    def do_GET(self):
        if not self.verify():
            return
        if self.path != "/v1/status":
            self.send_json(404, {"error": "not_found"})
            return
        busy = self.server.desktop.busy()
        activity = "ready" if busy is False else "game_active" if busy is True else "activity_unavailable"
        self.send_json(200, {"protocol": 1, "actions": sorted(ACTIONS), "launch_ready": busy is False,
                             "activity": activity})

    def do_POST(self):
        if not self.verify():
            return
        if self.path != "/v1/actions":
            self.send_json(404, {"error": "not_found"})
            return
        lengths = self.headers.get_all("Content-Length") or []
        if self.headers.get("Transfer-Encoding") or len(lengths) != 1 or not lengths[0].isdigit():
            self.send_json(400, {"error": "invalid_size"})
            return
        if len(lengths[0]) > 3 or not 0 < int(lengths[0]) <= 512:
            self.send_json(413, {"error": "invalid_size"})
            return
        if self.headers.get_content_type() != "application/json":
            self.send_json(415, {"error": "requires_json"})
            return
        try:
            payload = json.loads(self.rfile.read(int(lengths[0])))
            action = payload.get("action") if isinstance(payload, dict) and set(payload) == {"action","request_id"} else None
            request_id = payload.get("request_id") if isinstance(payload,dict) else None
        except (ValueError, UnicodeError, TimeoutError):
            action = None
            request_id = None
        if not isinstance(action, str) or action not in ACTIONS or not isinstance(request_id,str) or not REQUEST_ID.fullmatch(request_id):
            self.send_json(400, {"error": "unsupported_action"})
            return
        now = time.monotonic()
        issued = self.server.issued
        for stale in [key for key,seen in issued.items() if seen <= now-600]:
            del issued[stale]
        if request_id in issued:
            self.send_json(409, {"error":"already_attempted"})
            return
        history = self.server.launches
        while history and history[0] <= now - 60:
            history.popleft()
        if len(history) >= 6:
            self.send_json(429, {"error": "slow_down"})
            return
        if self.server.desktop.busy() is not False:
            self.send_json(409, {"error": "windows_busy_or_unavailable"})
            return
        issued[request_id] = now
        history.append(now)
        try:
            self.server.desktop.launch(action)
        except OSError:
            self.send_json(503, {"error": "app_unavailable"})
            return
        print("Bolt Peer: supported desktop action launched:", action, flush=True)
        self.send_json(200, {"executed": action})

def create_server(port: int, token: str, desktop) -> _PeerServer:
    if not PAIR_KEY.fullmatch(token):
        raise ValueError("Expected a generated 64-character pairing key.")
    srv = _PeerServer(("127.0.0.1", port), _PeerRequest)
    srv.auth = ("Bearer " + token).encode("ascii")
    srv.desktop = desktop
    srv.launches = deque()
    srv.issued = {}
    return srv

def elevated_process() -> bool | None:
    try:
        check = ctypes.windll.shell32.IsUserAnAdmin
        check.argtypes = []
        check.restype = ctypes.c_int
        return bool(check())
    except (AttributeError, OSError):
        return None

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--key-file", type=Path, required=True)
    p.add_argument("--init-key", action="store_true")
    p.add_argument("--port", type=int, default=48771)
    args = p.parse_args()
    if sys.platform != "win32":
        p.error("The real peer runs only on Windows. Use unit tests for other hosts.")
    if args.init_key:
        fd = os.open(args.key_file, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w", encoding="ascii") as stream:
            stream.write(secrets.token_hex(32) + "\n")
        print("Pairing key saved. Keep the file private; do not post it or place it in a Git checkout.")
        return
    if elevated_process() is not False:
        p.error("Start Bolt Peer in a standard Windows session, not as Administrator.")
    with args.key_file.open(encoding="ascii") as file:
        key = file.read(67).strip()
    with create_server(args.port, key, WindowsDesktop()) as server:
        print(f"Bolt Peer listening only on 127.0.0.1:{server.server_port}. Ctrl+C stops it.", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass

if __name__ == "__main__":
    main()
