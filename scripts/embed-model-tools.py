#!/usr/bin/env python3
"""Embed OneKit's declarative tool manifest in the exact published GGUF.

No third-party modules. The original tensor data, tensor table, and tokenizer
metadata are preserved. This tool never modifies the input file.
"""
import argparse
import hashlib
import json
import os
import struct
import tempfile
from pathlib import Path

BASE_SHA = "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597"
BASE_SIZE = 2497281120
KEY = "onekit.tools.v1"
WIDTHS = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}
MANIFEST = Path(__file__).resolve().parents[1] / "ModelPack" / "onekit-tools.json"

def exact(f, n):
    b = f.read(n)
    if len(b) != n:
        raise ValueError("Truncated GGUF header")
    return b

def number(f, fmt):
    return struct.unpack("<" + fmt, exact(f, struct.calcsize("<" + fmt)))[0]

def string(f, *, keep=True):
    n = number(f, "Q")
    if n > 16_777_216 or f.tell() + n > 16_777_216:
        raise ValueError("GGUF header exceeded safe scan limit")
    if keep:
        return exact(f, n).decode("utf-8")
    f.seek(n, 1)

def skip(f, n):
    if n < 0 or f.tell() + n > 16_777_216:
        raise ValueError("GGUF header exceeded safe scan limit")
    f.seek(n, 1)

def inspect(f):
    f.seek(0)
    magic, version, tensors, count = struct.unpack("<4sIQQ", exact(f, 24))
    if magic != b"GGUF" or version != 3 or tensors > 8192 or count > 512:
        raise ValueError("Expected a bounded little-endian GGUF v3 header")
    align = 32
    found = {}
    names = set()
    for _ in range(count):
        k = string(f)
        if k in names:
            raise ValueError("Duplicate metadata key")
        names.add(k)
        t = number(f, "I")
        if t == 8:
            v = string(f, keep=k in (KEY, "general.architecture"))
            if v is not None: found[k] = v
        elif t == 4 and k == "general.alignment":
            align = number(f, "I")
        elif t in WIDTHS:
            skip(f, WIDTHS[t])
        elif t == 9:
            kind, n = number(f, "I"), number(f, "Q")
            if kind == 8:
                if n > 1_500_000: raise ValueError("Too many strings")
                for _ in range(n): string(f, keep=False)
            elif kind in WIDTHS:
                skip(f, WIDTHS[kind] * n)
            else:
                raise ValueError("Unsupported GGUF metadata array")
        else:
            raise ValueError("Unsupported GGUF metadata value")
    metadata_end = f.tell()
    if KEY in names and KEY not in found:
        raise ValueError("Tool manifest must be a string")
    for _ in range(tensors):
        string(f, keep=False)
        dimensions = number(f, "I")
        if not 1 <= dimensions <= 4:
            raise ValueError("Bad tensor dimensions")
        skip(f, 8 * dimensions + 4 + 8)
    table_end = f.tell()
    if not 8 <= align <= 4096 or align & (align - 1):
        raise ValueError("Bad GGUF alignment")
    data_start = (table_end + align - 1) & -align
    return count, metadata_end, table_end, data_start, align, found

def ggstr(s):
    b = s.encode("utf-8")
    return struct.pack("<Q", len(b)) + b

def manifest():
    j = json.loads(MANIFEST.read_text(encoding="utf-8"))
    assert j["version"] == 1 and len(j["tools"]) == 35
    assert len({x["name"] for x in j["tools"]}) == 35
    return json.dumps(j, ensure_ascii=True,separators=(",",":"))

def execute(source, output):
    source = source.resolve()
    output = output.resolve()
    if output.exists() or source == output:
        raise ValueError("Use a new output file; nothing will be overwritten")
    if source.stat().st_size != BASE_SIZE:
        raise ValueError("Wrong model file length; use the exact Q4_K_M listed in the README")
    with source.open("rb") as f:
        count, metadata_end, table_end, data_start, align, found = inspect(f)
        if found.get("general.architecture") != "qwen3" or KEY in found:
            raise ValueError("Wrong model architecture or already packed")
        f.seek(0)
        header = bytearray(exact(f, data_start))
        old_sha = hashlib.sha256(header)
        struct.pack_into("<Q", header, 16, count + 1)
        inserted = ggstr(KEY) + struct.pack("<I", 8) + ggstr(manifest())
        rebuilt = header[:metadata_end] + inserted + header[metadata_end:table_end]
        rebuilt += bytes((-len(rebuilt)) % align)
        output.parent.mkdir(exist_ok=True)
        fd, temp = tempfile.mkstemp(dir=output.parent, prefix=".onekit-", suffix=".gguf")
        try:
            new_sha = hashlib.sha256(rebuilt)
            payload_sha = hashlib.sha256()
            with os.fdopen(fd, "wb") as o:
                o.write(rebuilt)
                while block := f.read(8 * 1024 * 1024):
                    old_sha.update(block)
                    new_sha.update(block)
                    payload_sha.update(block)
                    o.write(block)
                o.flush(); os.fsync(o.fileno())
            if old_sha.hexdigest() != BASE_SHA:
                raise ValueError("Source SHA-256 does not match the published model")
            with open(temp, "rb") as check:
                _, _, _, new_data, _, fields = inspect(check)
                if new_data != len(rebuilt) or fields.get(KEY) != manifest():
                    raise RuntimeError("Output GGUF failed round-trip inspection")
                check.seek(new_data)
                if hashlib.file_digest(check,"sha256").hexdigest() != payload_sha.hexdigest():
                    raise RuntimeError("Tensor region failed byte-for-byte hash comparison")
            if output.exists():
                raise ValueError("Output path appeared; refusing to replace it")
            os.link(temp,output)
            print("BASE_SHA256",old_sha.hexdigest())
            print("TENSOR_REGION_SHA256",payload_sha.hexdigest())
            print("PACKED_SHA256",new_sha.hexdigest())
            print("PACKED_BYTES",output.stat().st_size)
            print("PASS 35 tools embedded, byte-identical tensor region")
        finally:
            os.unlink(temp)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("source",type=Path)
    p.add_argument("output",type=Path)
    a=p.parse_args()
    try:
        execute(a.source,a.output)
    except (ValueError, OSError, RuntimeError) as e:
        p.exit(2,f"Error: {e}\n")

if __name__=="__main__":
    main()
