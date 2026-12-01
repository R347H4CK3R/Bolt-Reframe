"""Verify transport part hashes and reconstruct one unsigned IPA, without extraction."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
from tempfile import mkstemp
import zipfile

FILENAME = "Bolt-2.0.0-unsigned.ipa"
MAX_PART = 900 * 1024 * 1024

def digest_ok(value):
    return isinstance(value, str) and re.fullmatch(r"[0-9a-f]{64}", value)

def assemble(manifest_file: Path, output: Path, source: str) -> Path:
    if output.exists():
        raise FileExistsError(output)
    if not re.fullmatch(r"[0-9a-f]{40}", source):
        raise ValueError("Expected a full source commit")
    if manifest_file.stat().st_size > 256 * 1024:
        raise ValueError("Unexpectedly large manifest")
    m = json.loads(manifest_file.read_text(encoding="utf-8"))
    parts = m.get("parts")
    if m.get("source_commit") != source or m.get("filename") != FILENAME or not digest_ok(m.get("sha256")):
        raise ValueError("Wrong source or digest")
    if not isinstance(parts, list) or not 1 <= len(parts) <= 999:
        raise ValueError("Wrong number of parts")
    for i, part in enumerate(parts):
        if (part.get("name") != f"{FILENAME}.part-{i:03d}" or not digest_ok(part.get("sha256"))
            or type(part.get("bytes")) is not int or not 1 <= part["bytes"] <= MAX_PART):
            raise ValueError(f"Malformed part {i}")
    if sum(part["bytes"] for part in parts) != m.get("bytes"):
        raise ValueError("Manifest length mismatch")
    fd, raw = mkstemp(prefix=".bolt-assembly-", suffix=".tmp", dir=output.parent)
    tmp = Path(raw)
    try:
        whole = hashlib.sha256()
        with os.fdopen(fd, "wb") as sink:
            for part in parts:
                path = manifest_file.parent / part["name"]
                if path.is_symlink() or path.stat().st_size != part["bytes"]:
                    raise ValueError(f"Wrong on-disk length for {part['name']}")
                digest = hashlib.sha256()
                with path.open("rb") as f:
                    while block := f.read(8 * 1024 * 1024):
                        sink.write(block)
                        digest.update(block)
                        whole.update(block)
                if digest.hexdigest() != part["sha256"]:
                    raise ValueError(f"Corrupt part: {part['name']}")
        if whole.hexdigest() != m["sha256"] or tmp.stat().st_size != m["bytes"]:
            raise ValueError("Reassembled IPA does not match build output")
        with zipfile.ZipFile(tmp) as archive:
            names = archive.namelist()
            for entry in ("Info.plist", "Bolt", "BoltCore.gguf"):
                if names.count(f"Payload/Bolt.app/{entry}") != 1:
                    raise ValueError(f"Missing or duplicate Bolt IPA entry: {entry}")
        if output.exists():
            raise FileExistsError(output)
        tmp.rename(output)
    finally:
        if tmp.exists():
            tmp.unlink()
    return output

if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("manifest", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("source")
    a = p.parse_args()
    print(assemble(a.manifest, a.output, a.source))
