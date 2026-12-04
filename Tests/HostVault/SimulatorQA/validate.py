"""Fail-closed validation of captured Simulator codesign and XCTest output."""
import json
import plistlib
import re
import sys
from pathlib import Path
from sim_ent import UniqueDict, inspect

APP = "com.nickel.boltreframe.VaultFoundationQA"
GROUP = "BOLTVAULTQ." + APP
TARGET = "VaultFoundationQATests"
CASE = "BoltEncryptedStorageFoundationTests"
METHOD = "testNativeKeychainAndProtectedAtomicRoundTrip"

def require(condition, reason):
    if not condition:
        raise ValueError(reason)

def entitlement_plist(raw):
    return plistlib.loads(raw, dict_type=UniqueDict) if raw.strip() else {}

def signature(details, label):
    lines = details.splitlines()
    require("Signature=adhoc" in lines, label + ": not verified ad-hoc signature")
    require(not any(line.startswith("Authority=") for line in lines), label + ": credentialed identity")
    require("TeamIdentifier=not set" in lines, label + ": unexpected signing team")

def products(folder, host, tests):
    for label, bundle in (("host", APP), ("tests", APP + ".Tests")):
        product = plistlib.loads((folder / (label + ".info.plist")).read_bytes())
        require(product.get("CFBundleIdentifier") == bundle, label + ": wrong bundle")
        require(product.get("CFBundleSupportedPlatforms") == ["iPhoneSimulator"], label + ": wrong platform")
        details = (folder / (label + ".signature.txt")).read_text()
        signature(details, label)
        platforms = re.findall(r"^\s*platform\s+(\S+)\s*$",
                               (folder / (label + ".build.txt")).read_text(), re.M)
        require(platforms and set(platforms) == {"IOSSIMULATOR"}, label + ": wrong Mach-O platform")
        ent = entitlement_plist((folder / (label + ".entitlements.plist")).read_bytes())
        require(isinstance(ent, dict), label + ": invalid entitlement dictionary")
        tls = ent.pop("get-task-allow", None)
        require(tls is None or type(tls) is bool, label + ": malformed debug entitlement")
        require(ent == {}, label + ": unexpected signed entitlements")
        binary = host if label == "host" else tests
        require(0 < binary.stat().st_size <= 16 * 1024 * 1024, label + ": unexpected binary size")
        inspect(binary.read_bytes(), hosted_test=(label == "tests"))

def results(summary, tree):
    for key, value in (("passedTests", 1), ("failedTests", 0), ("skippedTests", 0),
                       ("expectedFailures", 0)):
        require(type(summary.get(key)) is int and summary[key] == value,
                "native test count or status not exactly expected: " + key)
    def cases(nodes):
        for node in nodes:
            require(type(node) is dict, "unexpected xcresult tree shape")
            if node.get("nodeType") == "Test Case":
                yield node
            yield from cases(node.get("children", []))
    found = list(cases(tree.get("testNodes", [])))
    require(len(found) == 1, "native fixture must be the only test case")
    node = found[0]
    ids = {CASE + "/" + METHOD, TARGET + "/" + CASE + "/" + METHOD}
    ids |= {value + "()" for value in ids.copy()}
    require(node.get("nodeIdentifier") in ids, "wrong native test identity")
    require(node.get("result") == "Passed", "not a positive native result")

def main():
    mode, location, *binaries = sys.argv[1:]
    folder = Path(location)
    if mode == "products":
        require(len(binaries) == 2, "exact host and test executables required")
        products(folder, *map(Path, binaries))
        print("PASS: simulator host and hosted test signing boundaries")
    elif mode == "result":
        results(json.loads((folder / "summary.json").read_text()),
                json.loads((folder / "tests.json").read_text()))
        print("PASS: one actual native Simulator vault fixture, not skipped; no hardware lock claim")
    else:
        raise ValueError("unknown validation mode")

if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, plistlib.InvalidFileException) as error:
        raise SystemExit("QA VALIDATOR BLOCKED: " + str(error))
