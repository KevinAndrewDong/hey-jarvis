import unittest
from native_listener import Listener, DEFAULT_NAME
from tests.audio import blocks, speech, noisy_dual


class NativeTest(unittest.TestCase):
    def detect(self, listener, text, voice="Samantha"):
        listener.detector.reset()
        return [event for block in blocks(speech(text, voice, 165))
                if (event := listener.feed(block))]

    def test_default_name(self):
        self.assertEqual(DEFAULT_NAME, "Hey Jarvis")
        detector = Listener()
        for phrase, voice in [("Hey Jarvis", "Samantha"), ("Hey Jarvis", "Daniel"), ("Hey Jarvis", "Karen")]:
            with self.subTest(voice=voice):
                self.assertEqual(self.detect(detector, phrase, voice), ["wake"])
        for phrase in ("Jarvis", "Hey Dot", "Hey Codex", "Hey Siri", "Hey dog", "Hey"):
            with self.subTest(phrase=phrase):
                self.assertEqual(self.detect(detector, phrase), [])
        self.assertEqual(self.detect(detector, "挂断通话", "Tingting"), ["end"])

    def test_override(self):
        detector = Listener("你好小云")
        self.assertEqual(self.detect(detector, "你好小云", "Tingting"), ["wake"])
        self.assertEqual(self.detect(detector, "Hey Jarvis"), [])

    def test_dual_route(self):
        listener = Listener("Hey Dot", "Hey Codex")
        for phrase, voice, route in [("Hey Dot", "Samantha", "wake"),
                                     ("Hey Codex", "Samantha", "codex"),
                                     ("嘿扣戴克斯", "Tingting", "codex"),
                                     ("挂断通话", "Tingting", "end")]:
            with self.subTest(phrase=phrase):
                self.assertEqual(self.detect(listener, phrase, voice), [route])
        for phrase in ("Hey dog", "Hey Siri", "Hey Code", "Hey"):
            with self.subTest(phrase=phrase):
                self.assertEqual(self.detect(listener, phrase), [])
        with self.assertRaises(ValueError):
            Listener("Hey Dot", "hey dot")

    def test_continuous_dual_route_with_background_noise(self):
        listener = Listener("Hey Dot", "Hey Codex")
        pcm = noisy_dual()
        self.assertEqual([e for b in blocks(pcm) if (e := listener.feed(b))], ["wake", "codex"])
