"""Prepare a temporary draft-release transfer of an already verified IPA."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
from tempfile import mkdtemp
import json
import re
import shutil

CHUNK = 8 * 1024 * 1024
MAX_PART = 900 * 1024 * 1024

def prepare(ipa: Path, out: Path, source: str, expected: str, part_bytes: int = MAX_PART) -> Path:
    if not re.fullmatch(r"[0-9a-f]{40}", source) or not re.fullmatch(r"[0-9a-f]{64}", expected):
        raise ValueError("Expected a full Git commit and a verified SHA-256")
    if not 0 < part_bytes <= MAX_PART or not ipa.is_file() or ipa.stat().st_size < 1:
        raise ValueError("Expected a nonempty IPA and an allowed part size")
    if out.exists():
        raise FileExistsError(out)
    tmp = Path(mkdtemp(prefix=".bolt-transport-", dir=out.parent))
    whole = sha256()
    manifest = {"source_commit": source, "filename": "Bolt-2.0.0-unsigned.ipa", "parts": []}
    total = 0
    try:
        with ipa.open("rb") as src:
            while first := src.read(min(CHUNK, part_bytes)):
                part = len(manifest["parts"])
                if part >= 999:
                    raise ValueError("Too many transport parts")
                name = f"{manifest['filename']}.part-{part:03d}"
                digest = sha256()
                written = 0
                with (tmp / name).open("xb") as target:
                    block = first
                    while block:
                        target.write(block)
                        digest.update(block)
                        whole.update(block)
                        written += len(block)
                        if written == part_bytes:
                            break
                        block = src.read(min(CHUNK, part_bytes - written))
                total += written
                manifest["parts"].append({"name": name, "bytes": written, "sha256": digest.hexdigest()})
        if whole.hexdigest() != expected or ipa.stat().st_size != total:
            raise ValueError("Re-read IPA does not match its verified build output")
        manifest.update(bytes=total, sha256=whole.hexdigest())
        (tmp / "Bolt-2.0.0-draft-transport.json").write_text(json.dumps(manifest, indent=2) + "\n")
        tmp.rename(out)
    finally:
        if tmp.is_dir():
            shutil.rmtree(tmp)
    return out / "Bolt-2.0.0-draft-transport.json"

if __name__ == "__main__":
    p = ArgumentParser()
    p.add_argument("ipa", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("source")
    p.add_argument("sha256")
    a = p.parse_args()
    print(prepare(a.ipa, a.out, a.source, a.sha256))
