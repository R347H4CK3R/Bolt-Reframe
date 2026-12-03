#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:---full}"
if (( $# > 1 )) || [[ "$mode" != "--full" && "$mode" != "--compile-only" && "$mode" != "--model-free" ]]; then
  echo "Usage: $0 [--compile-only|--model-free|--full]" >&2
  exit 64
fi
if [[ "$(uname -s)" != "Darwin" ]] || ! command -v xcodebuild >/dev/null || ! xcrun --sdk iphoneos --show-sdk-path >/dev/null; then
  echo "Native iPhone build requires macOS with a selected full Xcode installation and the iOS SDK." >&2
  exit 69
fi
for tool in xcodegen swiftc; do
  command -v "$tool" >/dev/null || { echo "Missing build tool: $tool" >&2; exit 69; }
done
./scripts/setup-framework.sh
xcodegen generate
mkdir -p build
xcodebuild -project Bolt.xcodeproj -scheme Bolt -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/build/derived" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=NO build
app="$PWD/build/derived/Build/Products/Release-iphoneos/Bolt.app"
test -f "$app/Bolt"
check_value() {
  local field="$1" actual="$2" expected="$3"
  printf '%s: %s\n' "$field" "$actual"
  [[ "$actual" == "$expected" ]] || { echo "Expected $expected for $field" >&2; return 1; }
}
check_value architecture "$(lipo -archs "$app/Bolt")" arm64
check_value bundle "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")" com.nickel.boltreframe
check_value version "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Info.plist")" 4.0.0
check_value build "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$app/Info.plist")" 20
check_value minimum-ios "$(/usr/libexec/PlistBuddy -c 'Print MinimumOSVersion' "$app/Info.plist")" 26.0
check_value display-name "$(/usr/libexec/PlistBuddy -c 'Print CFBundleDisplayName' "$app/Info.plist")" "Bolt v4"
test ! -f "$app/embedded.mobileprovision"
test -f "$app/Frameworks/llama.framework/llama"
test -f "$app/onekit-tools.json"
test -f "$app/model-tool-fixtures.json"
test -f "$app/packing-plan.json"
test -f "$app/Qwen-APACHE-2.0.txt"
test ! -f "$app/BoltCore.gguf"
{ xcodebuild -version; lipo -archs "$app/Bolt"; shasum -a 256 "$app/Bolt"; echo "ARM64 executable verified; compile-only output does not include model weights."; } > build/native-compile.txt
if [[ "$mode" == "--compile-only" ]]; then
  cat build/native-compile.txt
  exit 0
fi
if [[ "$mode" == "--model-free" ]]; then
  ./scripts/package-model-free-public-qa.sh --candidate
  exit 0
fi
./scripts/prepare-bundled-model.sh
model="$PWD/vendor/BoltCore.gguf"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
mv_app="$stage/Payload/Bolt.app"
# Copy the small app payload without making a second 2.5 GB staging copy.
mkdir "$mv_app"
rsync -a --exclude '/BoltCore.gguf' "$app/" "$mv_app/"
ln "$model" "$mv_app/BoltCore.gguf" || cp "$model" "$mv_app/BoltCore.gguf"
out="$PWD/build/Bolt-Bundled-unsigned.ipa"
rm -f "$out"
(
 cd "$stage"
 zip -qry "$out" Payload -x '*/BoltCore.gguf'
 zip -q0 "$out" Payload/Bolt.app/BoltCore.gguf
)
unzip -tq "$out"
zipinfo -1 "$out" | grep -Fx 'Payload/Bolt.app/Bolt'
{ python3 scripts/verify-bundled-model.py --ipa "$out"; shasum -a 256 "$out"; } | tee build/verification.txt
