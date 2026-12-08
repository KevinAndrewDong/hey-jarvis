"""Fetch and verify the exact files used by the local keyword detector."""
import hashlib
from pathlib import Path
import shutil
import tarfile
import tempfile
import urllib.request

CACHE = Path.home() / "Library/Caches/hey-codex"
MODEL = "sherpa-onnx-kws-zipformer-zh-en-3M-2025-12-20"
URL = f"https://github.com/k2-fsa/sherpa-onnx/releases/download/kws-models/{MODEL}.tar.bz2"
SHA256 = "68447f4fbc67e70eee3a93961f36e81e98f47aef73ce7e7ca00885c6cd3616a6"
WEIGHTS = {
    "encoder": "encoder-epoch-13-avg-2-chunk-8-left-64.int8.onnx",
    "decoder": "decoder-epoch-13-avg-2-chunk-8-left-64.onnx",
    "joiner": "joiner-epoch-13-avg-2-chunk-8-left-64.int8.onnx",
    "tokens": "tokens.txt",
}

# SHA-256 of the five required members of the archive pinned above.
DIGESTS = {
    WEIGHTS["encoder"]: "2ca84d6bfe73e1ea3c9c49f600f7cad1c9ddd423c53c906b8bfe802444dd78d5",
    WEIGHTS["decoder"]: "63a22dd60f40fff082ac3e09afa507f6787da36df76ded2fbe145fa233e22c21",
    WEIGHTS["joiner"]: "190d4067b4cc20b72a42a1916e69d92052000fb7051a427ebb1bc72a69207dc1",
    WEIGHTS["tokens"]: "2d3f32311f9b692b964da3c90e830258d3e78e013cb0c992dbfb15cd5a1a71b0",
    "en.phone": "f7000ec3a90544c0c7c16090d8951779c2b322e14dad5006290f498567d439ea",
}


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            result.update(block)
    return result.hexdigest()


def verify(root):
    for name, expected in DIGESTS.items():
        path = root / name
        if path.is_symlink() or not path.is_file() or digest(path) != expected:
            raise ValueError(f"模型文件校验失败，请移走损坏的缓存后重试：{path}")


def model_dir():
    root = CACHE / MODEL
    if root.is_symlink() or any((root / name).is_symlink() for name in DIGESTS):
        raise ValueError(f"模型缓存不能使用符号链接：{root}")
    if all((root / name).is_file() for name in DIGESTS):
        verify(root)
        return root
    CACHE.mkdir(parents=True, exist_ok=True)
    archive = CACHE / "kws.tar.bz2"
    with tempfile.TemporaryDirectory(dir=CACHE) as work:
        if not archive.exists():
            print("正在下载本地唤醒模型，约 31 MB…", flush=True)
            archive = Path(work) / "model.tar.bz2"
            with urllib.request.urlopen(URL, timeout=60) as source, archive.open("wb") as target:
                shutil.copyfileobj(source, target)
        if archive.is_symlink() or not archive.is_file() or digest(archive) != SHA256:
            raise ValueError(f"模型校验失败，请检查 {archive}")
        root.mkdir(exist_ok=True)
        needed = {f"{MODEL}/{name}": name for name in DIGESTS}
        with tarfile.open(archive, "r|bz2") as tar:
            for member in tar:
                name = needed.pop(member.name, None)
                if name is None:
                    continue
                if not member.isfile():
                    raise ValueError(f"模型缺少 {name}")
                tmp = Path(work) / name
                with tar.extractfile(member) as source, tmp.open("wb") as target:
                    shutil.copyfileobj(source, target)
        if needed:
            raise ValueError("缺少模型文件 " + ", ".join(needed.values()))
        verify(Path(work))
        for name in DIGESTS:
            (Path(work) / name).replace(root / name)
    return root


def bundle_model(destination):
    root = model_dir()
    for name in DIGESTS:
        shutil.copyfile(root / name, destination / name)
    verify(destination)


if __name__ == "__main__":
    import sys
    bundle_model(Path(sys.argv[1]))
