#!/usr/bin/env python3
"""Guard the only studio-draft token request against the actual native bridge cap."""
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
swift = (root / "Sources/LocalModel.swift").read_text(encoding="utf-8")
native = (root / "Native/OneKitBridge.cpp").read_text(encoding="utf-8")
swift_match = re.search(r"func studioDraft\([\s\S]*?maxTokens:\s*(\d+)\)", swift)
native_match = re.search(r"int32_t ok_prompt_begin\([\s\S]*?limit\s*>\s*(\d+)\)", native)
assert swift_match and native_match, "Expected studio draft or native cap call path missing"
asked, limit = int(swift_match[1]), int(native_match[1])
assert 0 < asked <= limit, f"studioDraft requests {asked} tokens; native bridge only accepts {limit}"
# The Swift declaration may wrap across lines; inspect only its signature.
generate = re.search(r"private\s+func\s+generate\(([\s\S]*?)\)\s*throws\s*->\s*String\s*\{", swift)
assert generate, "Expected ordinary generation signature"
ordinary = re.search(r"\bmaxTokens:\s*Int32\s*=\s*(\d+)\b", generate[1])
assert ordinary and int(ordinary[1]) == 320, "Ordinary chat budget changed"
print(f"PASS studioDraft request {asked} is within native maximum {limit}; ordinary remains 320")
