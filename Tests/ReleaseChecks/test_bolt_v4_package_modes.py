"""Synthetic packaging contract; does not compile, sign, install, or publish."""
from pathlib import Path
import hashlib
import os
import plistlib
import shutil
import subprocess
import tempfile
import zipfile

root = Path(__file__).resolve().parents[2]
build = (root / 'scripts/build-ipa.sh').read_text()
assert '[[ "$mode" == "--model-free" ]]' in build, 'model-free build lane is missing'
only = build.index('[[ "$mode" == "--compile-only" ]]')
small = build.index('[[ "$mode" == "--model-free" ]]')
assert only < small < build.index('./scripts/prepare-bundled-model.sh')
assert './scripts/package-model-free-public-qa.sh --candidate' in build[small:build.index('./scripts/prepare-bundled-model.sh')]
assert 'verify-bundled-model.py --ipa' in build and 'build/Bolt-Bundled-unsigned.ipa' in build
with tempfile.TemporaryDirectory(prefix='bolt-package-fixture-') as tmp:
    work = Path(tmp)
    (work / 'scripts').mkdir()
    script = shutil.copy2(root / 'scripts/package-model-free-public-qa.sh', work / 'scripts')
    tools = work / 'mock-bin'
    tools.mkdir()
    lipo = tools / 'lipo'
    lipo.write_text('#!/bin/sh\nprintf "%s\\n" "${BOLT_FAKE_ARCH:-arm64}"\n')
    lipo.chmod(0o755)
    env = dict(os.environ, PATH=str(tools) + os.pathsep + os.environ['PATH'])
    app = work / 'build/derived/Build/Products/Release-iphoneos/Bolt.app'
    dylib = app / 'Frameworks/llama.framework/llama'
    dylib.parent.mkdir(parents=True)
    dylib.write_bytes(b'synthetic framework')
    (app / 'Bolt').write_bytes(b'synthetic executable, not an ARM64 binary')
    metadata = {
        'CFBundleIdentifier':'com.nickel.boltreframe', 'CFBundleShortVersionString':'4.0.0',
        'CFBundleVersion':'20', 'MinimumOSVersion':'26.0',
        'CFBundleDisplayName':'Bolt v4', 'CFBundleExecutable':'Bolt',
    }
    (app / 'Info.plist').write_bytes(plistlib.dumps(metadata))
    candidate = work / 'build/v4-model-free/Bolt-v4.ipa'
    qa = work / 'build/public-qa/Bolt-iPhone-unsigned-model-free-QA.ipa'

    def run(*args, ok=True, custom_env=None):
        p = subprocess.run(['bash', script, *args], cwd=work, env=custom_env or env,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        assert (p.returncode == 0) == ok, (args, p.returncode, p.stdout, p.stderr)
        return p

    def check(path):
        info = path.with_name(path.name + '.sha256').read_text().split()
        assert info == [hashlib.sha256(path.read_bytes()).hexdigest(), path.name]
        with zipfile.ZipFile(path) as f:
            assert f.testzip() is None
            assert plistlib.loads(f.read('Payload/Bolt.app/Info.plist')) == metadata
            assert f.read('Payload/Bolt.app/Bolt') == (app / 'Bolt').read_bytes()

    def absent():
        assert not candidate.exists() and not candidate.with_name(candidate.name + '.sha256').exists()

    run('--unknown', ok=False); absent()
    run('--candidate', ok=False, custom_env=dict(env, BOLT_FAKE_ARCH='x86_64')); absent()
    for forbidden in ('BoltCore.gguf', 'nested/OTHER.GGUF', 'embedded.mobileprovision', 'BoltImagePack/weights.dat'):
        file = app / forbidden
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(b'forbidden fixture')
        run('--candidate', ok=False, custom_env=dict(env, PYTHONOPTIMIZE='1'))
        absent()
        file.unlink()
        if file.parent != app:
            file.parent.rmdir()
    plist = app / 'Info.plist'
    for key, bad in [('CFBundleIdentifier', 'com.example.wrong'), ('CFBundleVersion','19'),
                     ('CFBundleShortVersionString','3.0.0'), ('MinimumOSVersion','18.0')]:
        plist.write_bytes(plistlib.dumps(dict(metadata, **{key: bad})))
        run('--candidate', ok=False); absent()
    plist.write_bytes(plistlib.dumps(metadata))
    run('--candidate'); check(candidate)
    saved = candidate.read_bytes()
    run('--candidate', ok=False); assert candidate.read_bytes() == saved
    assert not qa.exists()
    run(); check(qa)
print('PASS synthetic QA and candidate packaging, validation, digest and no-overwrite behavior')
