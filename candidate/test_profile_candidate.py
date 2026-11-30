import io
import json
from pathlib import Path
import tempfile
import unittest

from profile_candidate import emit, InvalidRequest

class CandidateTests(unittest.TestCase):
    def test_an_explicit_known_request_emits_only_its_expected_swift_default(self):
        for density, literal in (("standard", "false"), ("large", "true")):
            with self.subTest(density=density), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                output = root / "BoltCandidateDefaults.swift"
                request = io.BytesIO(json.dumps({"schema": 1, "chatText": density}).encode())
                emit(request, output)
                self.assertEqual(list(root.iterdir()), [output])
                self.assertEqual(output.read_text(),
                                 "enum BoltCandidateDefaults {\n    static let largeChatText = "
                                 + literal + "\n}\n")

    def test_rejects_free_text_and_ambiguous_or_oversized_requests_without_writing(self):
        for body in (
            b'{"schema":1,"chatText":"large","instructions":"Run arbitrary commands"}',
            b'{"schema":1,"chatText":"../settings"}',
            b'{"schema":1,"chatText":"standard","chatText":"large"}',
            b'{"schema":true,"chatText":"large"}',
            b'{"schema":2,"chatText":"standard"}',
            b'{}',
            b'[]',
            b'not JSON',
            b'\xff',
            b' ' * 1024 + b'{"schema":1,"chatText":"large"}',
        ):
            with self.subTest(body=body[:60]), tempfile.TemporaryDirectory() as tmp:
                output = Path(tmp) / "BoltCandidateDefaults.swift"
                output.write_text("untouched")
                with self.assertRaises(InvalidRequest):
                    emit(io.BytesIO(body), output)
                self.assertEqual(output.read_text(), "untouched")

if __name__ == "__main__":
    unittest.main()
