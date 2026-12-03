from pathlib import Path
import hashlib
R=Path(__file__).resolve().parents[1]
view=(R/"Sources/BoltToolFinder.swift").read_text()
assert 'Import verified pack from Files' in view, "No Offline install entry point"
method=view.split('private func importPack(_',1)[1].split('private func installVerifiedPack',1)[0]
assert '.startAccessingSecurityScopedResource()' in method and '.stopAccessingSecurityScopedResource()' in method
assert 'isSymbolicLink != true' in method and 'maximumPackBytes + 1' in method
assert 'try installVerifiedPack(bytes)' in method and 'network.' not in method
writer=view.split('private func installVerifiedPack',1)[1].split('private func getPack',1)[0]
assert writer.index('verifyPack(bytes, source: Self.packSource)') < writer.index('bytes.write(')
assert '.atomic' in writer
fixture=(R/'ModelPack/quick-text-tools.json').read_bytes()
assert hashlib.sha256(fixture).hexdigest() in view
print("PASS: offline file import bounds and routes to the same pinned verifier before atomic install.")
