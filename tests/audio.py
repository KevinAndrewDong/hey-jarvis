"""Synthesize reproducible local 16 kHz input. No microphone access."""
import subprocess
import tempfile
import wave
from functools import lru_cache
from pathlib import Path


@lru_cache(maxsize=64)
def speech(text, voice="Tingting", speed=195):
    with tempfile.TemporaryDirectory() as directory:
        wav = Path(directory) / "input.wav"
        subprocess.run(["say", "-v", voice, "-r", str(speed), "--file-format=WAVE",
                        "--data-format=LEI16@16000", "-o", str(wav), text], check=True, timeout=20)
        with wave.open(str(wav), "rb") as file:
            assert (file.getframerate(), file.getnchannels(), file.getsampwidth()) == (16000, 1, 2)
            return bytes(9600) + file.readframes(file.getnframes()) + bytes(25600)


def blocks(data):
    for offset in range(0, len(data), 640):
        yield data[offset:offset + 640].ljust(640, b"\0")


def noisy_dual():
    import numpy as np
    rng = np.random.default_rng(42)

    def noise(seconds):
        return rng.normal(0, 300, 16000 * seconds).astype("<i2").tobytes()

    def clip(name):
        pcm = np.frombuffer(b"".join(blocks(speech(name, "Samantha", 165))), "<i2")
        noisy = np.clip(pcm + rng.normal(0, 300, len(pcm)), -32768, 32767)
        return noisy.astype("<i2").tobytes()

    return noise(6) + clip("Hey Dot") + noise(5) + clip("Hey Codex") + noise(3)
