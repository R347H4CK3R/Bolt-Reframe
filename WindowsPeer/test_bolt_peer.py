import http.client
import json
import threading
import unittest
import uuid

from bolt_peer import create_server

TOKEN = "a" * 64

class FakeWindows:
    def __init__(self):
        self.started = []
        self.gaming = False

    def busy(self):
        return self.gaming

    def launch(self, action):
        self.started.append(action)

class BridgeHTTPTests(unittest.TestCase):
    def setUp(self):
        self.host = FakeWindows()
        self.server = create_server(0, TOKEN, self.host)
        self.worker = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.worker.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.worker.join()

    def req(self, method, path, token=TOKEN, payload=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=3)
        headers = {}
        if token is not None:
            headers["Authorization"] = "Bearer " + token
        data = None
        if payload is not None:
            if isinstance(payload,dict) and "request_id" not in payload:
                payload = {**payload,"request_id":uuid.uuid4().hex}
            data = json.dumps(payload)
            headers["Content-Type"] = "application/json"
        try:
            conn.request(method, path, data, headers)
            response = conn.getresponse()
            return response.status, json.loads(response.read())
        finally:
            conn.close()

    def test_phone_cannot_request_elevation(self):
        for payload in ({"action":"open_calculator","elevated":True}, {"action":"elevate"}, {"action":"runas"}):
            self.assertEqual(self.req("POST", "/v1/actions", payload=payload)[0], 400)
        self.assertEqual(self.host.started, [])

    def test_no_access_without_pairing(self):
        self.assertEqual(self.req("GET", "/v1/status", token=None)[0], 401)
        self.assertEqual(self.req("POST", "/v1/actions", token="b"*64, payload={"action":"open_calculator"})[0], 401)
        self.assertEqual(self.host.started, [])

    def test_read_status_and_supported_action(self):
        status, payload = self.req("GET", "/v1/status")
        self.assertEqual(status, 200)
        self.assertIn("open_calculator", payload["actions"])
        self.assertEqual(self.req("POST", "/v1/actions", payload={"action":"open_calculator"})[0], 200)
        self.assertEqual(self.host.started, ["open_calculator"])

    def test_gaming_or_unknown_state_blocks_launch(self):
        for state in (True, None):
            self.host.gaming = state
            self.assertEqual(self.req("POST", "/v1/actions", payload={"action":"open_notepad"})[0], 409)
        self.assertEqual(self.host.started, [])

    def test_reports_coarse_activity_status_without_exposing_process_data(self):
        for detecting, expected in ((False, "ready"), (True, "game_active"), (None, "activity_unavailable")):
            with self.subTest(expected=expected):
                self.host.gaming = detecting
                status, body = self.req("GET", "/v1/status")
                self.assertEqual(status, 200)
                self.assertEqual(body.get("activity"), expected)
                self.assertEqual(body["launch_ready"], detecting is False)
                self.assertEqual(set(body), {"protocol", "actions", "launch_ready", "activity"})
        self.assertEqual(self.host.started, [])

    def test_cannot_run_command_or_alter_parameters(self):
        for payload in ({"action":"open_powershell"},
                        {"action":"open_notepad","args":["a.txt"]},
                        {"action":17},
                        ["open_notepad"]):
            self.assertEqual(self.req("POST", "/v1/actions", payload=payload)[0], 400)
        self.assertEqual(self.req("POST", "/v1/raw-shell", payload={"action":"open_calculator"})[0], 404)
        self.assertEqual(self.host.started, [])

    def test_duplicate_request_never_replays_action(self):
        request = {"action":"open_calculator","request_id":"1"*32}
        self.assertEqual(self.req("POST","/v1/actions",payload=request)[0],200)
        self.assertEqual(self.req("POST","/v1/actions",payload=request)[0],409)
        self.assertEqual(self.host.started,["open_calculator"])

    def test_only_listens_on_loopback(self):
        self.assertEqual(self.server.server_address[0], "127.0.0.1")

if __name__ == "__main__":
    unittest.main()
