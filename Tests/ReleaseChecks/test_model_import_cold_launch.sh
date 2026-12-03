#!/usr/bin/env bash
# Run on a disposable GitHub-hosted macOS Simulator with a pre-built Bolt .app.
set -euo pipefail
if [[ "${GITHUB_ACTIONS:-}" != true || "${RUNNER_ENVIRONMENT:-}" != github-hosted || "$#" != 2 ]]; then
  echo "Usage on GitHub-hosted macOS CI: $0 <disposable booted Simulator UDID> <simulator Bolt.app>" >&2
  exit 2
fi
udid=$1
app=$2
bundle=com.nickel.boltreframe
[[ "$udid" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]]
[[ "$(uname -s)" == Darwin && -d "$app" ]]
actual=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
[[ "$actual" == "$bundle" ]]
xcrun simctl bootstatus "$udid" -b
if xcrun simctl get_app_container "$udid" "$bundle" >/dev/null 2>&1; then
  echo "Refusing a simulator containing an existing installation." >&2
  exit 2
fi
xcrun simctl install "$udid" "$app"
trap 'xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
      xcrun simctl uninstall "$udid" "$bundle" >/dev/null 2>&1' EXIT
data="$(xcrun simctl get_app_container "$udid" "$bundle" data)"
stage=".import-52334455-6677-4889-AABB-CCDDEEFF0011.gguf"
home="$data/Library/Application Support/Bolt"
python3 - "$home" "$stage" <<'PY'
from pathlib import Path
import sys
home, stage = Path(sys.argv[1]), sys.argv[2]
assert not home.exists() and not home.is_symlink(), 'expected untouched Bolt data root'
home.mkdir(parents=True)
(home / stage).write_bytes(b'synthetic interrupted import')
(home / 'OfflineModel.gguf').write_bytes(b'synthetic installed sentinel, not valid model weights')
(home / '.import-not-a-uuid.gguf').write_bytes(b'lookalike')
(home / 'unrelated.txt').write_bytes(b'unrelated')
(home / '.import-62334455-6677-4889-AABB-CCDDEEFF0011.gguf').symlink_to('unrelated.txt')
(home / '.import-72334455-6677-4889-AABB-CCDDEEFF0011.gguf').mkdir()
PY
xcrun simctl launch "$udid" "$bundle"
for ((i=0; i<30; i++)); do
  if [[ ! -e "$home/$stage" && ! -L "$home/$stage" ]]; then break; fi
  sleep 1
done
python3 - "$home" "$stage" <<'PY'
from pathlib import Path
import sys
home, stage = Path(sys.argv[1]), sys.argv[2]
assert not (home / stage).exists() and not (home / stage).is_symlink(), 'canonical interrupted import remained after launch'
for name, expected in {
    'OfflineModel.gguf': b'synthetic installed sentinel, not valid model weights',
    '.import-not-a-uuid.gguf': b'lookalike',
    'unrelated.txt': b'unrelated',
}.items():
    path = home / name
    assert not path.is_symlink() and path.read_bytes() == expected, f'changed preserved fixture: {name}'
link = home / '.import-62334455-6677-4889-AABB-CCDDEEFF0011.gguf'
assert link.is_symlink() and str(link.readlink()) == 'unrelated.txt', 'deleted or changed stage-shaped symlink'
folder = home / '.import-72334455-6677-4889-AABB-CCDDEEFF0011.gguf'
assert folder.is_dir() and not folder.is_symlink(), 'deleted or changed stage-shaped directory'
print('PASS: explicit cold launch removed only the synthetic interrupted model import')
PY
