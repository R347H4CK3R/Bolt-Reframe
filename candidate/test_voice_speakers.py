import unittest
from voice_speakers import solo_samples

class SoloSamplesTests(unittest.TestCase):
    def test_three_speakers_and_overlap_is_excluded(self):
        actual = solo_samples([
            ("A", 0, 6000), ("B", 5000, 11000), ("C", 12000, 16000),
            ("A", 17000, 20000), ("B", 18500, 21000),
        ], 22000)
        self.assertEqual(actual, {
            "A": [(0, 5000), (17000, 18500)], "B": [(6000, 11000), (20000, 21000)], "C": [(12000,16000)],
        })

    def test_same_speaker_merges_and_all_overlap_is_not_exportable(self):
        actual = solo_samples([("A",0,2500),("A",1000,3000),("B",3000,4500),("C",3000,4500)],4500)
        self.assertEqual(actual, {"A":[(0,3000)], "B":[], "C":[]})

    def test_invalid_timestamp_fails_closed(self):
        with self.assertRaises(ValueError):
            solo_samples([("Speaker 1", 1000, 9000)],4500)
