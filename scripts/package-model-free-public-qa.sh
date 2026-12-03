#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD/build/public-qa"
app="$PWD/build/derived/Build/Products/Release-iphoneos/Bolt.app"
name=Bolt-iPhone-unsigned-model-free-QA.ipa
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$root" "$stage/Payload"
test ! -e "$root/$name"
test -f "$app/Bolt"
test "$(lipo -archs "$app/Bolt")" = arm64
test ! -f "$app/embedded.mobileprovision"
cp -R "$app" "$stage/Payload/Bolt.app"
(cd "$stage"; zip -qry "$root/$name" Payload)
python3 - "$root/$name" <<'PY'
import pathlib,plistlib,sys,zipfile
file=pathlib.Path(sys.argv[1])
assert 0 < file.stat().st_size <= 50_000_000, 'Public QA archive must not exceed the 50 MB safety cap.'
with zipfile.ZipFile(file) as bundle:
    root='Payload/Bolt.app/'
    info=plistlib.loads(bundle.read(root+'Info.plist'))
    assert (info['CFBundleIdentifier'],info['CFBundleShortVersionString'],info['CFBundleVersion'],info['MinimumOSVersion']) == ('com.nickel.boltreframe','4.0.0','20','26.0')
    assert info['CFBundleDisplayName'] == 'Bolt v4'
    assert bundle.testzip() is None
    assert root+'Bolt' in bundle.namelist()
    assert root+'Frameworks/llama.framework/llama' in bundle.namelist()
    assert all(not path.lower().endswith(('.gguf','.mobileprovision','.p12','.pem','.key')) and 'BoltImagePack/' not in path for path in bundle.namelist())
PY
(cd "$root"; shasum -a 256 "$name" > "$name.sha256")
