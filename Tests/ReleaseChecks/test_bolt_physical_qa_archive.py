"""Synthetic metadata, Mach-O headers and ZIPs only; no native build."""
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import subprocess
import sys
import tempfile
import zipfile

root = Path(__file__).resolve().parents[2]
script = root / 'scripts/package-bolt-v4-physical-qa.py'
assert script.is_file(), 'detached QA archive validator missing'
base = '8a58879ca8ad2200bb41f13abccb172c902642b7'
overlay = '8c7b269b33f385064f8680929230e6dd215aab22cd6f1dbad3c2b8e1ac9749cf'

def digest(data):
    return hashlib.sha256(data).hexdigest()

def macho(platform=2, kind=2, signed=False, cpu=0x0100000c):
    commands = struct.pack('<6I', 0x32, 24, platform, 26 << 16, 26 << 16, 0)
    if signed:
        commands += struct.pack('<4I', 0x1d, 16, 0, 0)
    return struct.pack('<8I', 0xfeedfacf, cpu, 0, kind, 1 + signed, len(commands), 0, 0) + commands

with tempfile.TemporaryDirectory() as td:
    root = Path(td)
    app = root / 'Bolt.app'
    dylib = app / 'Frameworks/llama.framework/llama'
    dylib.parent.mkdir(parents=True)
    dylib.write_bytes(macho(kind=6))
    for file in ('onekit-tools.json', 'packing-plan.json', 'Qwen-APACHE-2.0.txt', 'model-tool-fixtures.json'):
        (app / file).write_text('synthetic')
    info = dict(CFBundleIdentifier='com.nickel.bolt-v4-physical-qa', CFBundleDisplayName='Bolt v4 QA',
                CFBundleExecutable='Bolt', CFBundlePackageType='APPL', CFBundleVersion='20',
                CFBundleShortVersionString='4.0.0', MinimumOSVersion='26.0',
                CFBundleSupportedPlatforms=['iPhoneOS'], DTPlatformName='iphoneos')
    receipt = root / 'trusted-build.json'
    out = root / 'out'
    def inputs(binary=None, metadata=None):
        binary = macho() if binary is None else binary
        metadata = plistlib.dumps(info if metadata is None else metadata)
        (app / 'Bolt').write_bytes(binary)
        (app / 'Info.plist').write_bytes(metadata)
        receipt.write_text(json.dumps(dict(base=base, overlaySHA256=overlay, boltSHA256=digest(binary),
                                           infoPlistSHA256=digest(metadata))))
    def invoke(ok):
        p = subprocess.run([sys.executable, str(script), str(app), str(receipt), str(out)],
                           capture_output=True, text=True)
        assert (p.returncode == 0) == ok, p.stderr
    for m in (macho(platform=7), macho(signed=True), macho(kind=6), macho(cpu=0x01000007), macho()[:-1]):
        inputs(binary=m); invoke(False); assert not out.exists()
    for key, val in [('CFBundleIdentifier','com.nickel.boltreframe'), ('CFBundleDisplayName','Bolt v4'),
                     ('CFBundleURLTypes',[]), ('UIBackgroundModes',['fetch']),
                     ('BGTaskSchedulerPermittedIdentifiers',[]), ('keychain-access-groups',[]),
                     ('com.apple.security.application-groups',[])]:
        inputs(metadata=dict(info, **{key:val})); invoke(False); assert not out.exists()
    inputs()
    (app / 'Bolt').write_bytes(macho() + b'different')
    invoke(False); assert not out.exists()
    inputs()
    for name in ('BoltCore.gguf', 'embedded.mobileprovision', 'Embedded.entitlements', 'Model.safetensors'):
        path = app / name
        path.write_bytes(b'test'); invoke(False); assert not out.exists()
        path.unlink()
    link = app / 'Link'; link.symlink_to(app / 'Bolt')
    invoke(False); assert not out.exists(); link.unlink()
    invoke(True)
    archive = out / 'Bolt-v4-Physical-QA.ipa'
    checksum = (out / 'Bolt-v4-Physical-QA.ipa.sha256').read_text().split()
    assert checksum == [digest(archive.read_bytes()), archive.name]
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None and z.read('Payload/Bolt.app/Bolt') == macho()
    invoke(False)
print('PASS synthetic device/SIM/signature, identity/share rejection, archive CRC/hash and no-clobber')
