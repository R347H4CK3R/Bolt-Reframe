import tempfile
import unittest
from pathlib import Path

from bolt_device_store import DeviceStore
from bolt_enrollment import Enrollment, EnrollmentError


class DeviceStoreTests(unittest.TestCase):
    def test_credential_survives_restart_and_revocation_is_durable(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "devices.json"
            peer = Enrollment(store=DeviceStore(path))
            peer.open_locally()
            proof = "a1" * 32
            ticket = peer.request(proof)
            self.assertTrue(peer.approve_locally(ticket.id, ticket.number))
            grant = peer.claim(ticket.id, proof)
            self.assertNotIn(grant.secret, path.read_text(encoding="ascii"))
            fresh = Enrollment(store=DeviceStore(path))
            self.assertTrue(fresh.accepts(grant.secret))
            self.assertTrue(fresh.revoke_locally(grant.device_id))
            self.assertFalse(Enrollment(store=DeviceStore(path)).accepts(grant.secret))

    def test_corrupt_file_fails_closed(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "devices.json"
            path.write_text('{"schema":1,"devices":{"bad":"bad"}}', encoding="ascii")
            with self.assertRaises(ValueError):
                Enrollment(store=DeviceStore(path))
            self.assertIn('"bad"', path.read_text(encoding="ascii"))

    def test_failed_save_cannot_consume_or_grant_a_credential(self):
        class FailOnce:
            failed = False
            def load(self):
                return {}
            def save(self, records):
                if not self.failed:
                    self.failed = True
                    raise OSError("disk full")

        peer = Enrollment(store=FailOnce())
        peer.open_locally()
        proof = "b2" * 32
        ticket = peer.request(proof)
        self.assertTrue(peer.approve_locally(ticket.id, ticket.number))
        with self.assertRaises(EnrollmentError):
            peer.claim(ticket.id, proof)
        grant = peer.claim(ticket.id, proof)
        self.assertTrue(peer.accepts(grant.secret))
