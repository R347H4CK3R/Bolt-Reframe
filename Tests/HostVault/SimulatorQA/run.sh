#!/usr/bin/env bash
set -euo pipefail
umask 077

fail() { echo "QA BLOCKED: $*" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || fail "macOS/Xcode Simulator required"
[[ $# == 3 ]] || fail "usage: bash run.sh HOST_VAULT_DIR iPhone_SIM_DEVICE_TYPE iOS_26_SIM_RUNTIME"
source_dir="$(cd "$1" && pwd -P)"
kind="$2"
runtime="$3"
[[ "$kind" =~ ^com\.apple\.CoreSimulator\.SimDeviceType\.iPhone-[A-Za-z0-9-]+$ ]] || fail "expected iPhone device type, never a device identifier"
[[ "$runtime" =~ ^com\.apple\.CoreSimulator\.SimRuntime\.iOS-26(-[0-9]+)?(-[0-9]+)?$ ]] || fail "expected installed iOS 26 Simulator runtime"
here="$(cd "$(dirname "$0")" && pwd -P)"
for t in xcodegen xcodebuild xcrun codesign python3 git shasum; do
    command -v "$t" >/dev/null || fail "missing preinstalled $t (installation not attempted)"
done
tmp="$(mktemp -d "${TMPDIR:-/tmp}/BoltVaultSimulatorQA.XXXXXX")"
udid=""
cleanup() {
    if [[ -n "$udid" ]]; then
        xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
        xcrun simctl delete "$udid" >/dev/null 2>&1 || echo "QA cleanup failed for disposable simulator $udid" >&2
    fi
    rm -rf -- "$tmp"
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
mkdir "$tmp/Inputs" "$tmp/evidence"
pin() {
    local filename="$1" expected="$2"
    [[ -f "$source_dir/$filename" && ! -L "$source_dir/$filename" ]] || fail "missing regular fixture $filename"
    cp "$source_dir/$filename" "$tmp/Inputs/$filename"
    [[ "$(git hash-object "$tmp/Inputs/$filename")" == "$expected" ]] || fail "wrong exact fixture bytes: $filename"
}
pin BoltEncryptedStorageFoundation.swift 8e084e0df6c9f474d0be2235b8ca306ad3f41da9
pin BoltEncryptedStorageFoundationTests.swift 074696ba2fcd95dcc5b5b7a8611f7196f1c19c2d
cp "$here/Host.swift" "$here/project.yml" "$here/VaultFoundationQA.entitlements" "$here/validate.py" "$here/sim_ent.py" "$tmp/"
(cd "$tmp" && shasum -a 256 Inputs/*.swift Host.swift project.yml VaultFoundationQA.entitlements validate.py sim_ent.py)
shasum -a 256 "$here/run.sh"
cd "$tmp"
xcodegen generate --spec project.yml || fail "detached XcodeGen wiring could not be generated"
new_udid="$(xcrun simctl create 'Bolt Vault Synthetic Disposable QA' "$kind" "$runtime")" || fail "could not create a new disposable Simulator on the installed runtime"
[[ "$new_udid" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]] || fail "unexpected identifier from simctl create"
udid="$new_udid"
destination="platform=iOS Simulator,id=$udid"
args=(-project VaultFoundationQA.xcodeproj -scheme VaultFoundationQA -configuration Debug
      -sdk iphonesimulator -destination "$destination" -derivedDataPath "$tmp/DerivedData"
      -disableAutomaticPackageResolution)
xcodebuild "${args[@]}" build-for-testing || fail "Simulator-only build/signing prerequisite failed; no native test ran"

products="$tmp/DerivedData/Build/Products/Debug-iphonesimulator"
app="$products/VaultFoundationQA.app"
hosted="$app/PlugIns/VaultFoundationQATests.xctest"
[[ -d "$app" && -d "$hosted" ]] || fail "expected standalone app and its embedded XCTest bundle"
capture() {
    local label="$1" bundle="$2" exec="$3"
    [[ -f "$exec" && ! -L "$exec" && ! -e "$bundle/embedded.mobileprovision" && ! -e "$bundle/embedded.provisionprofile" ]] ||
        fail "binary missing or provisioning artifact present"
    codesign --verify --strict "$bundle" || fail "could not verify the ad-hoc signature for $label"
    cp "$bundle/Info.plist" "$tmp/evidence/$label.info.plist"
    codesign -d --verbose=4 "$bundle" >"$tmp/evidence/$label.signature.txt" 2>&1 ||
        fail "could not read effective $label signature"
    codesign -d --entitlements :- "$bundle" >"$tmp/evidence/$label.entitlements.plist" 2>"$tmp/evidence/$label.codesign.stderr" ||
        fail "could not read effective $label entitlements"
    xcrun vtool -show-build "$exec" >"$tmp/evidence/$label.build.txt" ||
        fail "could not inspect Mach-O platform for $label"
}
capture host "$app" "$app/VaultFoundationQA"
capture tests "$hosted" "$hosted/VaultFoundationQATests"
python3 validate.py products "$tmp/evidence" "$app/VaultFoundationQA" "$hosted/VaultFoundationQATests" || fail "Simulator signing/entitlement isolation not established; no native test ran"

xcrun simctl boot "$udid" || fail "fresh Simulator could not boot"
xcrun simctl bootstatus "$udid" -b || fail "fresh Simulator could not become ready"
xcrun simctl listapps "$udid" >"$tmp/evidence/installed-apps.txt" || fail "could not check fresh Simulator inventory"
if grep -Eq '(^|[^[:alnum:]_.])com\.nickel\.boltreframe([^[:alnum:]_.]|$)' "$tmp/evidence/installed-apps.txt"; then
    fail "production Bolt app present on test device; no native test ran"
fi
result="$tmp/VaultNative.xcresult"
set +e
xcodebuild "${args[@]}" -parallel-testing-enabled NO -resultBundlePath "$result" \
    -only-testing:VaultFoundationQATests/BoltEncryptedStorageFoundationTests/testNativeKeychainAndProtectedAtomicRoundTrip \
    test-without-building 2>&1 | tee "$tmp/evidence/xcode-test.log"
rc=${PIPESTATUS[0]}
set -e
if grep -Eq -- '(-34018|errSecMissingEntitlement)' "$tmp/evidence/xcode-test.log"; then
    fail "Simulator Security entitlement refused; not a host crypto failure or a pass"
fi
[[ "$rc" == 0 && -d "$result" ]] || fail "native test or Simulator execution failed (not a pass)"
xcrun xcresulttool get test-results summary --path "$result" >"$tmp/evidence/summary.json" ||
    fail "could not read exact XCTest summary"
xcrun xcresulttool get test-results tests --path "$result" >"$tmp/evidence/tests.json" ||
    fail "could not read exact XCTest tree"
python3 validate.py result "$tmp/evidence" || fail "native result was skipped, wrong, or unproven"
(cd "$tmp/evidence" && shasum -a 256 host.entitlements.plist tests.entitlements.plist summary.json tests.json)
