#!/usr/bin/env bash
# Synthetic-only pair. Never upload or print xctest/xcresult or unified-log rows.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
root="$PWD"
model_sha="430e67300a501e31fa0a1a7d458d271c119c20ff2f35e92428619b72d2b6f018"
case "${BOLT_SIM_BACKEND_ORDER:-baseline-first}" in
  baseline-first) order=(baseline apple-blas) ;;
  blas-first) order=(apple-blas baseline) ;;
  *) echo "backend_pair=invalid_order"; exit 2 ;;
esac
test "$(uname -m)" = arm64
test ! -e vendor/llama.xcframework
mkdir -p "$root/build"
scratch="$(mktemp -d "$root/build/backend-pair.XXXXXX")"
udid=""
cleanup() {
  if [[ -n "$udid" ]]; then
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
    xcrun simctl delete "$udid" >/dev/null 2>&1 || true
  fi
  rm -rf -- "$scratch"
}
trap cleanup EXIT
phase=prerequisites
trap 'printf "backend_pair_failure=%s\n" "$phase"' ERR
command -v xcodegen >/dev/null 2>&1 || brew install xcodegen >"$scratch/prereq.log" 2>&1
xcodebuild -version >"$scratch/xcode.log" 2>&1
xcrun simctl list devices available --json >"$scratch/devices.json" 2>"$scratch/simctl.log"
runtime="$(python3 - "$scratch/devices.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))["devices"]
available = [r for r, ds in data.items() if ".iOS-" in r
             and any(d.get("isAvailable") and d["name"] == "iPhone 16 Plus" for d in ds)]
assert available
print(max(available, key=lambda item: tuple(map(int, item.split(".iOS-")[1].split("-")))))
PY
)"
phase=model
bash scripts/prepare-bundled-model.sh >"$scratch/model.log" 2>&1
test "$(stat -f %z vendor/BoltCore.gguf)" = 2497282720
printf '%s  %s\n' "$model_sha" vendor/BoltCore.gguf | shasum -a 256 -c --status
rm -f vendor/StockQwen.gguf
printf 'model_digest=verified backend_arms=2 repetitions_per_arm=1\n'

failed=0
for arm in "${order[@]}"; do
  printf 'backend_arm=%s\n' "$arm"
  derived="$scratch/derived-$arm"
  phase=sim_framework
  BOLT_SIM_BACKEND="$arm" bash scripts/setup-simulator-framework.sh >"$scratch/framework.log" 2>&1
  if [[ "$arm" == apple-blas ]]; then
    grep -Fxq 'ggml_blas_target=compiled_apple_accelerate' "$scratch/framework.log"
    printf 'ggml_blas_target=compiled_apple_accelerate\n'
  fi
  phase=project
  xcodegen generate >"$scratch/xcodegen.log" 2>&1
  phase=sim_create
  udid="$(xcrun simctl create "Bolt Backend QA" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Plus "$runtime" 2>"$scratch/simctl.log")"
  [[ "$udid" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]]
  xcrun simctl boot "$udid" >"$scratch/simctl.log" 2>&1
  xcrun simctl bootstatus "$udid" -b >"$scratch/simctl.log" 2>&1

  phase=sim_build
  xcodebuild -project Bolt.xcodeproj -scheme Bolt -configuration Debug -sdk iphonesimulator \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build-for-testing >"$scratch/build.log" 2>&1
  app="$derived/Build/Products/Debug-iphonesimulator/Bolt.app"
  test -x "$app/Bolt"
  ln "$root/vendor/BoltCore.gguf" "$app/BoltCore.gguf"
  printf '%s  %s\n' "$model_sha" "$app/BoltCore.gguf" | shasum -a 256 -c --status

  phase=sim_execution
  started="$(date '+%Y-%m-%d %H:%M:%S')"
  test_rc=0
  xcodebuild -project Bolt.xcodeproj -scheme Bolt -configuration Debug -sdk iphonesimulator \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$derived" \
    -resultBundlePath "$scratch/$arm.xcresult" -parallel-testing-enabled NO \
    -only-testing:BoltConnectedUITests/BoltPinnedModelPrivacyUITests \
    CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES test-without-building \
      >"$scratch/raw-xctest.log" 2>&1 || test_rc=$?
  timing_rc=0
  if xcrun simctl spawn "$udid" log show --style json --start "$started" \
       --predicate 'subsystem == "com.nickel.boltreframe" AND category == "InferenceTiming"' \
       >"$scratch/raw-timing.json" 2>"$scratch/raw-timing-error.log"; then
    python3 scripts/analyze-pinned-model-timing.py "$scratch/raw-timing.json" || timing_rc=$?
  else
    printf 'inference_timing=collection_unavailable\n'
    timing_rc=1
  fi
  printf 'backend_arm_result=%s xctest_exit=%s timing_exit=%s\n' "$arm" "$test_rc" "$timing_rc"
  if (( test_rc != 0 || timing_rc != 0 )); then failed=1; fi

  phase=sim_cleanup
  xcrun simctl shutdown "$udid" >"$scratch/simctl.log" 2>&1 || true
  xcrun simctl delete "$udid" >"$scratch/simctl.log" 2>&1
  udid=""
  mv vendor/llama.xcframework "$scratch/llama-$arm.xcframework"
  rm -rf -- "$derived" "$scratch/$arm.xcresult" "$scratch/raw-xctest.log" "$scratch/raw-timing.json"
done
exit "$failed"
