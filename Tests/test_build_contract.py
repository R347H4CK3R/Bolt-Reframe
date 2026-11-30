import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

class BuildContract(unittest.TestCase):
    def test_native_compile_has_no_model_requirement(self):
        build = (ROOT / "scripts/build-ipa.sh").read_text()
        self.assertIn('--compile-only', build)
        self.assertNotIn('vendor/BundledModel.gguf', (ROOT / 'project.yml').read_text())
        self.assertLess(build.index('xcodebuild -project'),build.index('./scripts/prepare-bundled-model.sh'))
        self.assertLess(build.index('compile-only" ]]'),build.index('./scripts/prepare-bundled-model.sh'))

    def test_full_archive_still_has_exact_model(self):
        build = (ROOT / "scripts/build-ipa.sh").read_text()
        self.assertIn('ln "$model" "$mv_app/BundledModel.gguf"',build)
        self.assertIn('verify-bundled-model.py --ipa "$out"',build)
        self.assertIn('zip -q0',build)

if __name__ == '__main__':
    unittest.main()
