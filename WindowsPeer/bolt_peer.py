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
from bolt_device_store import DeviceStore
from bolt_enrollment import Enrollment, EnrollmentError
from bolt_local_apps import LocalApps
from threading import Thread

ACTIONS = {"open_calculator": "calc.exe", "open_notepad": "notepad.exe"}
BUILTIN_EXTRAS = {"paint": ("mspaint.exe", "Paint"), "character_map": ("charmap.exe", "Character Map")}
GAME_OR_CLIENT = {
    "cod.exe", "codhq.exe", "steam.exe", "epicgameslauncher.exe",
    "fortniteclient-win64-shipping.exe", "valorant-win64-shipping.exe",
    "r5apex.exe", "cs2.exe", "overwatch.exe", "battle.net.exe",
}
PAIR_KEY = re.compile(r"[a-f0-9]{64}\Z")
REQUEST_ID = re.compile(r"[a-f0-9]{32}\Z")

class WindowsDesktop:
    def __init__(self, apps: LocalApps | None = None):
        self.apps = LocalApps({}) if apps is None else apps

    def extra_actions(self) -> dict[str, str]:
        result = {ident: title for ident, (name, title) in BUILTIN_EXTRAS.items()
                  if self._system_exe(name).is_file()}
        result.update(self.apps.titles())
        return result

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
        if action.startswith("local_"):
            exe = self.apps.get_path(action[6:])
            roots = [Path(value).resolve() for name in ("ProgramFiles", "ProgramFiles(x86)")
                     if (value := os.environ.get(name))]
            if not any(exe.is_relative_to(root) for root in roots):
                raise ValueError("The application must be installed in Program Files.")
        else:
            exe = self._system_exe(ACTIONS[action] if action in ACTIONS else BUILTIN_EXTRAS[action][0])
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
        if len(supplied) == 1:
            candidate = supplied[0]
            if hmac.compare_digest(candidate.encode("latin-1"), self.server.auth):
                return True
            gate = self.server.enrollment
            if gate is not None and candidate.startswith("Bearer ") and gate.accepts(candidate[7:]):
                return True
        # Windows can reset the connection before sending 401 if bytes are
        # left unread. Drain only a small, fixed-length POST; never parse it.
        lengths = self.headers.get_all("Content-Length") or []
        if self.command == "POST" and not self.headers.get("Transfer-Encoding") and len(lengths) == 1:
            raw_length = lengths[0]
            if re.fullmatch(r"[0-9]{1,3}", raw_length) and 0 < int(raw_length) <= 512:
                try:
                    self.rfile.read(int(raw_length))
                except OSError:
                    return False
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
        body = {"protocol": 1, "actions": sorted(ACTIONS), "launch_ready": busy is False, "activity": activity}
        if self.server.extensions:
            body["extra_actions"] = [{"id": ident, "title": title} for ident, title in self.server.extensions.items()]
        self.send_json(200, body)

    def pair_post(self) -> None:
        lengths = self.headers.get_all("Content-Length") or []
        if (self.headers.get("Transfer-Encoding") or len(lengths) != 1 or
                not re.fullmatch(r"[0-9]{1,3}", lengths[0]) or
                not 0 < int(lengths[0]) <= 512):
            self.send_json(400, {"error": "invalid_size"})
            return
        try:
            raw = self.rfile.read(int(lengths[0]))
            data = json.loads(raw)
        except (ValueError, OSError):
            self.send_json(400, {"error": "invalid_pairing_request"})
            return
        form = {"proof", "request_id"}
        is_request = self.path == "/v1/pair/request"
        if not is_request:
            form.add("ticket_id")
        if (self.headers.get_content_type() != "application/json" or
                self.headers.get_all("Authorization") or not isinstance(data, dict) or
                set(data) != form or not all(isinstance(x, str) for x in data.values()) or
                not REQUEST_ID.fullmatch(data["request_id"]) or
                (not is_request and not REQUEST_ID.fullmatch(data["ticket_id"]))):
            self.send_json(400, {"error": "invalid_pairing_request"})
            return
        gate = self.server.enrollment
        if gate is None:
            self.send_json(404, {"error": "pairing_not_configured"})
            return
        try:
            if is_request:
                ticket = gate.request(data["proof"])
                self.send_json(201, {"id": ticket.id, "number": ticket.number})
                return
            grant = gate.claim(data["ticket_id"], data["proof"])
            if grant is None:
                self.send_json(202, {"status": "waiting_for_pc_approval"})
                return
            self.send_json(200, {"key": grant.secret, "device_id": grant.device_id})
        except EnrollmentError:
            self.send_json(403, {"error": "pairing_denied_or_expired"})

    def do_POST(self):
        if self.path in ("/v1/pair/request", "/v1/pair/claim"):
            self.pair_post()
            return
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
        if not isinstance(action, str) or (action not in ACTIONS and action not in self.server.extensions) or not isinstance(request_id,str) or not REQUEST_ID.fullmatch(request_id):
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
        except (KeyError, OSError, ValueError):
            self.send_json(503, {"error": "app_unavailable"})
            return
        print("Bolt Peer: supported desktop action launched:", action, flush=True)
        self.send_json(200, {"executed": action})

