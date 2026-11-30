#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p vendor
tag=b12847
name="llama-$tag-xcframework.zip"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
checksum=9e9947d27770ad3cfafe8728daf73f5e38482c3c51e02053ef2a31246b9c8b49
curl -fLsS --retry 2 -o "$stage/framework.zip" "https://github.com/ggml-org/llama.cpp/releases/download/$tag/$name"
printf '%s  %s\n' "$checksum" "$stage/framework.zip" | shasum -a 256 -c
unzip -q "$stage/framework.zip" -d "$stage/extract"
folder="$(find "$stage/extract" -type d -name llama.xcframework -print -quit)"
test -n "$folder" && test -f "$folder/Info.plist"
python3 - "$folder/Info.plist" <<'PY'
import pathlib,plistlib,sys
p=pathlib.Path(sys.argv[1])
d=plistlib.loads(p.read_bytes())
assert any(x["SupportedPlatform"]=="ios" and not x.get("SupportedPlatformVariant")
           and "arm64" in x["SupportedArchitectures"] for x in d["AvailableLibraries"]), "No device ARM64 slice"
PY
if [[ -e vendor/llama.xcframework ]]; then rm -rf vendor/llama.xcframework; fi
mv "$folder" vendor/llama.xcframework
