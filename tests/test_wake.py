import unittest
import numpy as np
from tests.audio import blocks, speech
from wake import Detector, model_dir


class WakeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.model = model_dir()
        cls.default = Detector(cls.model, "Hey Codex")

    def detect(self, detector, text, voice="Samantha"):
        detector.reset()
        return [event for b in blocks(speech(text, voice, 165)) if (event := detector.feed(b))]

    def test_default_voices(self):
        for voice in ["Samantha", "Daniel", "Eddy (English (US))", "Karen", "Flo (English (US))"]:
            with self.subTest(voice=voice):
                self.assertEqual(self.detect(self.default, "Hey Codex", voice), ["wake"])

    def test_mandarin_pronunciations(self):
        for text in ["嘿，扣戴克斯", "嘿，扣德克斯", "嘿，扣迪克斯"]:
            with self.subTest(text=text):
                self.assertEqual(self.detect(self.default, text, "Tingting"), ["wake"])
        custom = Detector(self.model, "你好小云")
        self.assertEqual(self.detect(custom, "嘿，扣戴克斯", "Tingting"), [])

    def test_english_with_steady_background_noise(self):
        for text, expected in [("Hey Codex", ["wake"]), ("Hey Code", [])]:
            with self.subTest(text=text):
                speech_pcm = np.frombuffer(speech(text, "Samantha", 165), "<i2")
                noise = np.random.default_rng(42).normal(0, 350, len(speech_pcm))
                pcm = np.clip(speech_pcm + noise, -32768, 32767).astype("<i2").tobytes()
                self.default.reset()
                self.assertEqual([k for b in blocks(pcm) if (k := self.default.feed(b))], expected)

    def test_no_near_misses(self):
        for text in ["Hey Code", "Hey Siri", "Codex", "Hey Cortex", "Hey Claude", "Hey Cody", "Hey Kodak"]:
            with self.subTest(text=text):
                self.assertEqual(self.detect(self.default, text), [])

    def test_chinese(self):
        custom = Detector(self.model, "你好小云")
        self.assertEqual(self.detect(custom, "你好小云", "Tingting"), ["wake"])
        self.assertEqual(self.detect(custom, "Hey Codex"), [])
        self.assertEqual(self.detect(custom, "挂断通话", "Tingting"), ["end"])
        self.assertEqual(self.detect(self.default, "现在任务做到哪一步了", "Tingting"), [])

    def test_invalid_name(self):
        for name in ["", "@wake", "挂断通话", "!!!", "zzzznotaword"]:
            with self.subTest(name=name), self.assertRaises(ValueError):
                Detector(self.model, name)
