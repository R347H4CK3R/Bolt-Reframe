from pathlib import Path
root=Path(__file__).resolve().parents[2]
store=(root/'Sources/BoltSpaceFileStore.swift').read_text()
assert 'recoverInterruptedImports' in store, 'Space currently leaves interrupted hidden staging copies in the private folder'
assert 'NSLock()' in store and 'uuid.uuidString == suffix' in store
assert 'isRegularFile == true' in store and 'isSymbolicLink == false' in store
for ext in ('docx','pptx','xlsx','pages','numbers','key'):
    assert '"'+ext+'"' in store
view=(root/'Sources/BoltSpaceScreen.swift').read_text()
assert 'BoltReadOnlyOfficePreview(' in view and 'QLPreviewController.canPreview' in view
delegate=(root/'Sources/BoltReadOnlyOfficePreview.swift').read_text()
assert 'editingModeFor' in delegate and '-> QLPreviewItemEditingMode { .disabled }' in delegate
assert 'shouldOpen url: URL' in delegate and '-> Bool { false }' in delegate
assert 'URLSession' not in delegate and 'UIApplication' not in delegate
print('PASS exact abandoned-file recovery guard, Office/iWork allowlist, and read-only local Quick Look delegate wiring')
