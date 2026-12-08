"""Local keyword detection for 16 kHz signed mono PCM."""
from collections import deque
import re
from statistics import median
import tempfile

import numpy as np
import sherpa_onnx
from pypinyin import Style, lazy_pinyin

from model_files import WEIGHTS, model_dir

DEFAULT = "Hey Jarvis"
CODEX = "Hey Codex"
END = "挂断通话"
CODEX_READINGS = ("嘿扣戴克斯", "嘿扣德克斯", "嘿扣迪克斯")


def is_codex(phrase):
    return " ".join(phrase.casefold().split()) == CODEX.casefold()


def phones(root, phrase):
    phrase = " ".join(phrase.strip().split())
    if not phrase or phrase.replace(" ", "") == END or len(phrase) > 60:
        raise ValueError("请使用与挂断词不同的中英文短语")
    if not re.fullmatch(r"[a-zA-Z '\u4e00-\u9fff]+", phrase):
        raise ValueError("唤醒词支持中文和英文单词")
    words = re.findall(r"[a-zA-Z']+|[\u4e00-\u9fff]+", phrase.upper())
    lexicon = {"HEY": "HH EY1", "CODEX": "K OW1 D EH0 K S"}
    missing = {word for word in words if word.isascii()} - lexicon.keys()
    if missing:
        with (root / "en.phone").open() as file:
            for line in file:
                word, _, pronunciation = line.strip().partition(" ")
                if word in missing:
                    lexicon[word] = pronunciation
                    missing.remove(word)
                    if not missing:
                        break
    if missing:
        raise ValueError("词典缺少英文读音 " + ", ".join(sorted(missing)))
    result = []
    for word in words:
        if word.isascii():
            result.extend(lexicon[word].split())
        else:
            for syllable in lazy_pinyin(word, style=Style.TONE, strict=False):
                result.extend(re.sub(r"^(zh|ch|sh|[bpmfdtnlgkhjqxrzcsyw])", r"\1 ", syllable).split())
    allowed = {line.split()[0] for line in (root / "tokens.txt").read_text().splitlines() if line.strip()}
    if not result or set(result) - allowed:
        raise ValueError(f"模型不支持这个短语的部分发音，请换一个唤醒词「{phrase}」")
    return " ".join(result)


class Detector:
    def __init__(self, root, phrase=DEFAULT, secondary=None):
        entries = {}
        self.use_onset = False
        self.extra_onset_label = None
        for label, name in (("wake", phrase), ("codex", secondary)):
            if name is None:
                continue
            readings = [name]
            if is_codex(name):
                readings.extend(CODEX_READINGS)
                self.use_onset = True
                if secondary is not None:
                    self.extra_onset_label = label
            for reading in readings:
                pronunciation = phones(root, reading)
                if entries.setdefault(pronunciation, label) != label:
                    raise ValueError("两个唤醒词的发音相同")
        keywords = "".join(f"{sound} @{label}\n" for sound, label in entries.items())
        keywords += "g uà d uàn t ōng h uà @end\n"
        with tempfile.NamedTemporaryFile("w", encoding="utf-8") as file:
            file.write(keywords)
            file.flush()
            self.engine = sherpa_onnx.KeywordSpotter(
                **{key: str(root / name) for key, name in WEIGHTS.items()},
                keywords_file=file.name, num_threads=1, keywords_score=2.0,
                keywords_threshold=0.15,
            )
        self.reset()

    def reset(self):
        self.stream = self.engine.create_stream()
        self.levels = deque(maxlen=25)
        self.preroll = deque(maxlen=6 if self.extra_onset_label else 5)
        self.onsets = []
        self.remaining = 0

    def decode(self, stream, samples):
        stream.accept_waveform(16000, samples)
        while self.engine.is_ready(stream):
            self.engine.decode_stream(stream)
            match = self.engine.get_result(stream)
            if match:
                return match

    def from_onset(self, samples):
        # Give speech rising above a steady noise floor a fresh decoder context.
        # The normal continuous stream remains active for quiet or gradual starts.
        level = float(np.sqrt(np.mean(samples ** 2)))
        if not self.onsets and len(self.levels) >= 10:
            floor = median(self.levels)
            if floor > 2 / 32768 and level > max(40 / 32768, 2.25 * floor):
                # The second alignment helps Codex in noise. Accept only
                # that label from it, since resetting 20 ms early for Dot
                # can change the alignment of the next command.
                history = list(self.preroll)
                for length in ((5, 6) if self.extra_onset_label else (5,)):
                    stream = self.engine.create_stream()
                    stream.accept_waveform(16000, np.zeros(4800, dtype=np.float32))
                    stream.accept_waveform(16000, np.concatenate(history[-length:]))
                    self.onsets.append(stream)
                self.remaining = 16000 * 3
        self.levels.append(level)
        self.preroll.append(samples)
        if self.onsets:
            for index, stream in enumerate(self.onsets):
                result = self.decode(stream, samples)
                if result in ("wake", "codex") and (index == 0 or result == self.extra_onset_label):
                    return result
            self.remaining -= len(samples)
            if self.remaining <= 0:
                self.onsets.clear()

    def feed(self, pcm):
        samples = np.frombuffer(pcm, dtype="<i2").astype(np.float32) / 32768.0
        match = self.decode(self.stream, samples)
        if not match and self.use_onset:
            match = self.from_onset(samples)
        if match:
            self.reset()
            return match
