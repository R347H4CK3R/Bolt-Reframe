#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
for test in Tests/test_build_contract.py Tests/test_offline_tool_install.py Tests/test_photo_clip_link.py Tests/test_inbox_integration.py; do python3 "$test"; done
bash scripts/test-core.sh
python3 Tests/ReleaseChecks/test_reference_work_routes.py Sources/BoltV3Catalog.swift
node Tests/ReleaseChecks/test_background_review_reschedule.mjs Sources/OneKitApp.swift
python3 Tests/ReleaseChecks/test_temporary_workspace_native.py .
python3 Tests/ReleaseChecks/test_temp_startup_cleanup.py .
python3 Tests/ReleaseChecks/test_video_background_grace.py .
swiftc -swift-version 6 -parse-as-library Sources/BoltNetworkPolicy.swift Sources/BoltOpenWeb.swift Tests/BoltOpenWebChecks.swift -o "$stage/web"
"$stage/web"
swiftc -swift-version 6 -parse-as-library Sources/BoltMediaSource.swift Tests/BoltMediaSourceChecks.swift -o "$stage/media"
"$stage/media"
swiftc -swift-version 6 -parse-as-library Sources/BoltTemporaryWorkspace.swift Tests/ReleaseChecks/BoltTemporaryWorkspaceStartupChecks.swift -o "$stage/privacy"
"$stage/privacy"
swiftc -swift-version 6 -parse-as-library Sources/BoltFiniteVideoTransferLease.swift Tests/ReleaseChecks/BoltVideoBackgroundGraceChecks.swift -o "$stage/lease"
"$stage/lease"
