"""Prototype local Pocket TTS export. Requires independently installed engines."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import wave

LANGUAGE = "english_2026-10"
MAX_SOURCE = 100_000_000
MAX_EMBEDDING = 128_000_000

def _file(path, description):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"Choose a local {description} file.")
    return path.resolve(strict=True)

def _valid_embedding(path):
    size = path.stat().st_size
    if not 16 < size <= MAX_EMBEDDING:
        raise ValueError("Invalid voice embedding file size.")
    with path.open("rb") as stream:
        count = int.from_bytes(stream.read(8), "little")
        if not 2 <= count <= min(size - 9, 1_000_000):
            raise ValueError("Invalid voice embedding header.")
        items = json.loads(stream.read(count))
    if not isinstance(items, dict):
        raise ValueError("Invalid voice embedding header.")
    tensors = [v for k, v in items.items() if k != "__metadata__"]
    if not tensors:
        raise ValueError("Voice embedding contains no tensors.")
    for tensor in tensors:
        offsets = tensor.get("data_offsets") if isinstance(tensor, dict) else None
        if not isinstance(offsets, list) or len(offsets) != 2 or not all(type(n) is int for n in offsets):
            raise ValueError("Invalid voice tensor offsets.")
        if not 0 <= offsets[0] <= offsets[1] <= size - 8 - count:
            raise ValueError("Voice tensor points outside the file.")

def _check_audio(path):
    with wave.open(str(path), "rb") as wav:
        if wav.getnchannels() != 1 or wav.getsampwidth() != 2:
            raise ValueError("Expected mono 16-bit PCM audio.")
        if wav.getnframes() < wav.getframerate() // 4:
            raise ValueError("The audio is too short.")
        samples = wav.readframes(min(wav.getnframes(), wav.getframerate() * 30))
    if not any(samples):
        raise ValueError("The audio is silent.")

def export_voice(engine, source, target, *, authorized, ffmpeg=None):
    if not authorized:
        raise PermissionError("Confirm you own the voice or have the speaker's permission.")
    engine = _file(engine, "Pocket TTS executable")
    source = _file(source, "audio or video")
    if not 0 < source.stat().st_size <= MAX_SOURCE:
        raise ValueError("Choose a media file under 100 MB.")
    if target.suffix.lower() != ".safetensors":
        raise ValueError("Use a .safetensors destination filename.")
    if target.exists() or target.is_symlink():
        raise FileExistsError(target)
    target = target.parent.resolve(strict=True) / target.name
    env = dict(os.environ, HF_HUB_OFFLINE="1")
    with tempfile.TemporaryDirectory(prefix=".bolt-voice-", dir=target.parent) as scratch:
        stage = Path(scratch)
        if ffmpeg is not None:
            decoder = _file(ffmpeg, "FFmpeg executable")
            clip = stage / "audio.wav"
            subprocess.run([str(decoder), "-nostdin", "-v", "error", "-protocol_whitelist", "file",
                            "-i", str(source), "-map", "0:a:0", "-vn", "-t", "30",
                            "-ac", "1", "-ar", "24000", "-c:a", "pcm_s16le", str(clip)],
                           check=True, timeout=60, env=env)
            _check_audio(clip)
        elif source.suffix.lower() == ".wav":
            clip = source
        else:
            raise ValueError("Select FFmpeg to decode this audio or video format.")
        embedding, preview = stage / "voice.safetensors", stage / "check.wav"
        subprocess.run([str(engine), "export-voice", str(clip), str(embedding),
                        "--language", LANGUAGE], check=True, timeout=180, env=env)
        _valid_embedding(embedding)
        subprocess.run([str(engine), "generate", "--language", LANGUAGE, "--voice", str(embedding),
                        "--text", "This is a generated voice compatibility check.",
                        "--output-path", str(preview)], check=True, timeout=180, env=env)
        _check_audio(preview)
        os.link(embedding, target)  # Publish atomically without overwriting an existing destination.
    return target

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, required=True)
    parser.add_argument("--ffmpeg", type=Path)
    parser.add_argument("--authorized", action="store_true")
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    args = parser.parse_args()
    try:
        print(export_voice(args.engine, args.source, args.target, authorized=args.authorized, ffmpeg=args.ffmpeg))
    except (OSError, ValueError, wave.Error, subprocess.SubprocessError) as error:
        parser.exit(1, f"Voice export failed: {error}\n")

if __name__ == "__main__":
    main()
