import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from bolt_local_apps import LocalApps

class LocalAppsTests(unittest.TestCase):
    def fixture(self, root, name="Editor.exe", **overrides):
        path = root / name
        path.write_bytes(b"synthetic executable bytes; do not run")
        return dict(id="editor", title="Editor", path=str(path),
                    sha256=hashlib.sha256(path.read_bytes()).hexdigest(), **overrides)

    def test_only_opaque_id_and_pin_tamper(self):
        with tempfile.TemporaryDirectory() as t:
            root = Path(t)
            record = self.fixture(root)
            apps = LocalApps.load(json.dumps([record]))
            self.assertEqual(apps.get_path("editor").name, "Editor.exe")
            with self.assertRaises(KeyError): apps.get_path(record["path"])
            Path(record["path"]).write_bytes(b"replacement")
            with self.assertRaises(ValueError): apps.get_path("editor")

    def test_shell_and_extra_arguments_rejected(self):
        with tempfile.TemporaryDirectory() as t:
            root = Path(t)
            with self.assertRaises(ValueError):
                LocalApps.load(json.dumps([self.fixture(root, "powershell.exe")]))
            with self.assertRaises(ValueError):
                LocalApps.load(json.dumps([self.fixture(root, arguments=["--run", "script"])]))
