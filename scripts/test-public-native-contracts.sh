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
python3 Tests/ReleaseChecks/test_ios_projects_wiring.py
python3 Tests/ReleaseChecks/test_bolt_update_wiring.py
python3 Tests/ReleaseChecks/test_space_plain_scroll_wiring.py Sources/BoltSpaceScreen.swift
python3 Tests/ReleaseChecks/test_system_photo_contract.py Sources/BoltPhotoScreen.swift
swiftc -swift-version 6 -parse-as-library Sources/BoltProjectStore.swift Tests/ReleaseChecks/BoltProjectStoreChecks.swift -o "$stage/projects"
"$stage/projects"
swiftc -swift-version 6 -parse-as-library Sources/BoltSpaceFileStore.swift Tests/ReleaseChecks/BoltSpaceFileChecks.swift -o "$stage/space"
"$stage/space"
swiftc -swift-version 6 -parse-as-library Sources/BoltUpdateCatalog.swift Tests/ReleaseChecks/BoltUpdateCatalogChecks.swift -o "$stage/updates"
"$stage/updates"
python3 Tests/ReleaseChecks/test_work_mode_wiring.py
python3 Tests/ReleaseChecks/test_space_office_recovery_wiring.py
python3 Tests/test-studio-draft-budget.py
swiftc -swift-version 6 -parse-as-library Sources/BoltWorkDraftStore.swift Tests/ReleaseChecks/BoltWorkDraftStoreChecks.swift -o "$stage/work"
"$stage/work"
python3 Tests/ReleaseChecks/make_space_office_fixture.py "$stage/BoltOfficeFixture.docx"
swiftc -swift-version 6 -parse-as-library Sources/BoltSpaceFileStore.swift Tests/ReleaseChecks/BoltSpaceOfficeRecoveryChecks.swift -o "$stage/office"
"$stage/office" "$stage/BoltOfficeFixture.docx"
python3 Tests/ReleaseChecks/test_chat_work_shortcut.py
python3 Tests/ReleaseChecks/test_prefill_cancel_bridge.py "$PWD"
bash -n Tests/ReleaseChecks/test_model_import_cold_launch.sh
node Tests/ReleaseChecks/test_offline_progress_honesty.mjs Sources/OneKitApp.swift
python3 Tests/ReleaseChecks/test_daily_review_toggle_schedule.py --swift
