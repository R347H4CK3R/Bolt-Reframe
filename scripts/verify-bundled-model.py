#!/usr/bin/env python3
"""Verify the pinned packed file, or its exact resource entry in an IPA."""
import argparse
import hashlib
import json
from pathlib import Path
import zipfile
PLAN = Path(__file__).resolve().parents[1] / "ModelPack" / "packing-plan.json"
BUNDLE_PATH = "Payload/Bolt.app/BoltCore.gguf"

def check(stream,size,plan):
    if size!=plan["newBytes"]:
        raise SystemExit(f"ERROR Expected {plan['newBytes']} bytes, got {size}")
    h=hashlib.file_digest(stream,"sha256").hexdigest()
    if h!=plan["newSHA"]:
        raise SystemExit("ERROR Model SHA-256 does not match the checked-in tool pack")
    print(f"PASS embedded Qwen GGUF {size} bytes SHA-256 {h}")

def main():
    p=argparse.ArgumentParser(description=__doc__)
    mode=p.add_mutually_exclusive_group(required=True)
    mode.add_argument("--model",type=Path)
    mode.add_argument("--ipa",type=Path)
    a=p.parse_args()
    plan=json.loads(PLAN.read_text())
    if a.model:
        with a.model.open("rb") as f:check(f,a.model.stat().st_size,plan)
    else:
        if a.ipa.stat().st_size >= 3_000_000_000:
            raise SystemExit("ERROR Bolt IPA must stay under 3 GB.")
        with zipfile.ZipFile(a.ipa) as z:
            items=[i for i in z.infolist() if i.filename.startswith("Payload/Bolt.app/") and i.filename.lower().endswith(".gguf")]
            if len(items)!=1 or items[0].filename!=BUNDLE_PATH: raise SystemExit("ERROR A build must contain exactly one bundled model.")
            item=items[0]
            if item.compress_type!=zipfile.ZIP_STORED: raise SystemExit("ERROR GGUF ZIP entry must be stored without recompression.")
            with z.open(item) as f:check(f,item.file_size,plan)
            print(f"IPA_BYTES {a.ipa.stat().st_size}")
if __name__=="__main__":
    main()
