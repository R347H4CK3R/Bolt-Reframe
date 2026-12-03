#!/usr/bin/env python3
"""Source regression; native filesystem behavior is a separate gate."""
from pathlib import Path
import re
import sys
root = Path(sys.argv[1])
app = (root / "Sources/OneKitApp.swift").read_text()
app_def = app.split("private enum BoltAnswerOrigin")[0]
startup = re.search(r"(?ms)^    init\(\) \{\n(.*?)^    \}", app_def)
assert startup, "expected the Bolt app initializer"
for call in ("BoltTemporaryWorkspace.discardInterruptedTurns()", "Storage.recoverInterruptedModelImports()"):
    assert app_def.count(call) == 1 and call in startup.group(1), (
        f"{call} must run once in the app initializer, not on scene-phase transitions"
    )
assert "return BoltTemporaryWorkspace.newRoot()" in app, "temporary turn names and cleanup must use the same canonical root"
assert "guard temporarySession else { return nil }" in app
assert app.count("try? FileManager.default.removeItem(at: disposable)") == 2, "existing completed and cancelled turn cleanup must remain"
source = (root / "Sources/BoltTemporaryWorkspace.swift").read_text()
assert 'private static let prefix = "Bolt-Temporary-"' in source
assert "candidate.hasPrefix(prefix)" in source and "UUID(uuidString: suffix)" in source and "id.uuidString == suffix" in source
assert "manager.contentsOfDirectory(at: temporaryDirectory" in source
assert "try? manager.removeItem(at: child)" in source
print("PASS source contract: interrupted startup cleanup is scoped to canonical app-owned scratch roots")
