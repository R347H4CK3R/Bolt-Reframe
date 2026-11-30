import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from voice_export import export_voice

class VoiceExportTests(unittest.TestCase):
    def test_refuses_missing_permission_before_launch(self):
        with patch("voice_export.subprocess.run") as run:
            with self.assertRaises(PermissionError):
                export_voice(Path("pocket-tts"), Path("sample.wav"), Path("voice.safetensors"), authorized=False)
            run.assert_not_called()

    def test_export_requires_engine_roundtrip_and_keeps_no_original_audio(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            engine, source, target = (base / s for s in ["pocket-tts", "sample.wav", "voice.safetensors"])
            engine.touch()
            source.write_bytes(b"RIFF" + bytes(100))
            header = b'{"voice":{"dtype":"F32","shape":[1],"data_offsets":[0,4]}}'
            def fake_cli(args, **options):
                self.assertNotIn("shell", options)
                if args[1] == "export-voice":
                    Path(args[3]).write_bytes(len(header).to_bytes(8, "little") + header + bytes(4))
                else:
                    self.assertEqual(args[1], "generate")
                    import wave
                    with wave.open(args[args.index("--output-path") + 1], "wb") as wav:
                        wav.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
                        wav.writeframes(b"\x01\x00"*4000)
            with patch("voice_export.subprocess.run", side_effect=fake_cli) as run:
                export_voice(engine, source, target, authorized=True)
                self.assertEqual(run.call_count, 2)
            self.assertTrue(target.is_file())
            self.assertEqual(sorted(x.name for x in base.iterdir()), ["pocket-tts", "sample.wav", "voice.safetensors"])
            with self.assertRaises(FileExistsError):
                export_voice(engine, source, target, authorized=True)

if __name__ == "__main__":
    unittest.main()
