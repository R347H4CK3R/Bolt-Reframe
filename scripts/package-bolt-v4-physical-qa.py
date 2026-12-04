#!/usr/bin/env python3
"""Local unsigned physical QA only. Requires independent trusted native build receipt."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import struct
import tempfile
import zipfile

BASE = "8a58879ca8ad2200bb41f13abccb172c902642b7"
OVERLAY = "8c7b269b33f385064f8680929230e6dd215aab22cd6f1dbad3c2b8e1ac9749cf"
NAME = "Bolt-v4-Physical-QA.ipa"
ZIP_ROOT = "Payload/Bolt.app/"
ARCHIVE_LIMIT = 50_000_000
INPUT_LIMIT = 150_000_000
APPLE_MAGIC = {
    b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa\xce",
    b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca", b"\xca\xfe\xba\xbf", b"\xbf\xba\xfe\xca",
}
REQUIRED = {"Bolt", "Info.plist", "Frameworks/llama.framework/llama", "onekit-tools.json",
            "packing-plan.json", "Qwen-APACHE-2.0.txt", "model-tool-fixtures.json"}
FORBIDDEN_KEYS = {
    "CFBundleURLTypes", "UIBackgroundModes", "BGTaskSchedulerPermittedIdentifiers", "NSExtension",
    "keychain-access-groups", "com.apple.security.application-groups", "com.apple.developer.associated-domains",
    "aps-environment",
}


def need(flag, reason):
    if not flag:
        raise ValueError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def verify_macho(data, executable):
    # The chosen build is a thin little-endian ARM64 image. PLATFORM_IOS is 2;
    # PLATFORM_IOSSIMULATOR (7) is rejected even on an ARM64 Mac.
    need(len(data) >= 32, "Truncated Mach-O header")
    magic, cpu, subtype, kind, count, size, _, _ = struct.unpack_from("<8I", data)
    need((magic, cpu, subtype & 0xffffff, kind) ==
         (0xfeedfacf, 0x0100000c, 0, 2 if executable else 6), "Expected thin arm64 Mach-O of the required type")
    end = 32 + size
    need(0 < count <= 1024 and end <= len(data), "Invalid Mach-O load commands")
    pos, platforms = 32, []
    for _ in range(count):
        need(pos + 8 <= end, "Truncated Mach-O command")
        cmd, length = struct.unpack_from("<2I", data, pos)
        need(length >= 8 and length % 8 == 0 and pos + length <= end, "Invalid Mach-O command")
        need(cmd != 0x1d, "Signed Mach-O is outside the unsigned QA profile")
        if cmd == 0x32:
            need(length >= 24, "Missing LC_BUILD_VERSION fields")
            platform, min_os, _, tools = struct.unpack_from("<4I", data, pos + 8)
            need(length == 24 + tools * 8, "Invalid LC_BUILD_VERSION tool table")
            platforms.append((platform, min_os))
        pos += length
    need(pos == end and len(platforms) == 1 and platforms[0][0] == 2, "Expected one iPhoneOS device platform marker")
    if executable:
        need(platforms[0][1] == 26 << 16, "Expected executable minimum iOS 26.0")


def inspect(relative, data):
    if relative == "Info.plist":
        info = plistlib.loads(data)
        expected = dict(CFBundleIdentifier="com.nickel.bolt-v4-physical-qa", CFBundleDisplayName="Bolt v4 QA",
                        CFBundleExecutable="Bolt", CFBundlePackageType="APPL", CFBundleVersion="20",
                        CFBundleShortVersionString="4.0.0", MinimumOSVersion="26.0",
                        CFBundleSupportedPlatforms=["iPhoneOS"], DTPlatformName="iphoneos")
        need(all(info.get(k) == v for k, v in expected.items()), "Wrong native QA application identity")
        need(not FORBIDDEN_KEYS.intersection(info), "QA plist declares routing, background or shared capabilities")
    if relative == "Bolt" or relative == "Frameworks/llama.framework/llama" or data[:4] in APPLE_MAGIC:
        verify_macho(data, executable=relative == "Bolt")


def package(app, receipt, output):
    need(app.is_dir() and not app.is_symlink() and app.name == "Bolt.app", "Expected separate prebuilt Bolt.app")
    need(receipt.is_file() and not receipt.is_symlink() and receipt.stat().st_size <= 4096, "Missing trusted QA build receipt")
    proof = json.loads(receipt.read_bytes())
    need(proof.get("base") == BASE and proof.get("overlaySHA256") == OVERLAY, "Wrong QA source receipt")
    for k in ("boltSHA256", "infoPlistSHA256"):
        need(isinstance(proof.get(k), str) and re.fullmatch(r"[a-f0-9]{64}", proof[k]), "Invalid required build digest")
    need(not output.exists() and not output.is_symlink() and output.parent.is_dir(), "Output must be a new local directory")
    files, seen, total = {}, set(), 0
    for path in sorted(app.rglob("*")):
        rel = path.relative_to(app).as_posix()
        parts = [x.casefold() for x in rel.split("/")]
        need(not path.is_symlink() and "\\" not in rel and rel.isprintable(), "Unexpected source path or symlink")
        need(not any(part in {"_codesignature", "sc_info", "boltimagepack", "plugins"}
                     or part.endswith((".gguf", ".safetensors", ".mlmodel", ".mlmodelc", ".mlpackage", ".mobileprovision",
                                       ".provisionprofile", ".entitlements", ".p12", ".pfx", ".pem", ".key", ".appex", ".app"))
                     for part in parts), "Unexpected model, signing material or nested target")
        need(rel.casefold() not in seen, "Case-folded path collision")
        seen.add(rel.casefold())
        if path.is_dir():
            continue
        need(path.is_file() and len(files) < 8192, "Unexpected nonregular path or excessive file count")
        count = path.stat().st_size
        total += count
        need(total <= INPUT_LIMIT, "Uncompressed app exceeds the safety cap")
        files[rel] = (path, count)
    need(REQUIRED <= files.keys(), "Missing required app or model-import metadata/resources")
    with tempfile.TemporaryDirectory(dir=output.parent, prefix=".bolt-physical-qa-") as tmp:
        artifact = Path(tmp) / NAME
        digests = {}
        with zipfile.ZipFile(artifact, "x", compression=zipfile.ZIP_DEFLATED) as z:
            for rel, (path, count) in files.items():
                with path.open("rb") as stream:
                    data = stream.read(count + 1)
                need(len(data) == count and not path.is_symlink(), "App inputs changed during packaging")
                inspect(rel, data)
                digests[ZIP_ROOT + rel] = sha(data)
                entry = zipfile.ZipInfo(ZIP_ROOT + rel)
                entry.create_system = 3
                entry.external_attr = (0o100755 if rel == "Bolt" or data[:4] in APPLE_MAGIC else 0o100644) << 16
                z.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED)
        need(digests[ZIP_ROOT + "Bolt"] == proof["boltSHA256"] and
             digests[ZIP_ROOT + "Info.plist"] == proof["infoPlistSHA256"], "Input bytes differ from native QA build receipt")
        need(0 < artifact.stat().st_size <= ARCHIVE_LIMIT, "QA archive exceeds 50 MB safety cap")
        with zipfile.ZipFile(artifact) as z:
            need(set(z.namelist()) == set(digests) and len(z.namelist()) == len(digests), "Unexpected ZIP members")
            need(z.testzip() is None, "ZIP CRC check failed")
            need(all(sha(z.read(n)) == d for n, d in digests.items()), "ZIP content digest mismatch")
        checksum = (sha(artifact.read_bytes()) + "  " + NAME + "\n").encode()
        output.mkdir(mode=0o700)
        with (output / (NAME + ".sha256")).open("xb") as target:
            target.write(checksum)
        os.link(artifact, output / NAME)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("prebuilt_qa_app", type=Path)
    parser.add_argument("trusted_build_receipt", type=Path)
    parser.add_argument("new_local_output", type=Path)
    args = parser.parse_args()
    try:
        package(args.prebuilt_qa_app, args.trusted_build_receipt, args.new_local_output)
    except (ValueError, OSError, zipfile.BadZipFile, plistlib.InvalidFileException) as error:
        parser.exit(1, f"QA archive refused: {error}\n")
