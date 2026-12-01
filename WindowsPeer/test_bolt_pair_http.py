import unittest
import test_bolt_peer
from bolt_enrollment import Enrollment


class PairHTTPTests(test_bolt_peer.BridgeHTTPTests):
    def test_network_cannot_approve_and_flow_is_backward_compatible(self):
        self.server.enrollment = gate = Enrollment()
        proof = "ce" * 32
        form = {"proof": proof, "request_id": "1" * 32}
        self.assertEqual(self.req("POST", "/v1/pair/request", token=None, payload=form)[0], 403)
        gate.open_locally()
        status, ticket = self.req("POST", "/v1/pair/request", token=None, payload=form)
        self.assertEqual(status, 201)
        self.assertRegex(ticket["number"], r"^[0-9]{6}$")
        payload = {**form, "ticket_id": ticket["id"]}
        self.assertEqual(self.req("POST", "/v1/pair/claim", token=None, payload=payload)[0], 202)
        self.assertEqual(self.req("POST", "/v1/pair/approve", token=None, payload=payload)[0], 401)
        self.assertEqual(self.req("POST", "/v1/pair/approve", payload=payload)[0], 404)
        self.assertTrue(gate.approve_locally(ticket["id"], ticket["number"]))
        code, result = self.req("POST", "/v1/pair/claim", token=None, payload=payload)
        self.assertEqual(code, 200)
        self.assertEqual(self.req("GET", "/v1/status", token=result["key"])[0], 200)
        self.assertEqual(self.req("POST", "/v1/pair/claim", token=None, payload=payload)[0], 403)
        self.assertTrue(gate.revoke_locally(result["device_id"]))
        self.assertEqual(self.req("GET", "/v1/status", token=result["key"])[0], 401)
        self.assertEqual(self.req("GET", "/v1/status")[0], 200)
        self.assertEqual(self.host.started, [])


if __name__ == "__main__":
    unittest.main()
