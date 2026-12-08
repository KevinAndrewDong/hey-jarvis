"""On-device keyword worker. stdout carries control messages only."""
import sys
from pathlib import Path

from wake import Detector, model_dir

DEFAULT_NAME = "Hey Jarvis"


class Listener:
    def __init__(self, phrase=DEFAULT_NAME, codex=None):
        bundled = Path(__file__).resolve().parent / "model"
        self.detector = Detector(bundled if bundled.is_dir() else model_dir(), phrase, codex)

    def feed(self, block):
        return self.detector.feed(block)


def run():
    try:
        listener = Listener(*sys.argv[1:])
    except ValueError:
        print("invalid", flush=True)
        return
    print("ready", flush=True)
    listening = False
    while len(block := sys.stdin.buffer.read(640)) == 640:
        if not listening:
            print("listening", flush=True)
            listening = True
        event = listener.feed(block)
        if event:
            print(event, flush=True)


if __name__ == "__main__":
    run()
