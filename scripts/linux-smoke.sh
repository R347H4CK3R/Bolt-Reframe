#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 3 ]] || { echo "Usage: $0 directory-of-b12847-headers directory-of-b12847-linux-binaries model.gguf" >&2; exit 2; }
h="$(realpath "$1")"; lib="$(realpath "$2")"; model="$(realpath "$3")"
stage="$(mktemp -d)"; trap 'rm -rf "$stage"' EXIT
g++ -std=c++17 -O2 -Wno-deprecated-declarations -I"$h" -c Native/OneKitBridge.cpp -o "$stage/bridge.o"
swiftc -module-cache-path "$stage/modules" -swift-version 6 -import-objc-header Native/OneKitBridge.h \
 Sources/ToolCore.swift Sources/ToolManifest.swift Sources/UtilityCore.swift Sources/DeskCore.swift Sources/LocalModel.swift Tests/NativeSmoke.swift "$stage/bridge.o" -L "$lib" -lllama -lggml -lstdc++ -o "$stage/smoke"
swiftlibs="$(dirname "$(realpath "$(command -v swiftc)")")/../lib/swift/linux"
ONEKIT_LINUX_BACKENDS="$lib" LD_LIBRARY_PATH="$lib:$swiftlibs:${LD_LIBRARY_PATH:-}" "$stage/smoke" "$model"
