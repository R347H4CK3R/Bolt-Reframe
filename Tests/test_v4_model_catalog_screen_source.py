from pathlib import Path
import unittest


class ModelCatalogScreenSource(unittest.TestCase):
    def test_screen_only_accepts_reviewed_injected_metadata(self):
        path = Path(__file__).parents[1] / "Sources/BoltV4ModelCatalogScreen.swift"
        self.assertTrue(path.is_file(), "missing detached model catalog screen")
        body = path.read_text()
        self.assertIn("loadReviewedCatalog(bundledData)", body)
        self.assertIn("let catalog: BoltV4CatalogPresentation", body)
        self.assertIn(".searchable(text:", body)
        self.assertIn("Nothing is downloaded from this screen.", body)
        self.assertIn("exact file", body)
        self.assertIn("Device inference is not verified here.", body)
        self.assertNotRegex(body, r"\b(?:URLSession|URLRequest|openURL|ShareLink|Link|AsyncImage|Button|onAppear|task)\b")


if __name__ == "__main__":
    unittest.main()
