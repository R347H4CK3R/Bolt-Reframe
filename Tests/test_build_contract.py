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

    def test_v4_platform_metadata_is_checked_in_both_packaging_paths(self):
        spec = (ROOT / "project.yml").read_text()
        build = (ROOT / "scripts/build-ipa.sh").read_text()
        archive = (ROOT / "scripts/package-model-free-public-qa.sh").read_text()
        for line in ('iOS: "26.0"', 'CFBundleDisplayName: Bolt v4',
                     'MARKETING_VERSION: "4.0.0"', 'CURRENT_PROJECT_VERSION: "20"',
                     'PRODUCT_BUNDLE_IDENTIFIER: com.nickel.boltreframe'):
            self.assertIn(line, spec)
        self.assertRegex(build, r"check_value minimum-ios .*MinimumOSVersion.* 26[.]0")
        self.assertIn("'com.nickel.boltreframe','4.0.0','20','26.0'", archive)
        self.assertIn("info['MinimumOSVersion']", archive)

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

def test_native_release_version_contract():
    import re
    from pathlib import Path

    root = Path(__file__).resolve().parents[1]
    spec = (root / "project.yml").read_text(encoding="utf-8")
    build = (root / "scripts/build-ipa.sh").read_text(encoding="utf-8")
    for key, label in (("MARKETING_VERSION", "version"), ("CURRENT_PROJECT_VERSION", "build")):
        version = re.findall(r'^\s*'+key+r':\s*"([^"]+)"\s*$', spec, flags=re.MULTILINE)
        assert len(version) == 1, (key, version)
        actual = re.findall(r'^check_value '+label+r' .*\s+(\S+)\s*$', build, flags=re.MULTILINE)
        assert actual == version, (key, version, actual)

test_native_release_version_contract()

if __name__ == '__main__':
    unittest.main()
