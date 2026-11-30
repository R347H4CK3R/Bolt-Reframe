import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

class BuildContract(unittest.TestCase):
    def test_native_compile_has_no_model_requirement(self):
        build = (ROOT / "scripts/build-ipa.sh").read_text()
        self.assertIn('--compile-only', build)
        self.assertNotIn('vendor/BoltCore.gguf', (ROOT / 'project.yml').read_text())
        self.assertLess(build.index('xcodebuild -project'),build.index('./scripts/prepare-bundled-model.sh'))
        self.assertLess(build.index('compile-only" ]]'),build.index('./scripts/prepare-bundled-model.sh'))

    def test_model_resource_name_and_legacy_import_compatibility(self):
        name = 'BoltCore.gguf'
        store = (ROOT / 'Sources/Storage.swift').read_text()
        self.assertIn('OfflineModel.gguf', store)
        self.assertIn('forResource:"BundledModel"', store)
        self.assertLess(store.index('forResource:"BoltCore"'),store.index('forResource:"BundledModel"'))
        for f in ('scripts/prepare-bundled-model.sh','scripts/build-ipa.sh','scripts/verify-bundled-model.py','.github/workflows/model-present-verification.yml','MODEL-PACK.md'):
            self.assertIn(name,(ROOT / f).read_text(),f)

    def test_full_archive_still_has_exact_model(self):
        build = (ROOT / "scripts/build-ipa.sh").read_text()
        self.assertIn('ln "$model" "$mv_app/BoltCore.gguf"',build)
        self.assertIn('verify-bundled-model.py --ipa "$out"',build)
        self.assertIn('zip -q0',build)
        verifier = (ROOT / 'scripts/verify-bundled-model.py').read_text()
        self.assertIn('a.ipa.stat().st_size >= 3_000_000_000',verifier)

if __name__ == '__main__':
    unittest.main()
