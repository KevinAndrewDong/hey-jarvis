"""Check the installed worker with synthetic input, without audio devices or a network call."""
import subprocess
import sys
from tests.audio import speech, blocks


def main():
    audio = b"".join(b"".join(blocks(speech(name, voice, 165))) + bytes(16000)
                     for name, voice in [("Hey Siri", "Samantha"), ("Hey Dot", "Samantha"),
                                         ("Hey Codex", "Samantha"), ("Hey Jarvis", "Samantha"),
                                         ("挂断通话", "Tingting")])
    check(audio, ["ready", "listening", "wake", "end"])


def check(audio, expected):
    events = subprocess.run([sys.argv[1], "--check-pcm"], input=audio, capture_output=True,
                            check=True, timeout=90).stdout.decode().splitlines()
    if events != expected:
        raise RuntimeError(f"Expected {expected}, received {events}")
    print("PASS packaged worker", events)


if __name__ == "__main__":
    main()
