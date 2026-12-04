from pathlib import Path
r=Path(__file__).resolve().parents[1]
assert (r/'project.yml').exists(), 'FLASH does not yet have a native app project'
p=(r/'project.yml').read_text()
a=(r/'Sources/FlashApp.swift').read_text()
s=(r/'Sources/FlashWorkspaceStore.swift').read_text()
assert 'PRODUCT_BUNDLE_IDENTIFIER: com.nickel.flash' in p and 'iOS: "26.0"' in p
assert '@main' in a and 'Workspace' in a and 'store.save(' in a
assert 'workspace-v1.json' in s and '.atomic' in s and 'com.nickel.flash' in s
assert 'boltreframe' not in a+s and 'URLSession' not in a+s
assert 'runtime.status' in a and 'FlashRuntimeCapability' in a
assert 'FileProtection' in s or 'completeFileProtection' in s
print('PASS independent FLASH app/workspace wiring')
