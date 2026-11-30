#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
swiftc -module-cache-path "$stage/modules" -swift-version 6 Sources/ToolCore.swift Sources/ToolManifest.swift Sources/UtilityCore.swift Sources/DeskCore.swift Sources/DeskRecipe.swift Tests/ToolCoreTests.swift -o "$stage/check"
"$stage/check"
