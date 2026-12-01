import os
import tempfile
from pathlib import Path
from unittest.mock import patch

from bolt_local_apps import LocalApps
from bolt_peer import WindowsDesktop
from test_bolt_peer import BridgeHTTPTests


class BridgeExtensionTests(BridgeHTTPTests):
    def test_extension_discovery_and_launch(self):
        self.server.extensions = {"paint": "Paint", "local_example": "Example App"}
        code, status = self.req("GET", "/v1/status")
        self.assertEqual(code, 200)
        self.assertEqual(status["extra_actions"], [
            {"id": "paint", "title": "Paint"},
            {"id": "local_example", "title": "Example App"},
        ])
        self.assertEqual(self.req("POST", "/v1/actions", payload={"action": "local_example", "args": ["a"]})[0], 400)
        self.assertEqual(self.req("POST", "/v1/actions", token=None, payload={"action": "local_example"})[0], 401)
        self.assertEqual(self.req("POST", "/v1/actions", payload={"action": "local_unknown"})[0], 400)
        self.host.gaming = True
        self.assertEqual(self.req("POST", "/v1/actions", payload={"action": "local_example"})[0], 409)
        self.host.gaming = False
        self.assertEqual(self.req("POST", "/v1/actions", payload={"action": "local_example"})[0], 200)
        self.assertEqual(self.host.started, ["local_example"])

    def test_stale_phone_action_is_rejected_after_registry_removal(self):
        self.server.extensions = {"local_example": "Example App"}
        code, status = self.req("GET", "/v1/status")
        self.assertEqual(code, 200)
        self.assertEqual(status["extra_actions"][0]["id"], "local_example")
        # This is the refreshed allowlist the peer loads at restart.
        self.server.extensions = {}
        code, current = self.req("GET", "/v1/status")
        self.assertEqual(code, 200)
        self.assertNotIn("extra_actions", current)
        code, error = self.req("POST", "/v1/actions", payload={"action": "local_example"})
        self.assertEqual(code, 400)
        self.assertEqual(error["error"], "unsupported_action")
        self.assertEqual(self.host.started, [])

    def test_registered_launch_resolves_only_approved_app(self):
        with tempfile.TemporaryDirectory() as temp, patch.dict(os.environ, {"ProgramFiles": temp}):
            import hashlib
            import json

            exe = Path(temp, "Example.exe")
            exe.write_bytes(b"approved")
            entry = {"id": "example", "title": "Example App", "path": str(exe),
                     "sha256": hashlib.sha256(b"approved").hexdigest()}
            desktop = WindowsDesktop(LocalApps.load(json.dumps([entry])))
            with patch("bolt_peer.subprocess.Popen") as launch:
                desktop.launch("local_example")
                launch.assert_called_once_with([str(exe.resolve())], cwd=str(exe.resolve().parent),
                                               close_fds=True, shell=False)
                exe.write_bytes(b"modified")
                with self.assertRaises(ValueError):
                    desktop.launch("local_example")
                self.assertEqual(launch.call_count, 1)
