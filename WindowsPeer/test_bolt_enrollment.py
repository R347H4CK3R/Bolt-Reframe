"""Offline tests of the pairing state machine, with no listener or live key."""
import unittest

from bolt_enrollment import Enrollment, EnrollmentError


class EnrollmentTests(unittest.TestCase):
    def setUp(self):
        self.now = 100.0
        self.gate = Enrollment(clock=lambda: self.now)
        self.phone_proof = "a1" * 32

    def test_closed_then_local_approval_then_one_claim(self):
        with self.assertRaises(EnrollmentError):
            self.gate.request(self.phone_proof)
        self.gate.open_locally()
        ticket = self.gate.request(self.phone_proof)
        self.assertRegex(ticket.number, r"^[0-9]{6}$")
        self.assertIsNone(self.gate.claim(ticket.id, self.phone_proof))
        with self.assertRaises(EnrollmentError):
            self.gate.claim(ticket.id, "a2" * 32)
        self.assertFalse(self.gate.approve_locally(ticket.id, "wrong"))
        self.assertTrue(self.gate.approve_locally(ticket.id, ticket.number))
        grant = self.gate.claim(ticket.id, self.phone_proof)
        self.assertRegex(grant.secret, r"^[a-f0-9]{64}$")
        self.assertTrue(self.gate.accepts(grant.secret))
        self.assertFalse(self.gate.accepts(ticket.number))
        with self.assertRaises(EnrollmentError):
            self.gate.claim(ticket.id, self.phone_proof)
        self.assertTrue(self.gate.revoke_locally(grant.device_id))
        self.assertFalse(self.gate.accepts(grant.secret))

    def test_expiry_and_pending_bound(self):
        self.gate.open_locally()
        with self.assertRaises(EnrollmentError):
            self.gate.request("12345678")
        tickets = [self.gate.request(self.phone_proof) for _ in range(4)]
        with self.assertRaises(EnrollmentError):
            self.gate.request(self.phone_proof)
        self.assertEqual(len({t.number for t in tickets}), 4)
        self.assertTrue(self.gate.approve_locally(tickets[0].id, tickets[0].number))
        self.now += 121
        with self.assertRaises(EnrollmentError):
            self.gate.claim(tickets[0].id, self.phone_proof)
        self.assertFalse(self.gate.approve_locally(tickets[1].id, tickets[1].number))

    def test_cancel_removes_requests(self):
        self.gate.open_locally()
        ticket = self.gate.request(self.phone_proof)
        self.gate.close_locally()
        self.assertFalse(self.gate.approve_locally(ticket.id, ticket.number))
        with self.assertRaises(EnrollmentError):
            self.gate.claim(ticket.id, self.phone_proof)
