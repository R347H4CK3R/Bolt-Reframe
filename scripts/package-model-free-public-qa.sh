#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$#:${1:-}" in
  '0:') root="$PWD/build/public-qa"; name=Bolt-iPhone-unsigned-model-free-QA.ipa ;;
  '1:--candidate') root="$PWD/build/v4-model-free"; name=Bolt-v4.ipa ;;
  *) echo "Usage: $0 [--candidate]" >&2; exit 64 ;;
esac
app="$PWD/build/derived/Build/Products/Release-iphoneos/Bolt.app"
mkdir -p "$root"
for output in "$root/$name" "$root/$name.sha256"; do
  test ! -e "$output" && test ! -L "$output" || { echo "Refusing to replace $output" >&2; exit 1; }
done
test -f "$app/Bolt"
test "$(lipo -archs "$app/Bolt")" = arm64
test ! -e "$app/embedded.mobileprovision" && test ! -L "$app/embedded.mobileprovision"
test ! -e "$app/_CodeSignature" && test ! -L "$app/_CodeSignature"
stage="$(mktemp -d "$root/.model-free.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
cp -R "$app" "$stage/Payload/Bolt.app"
(cd "$stage"; zip -qry "$name" Payload)
python3 -I - "$stage/$name" "$app/Bolt" <<'PY'
import hashlib, pathlib, plistlib, sys, zipfile

file = pathlib.Path(sys.argv[1])
source = pathlib.Path(sys.argv[2])
assert 0 < file.stat().st_size <= 50_000_000, 'Model-free archive must not exceed the 50 MB safety cap.'
with zipfile.ZipFile(file) as bundle:
    root = 'Payload/Bolt.app/'
    names = bundle.namelist()
    assert len(names) == len(set(names)), 'Archive contains duplicate names.'
    assert all(not path.lower().endswith(('.gguf','.mobileprovision','.p12','.pem','.key'))
               and 'boltimagepack/' not in path.lower() for path in names), 'Unexpected model or signing material.'
    info = plistlib.loads(bundle.read(root+'Info.plist'))
    assert (info['CFBundleIdentifier'],info['CFBundleShortVersionString'],info['CFBundleVersion'],info['MinimumOSVersion']) == ('com.nickel.boltreframe','4.0.0','20','26.0')
    assert info['CFBundleDisplayName'] == 'Bolt v4' and info['CFBundleExecutable'] == 'Bolt'
    assert bundle.testzip() is None
    assert root+'Frameworks/llama.framework/llama' in names
    def digest(stream):
        value = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            value.update(chunk)
        return value.digest()
    with bundle.open(root+'Bolt') as archived, source.open('rb') as compiled:
        assert digest(archived) == digest(compiled), 'Archive executable is not byte-identical to the ARM64-checked build.'
PY
(cd "$stage"; shasum -a 256 "$name" > "$name.sha256")
# Publish locally only, with no clobber. Validation failures leave no IPA.
ln "$stage/$name" "$root/$name"
if ! ln "$stage/$name.sha256" "$root/$name.sha256"; then
  rm -f "$root/$name"
  exit 1
fi
printf '%s\n' "$root/$name"
