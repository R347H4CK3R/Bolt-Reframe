"""Synthetic parser-only tests; no simulator or actual signing required."""
import tempfile
import unittest
from pathlib import Path
import plistlib

from validate import APP, GROUP, CASE, METHOD, products, results


class ValidatorChecks(unittest.TestCase):
    def setUp(self):
        self.summary = dict(passedTests=1, failedTests=0, skippedTests=0, expectedFailures=0)
        self.case = {"nodeType": "Test Case", "nodeIdentifier": CASE + "/" + METHOD + "()",
                     "result": "Passed"}
        self.tree = {"testNodes": [{"nodeType": "Test Suite", "children": [self.case]}]}

    def test_accepts_exact_case(self):
        results(self.summary, self.tree)

    def test_rejects_skip_or_synthetic_count(self):
        for changed in [dict(skippedTests=1), dict(passedTests=True), dict(expectedFailures=1)]:
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                results({**self.summary, **changed}, self.tree)

    def test_rejects_extra_case_or_wrong_identity(self):
        for changed in [[self.case, self.case], [{**self.case, "nodeIdentifier": "Wrong"}],
                        [{**self.case, "result": "Skipped"}], []]:
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                results(self.summary, {"testNodes": changed})

    def test_entitlements_and_platform_fail_closed(self):
        with tempfile.TemporaryDirectory() as temp:
            p = Path(temp)
            trusted = {"application-identifier": GROUP, "keychain-access-groups": [GROUP]}
            for label, bundle in (("host", APP), ("tests", APP + ".Tests")):
                (p / (label + ".info.plist")).write_bytes(plistlib.dumps({
                    "CFBundleIdentifier": bundle, "CFBundleSupportedPlatforms": ["iPhoneSimulator"]}))
                (p / (label + ".signature.txt")).write_text("Signature=adhoc\nTeamIdentifier=not set\n")
                (p / (label + ".build.txt")).write_text("platform IOSSIMULATOR\n")
                (p / (label + ".entitlements.plist")).write_bytes(plistlib.dumps(
                    trusted if label == "host" else {}))
            products(p)
            for changed in [{}, {**trusted, "keychain-access-groups": [GROUP, "TEAM123456.com.nickel.boltreframe"]},
                            {**trusted, "com.apple.security.application-groups": ["group.private"]}]:
                with self.subTest(changed=changed), self.assertRaises(ValueError):
                    (p / "host.entitlements.plist").write_bytes(plistlib.dumps(changed))
                    products(p)
            (p / "host.entitlements.plist").write_bytes(plistlib.dumps(trusted))
            (p / "tests.build.txt").write_text("platform IOS\n")
            with self.assertRaises(ValueError):
                products(p)


if __name__ == "__main__":
    unittest.main()
