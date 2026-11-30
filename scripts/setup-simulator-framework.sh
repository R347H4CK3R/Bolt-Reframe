#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
git clone -q --depth 1 --branch b12847 https://github.com/ggml-org/llama.cpp.git "$stage/src"
test "$(git -C "$stage/src" rev-parse HEAD)" = e18d1b21505423004e48b85403e3c699407e97c1
cmake -S "$stage/src" -B "$stage/objects" \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphonesimulator \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF \
  -DGGML_METAL=OFF -DGGML_OPENMP=OFF -DGGML_BLAS=OFF \
  -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_TOOLS=OFF \
  -DLLAMA_BUILD_SERVER=OFF -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF
cmake --build "$stage/objects" --target llama --parallel 3
libs=()
while IFS= read -r -d '' archive; do libs+=("$archive"); done < <(find "$stage/objects" -type f \( -name "libggml*.a" -o -name libllama.a \) -print0)
test "${#libs[@]}" -ge 4
xcrun libtool -static -o "$stage/combined.a" "${libs[@]}"
f="$stage/llama.framework"
mkdir -p "$f/Headers" vendor
cp "$stage/src/include/"*.h "$stage/src/ggml/include/"*.h "$f/Headers/"
cat > "$f/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.ggml.llama.simulator</string>
<key>CFBundleExecutable</key><string>llama</string>
<key>CFBundleName</key><string>llama</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleVersion</key><string>12847</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
</dict></plist>
PLIST
xcrun -sdk iphonesimulator clang++ -dynamiclib -arch arm64 -mios-simulator-version-min=18.0 \
  -isysroot "$(xcrun -sdk iphonesimulator --show-sdk-path)" \
  -Wl,-force_load,"$stage/combined.a" -framework Foundation -framework Accelerate \
  -install_name @rpath/llama.framework/llama -o "$f/llama"
test "$(lipo -archs "$f/llama")" = arm64
xcrun vtool -show-build "$f/llama" | grep -F IOSSIMULATOR
test ! -e vendor/llama.xcframework
xcodebuild -create-xcframework -framework "$f" -output vendor/llama.xcframework