def create_server(port: int, token: str, desktop, enrollment=None) -> _PeerServer:
    if not PAIR_KEY.fullmatch(token):
        raise ValueError("Expected a generated 64-character pairing key.")
    srv = _PeerServer(("127.0.0.1", port), _PeerRequest)
    srv.enrollment = enrollment
    srv.auth = ("Bearer " + token).encode("ascii")
    srv.desktop = desktop
    srv.extensions = desktop.extra_actions() if isinstance(desktop, WindowsDesktop) else {}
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

def local_pairing_console(gate: Enrollment) -> None:
    print("Local pairing: type begin, approve NUMBER, cancel, devices, or revoke ID.", flush=True)
    try:
        for line in sys.stdin:
            fields = line.strip().split()
            if fields == ["begin"]:
                gate.open_locally()
                print("Pairing open for two minutes. Start pairing on your iPhone.", flush=True)
            elif len(fields) == 2 and fields[0] == "approve":
                print("Approved." if gate.approve_number_locally(fields[1]) else "No matching request.",
                      flush=True)
            elif fields == ["cancel"]:
                gate.close_locally()
                print("Pairing closed.", flush=True)
            elif fields == ["devices"]:
                print("Paired device IDs: " + (", ".join(gate.list_devices_locally()) or "none"),
                      flush=True)
            elif len(fields) == 2 and fields[0] == "revoke":
                try:
                    print("Removed." if gate.revoke_locally(fields[1]) else "No matching device.",
                          flush=True)
                except EnrollmentError:
                    print("Could not update the local pairing list.", flush=True)
    finally:
        gate.close_locally()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--key-file", type=Path, required=True)
    p.add_argument("--init-key", action="store_true")
    p.add_argument("--port", type=int, default=48771)
    p.add_argument("--apps-file", type=Path, help="PC-owned local application list")
    p.add_argument("--pairing-console", action="store_true", help="Allow enrollment from this local terminal")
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
    apps = None
    if args.apps_file is not None:
        with args.apps_file.open(encoding="utf-8-sig") as source:
            apps = LocalApps.load(source.read(64_001))
    if args.pairing_console and not sys.stdin.isatty():
        p.error("Use an interactive Windows terminal for local pairing approval.")
    devices = args.key_file.with_name("devices.json")
    enroll = Enrollment(store=DeviceStore(devices)) if args.pairing_console or devices.exists() else None
    with create_server(args.port, key, WindowsDesktop(apps), enroll) as server:
        if args.pairing_console:
            Thread(target=local_pairing_console, args=(enroll,), daemon=True).start()
        print(f"Bolt Peer listening only on 127.0.0.1:{server.server_port}. Ctrl+C stops it.", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass

if __name__ == "__main__":
    main()
