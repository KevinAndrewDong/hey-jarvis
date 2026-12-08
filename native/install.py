"""Single-bundle installer for Apple silicon. Never silently create a replacement key."""
import ctypes
import fcntl
import hashlib
import os
from pathlib import Path
import plistlib
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import time

NATIVE = Path(__file__).resolve().parent
ROOT = NATIVE.parent
# The login key grants access to the same system executable used on every upgrade.
CODESIGN = "/usr/bin/codesign"
SIGNER = ROOT / ".build/rcodesign"
APP_ID = "local.heyjarvis.launcher"
APP_NAME = "Hey Jarvis.app"
SUPPORT = Path.home() / "Library/Application Support/Hey Jarvis"
APPS = Path("/Applications")
LS = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"


class Error(Exception):
    pass


def run(*args, data=None):
    result = subprocess.run(args, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode:
        raise Error(f"{Path(args[0]).name} 执行失败 {result.stderr.decode(errors='replace')[-700:]}")
    return result.stdout


def check_signer():
    if not SIGNER.exists():
        run("/bin/zsh", "-f", NATIVE / "signer.zsh")
    if SIGNER.is_symlink() or hashlib.sha256(SIGNER.read_bytes()).hexdigest() != (
            "6c4623db45f1d89af439a2ce42fd65798ef56aaaa3e4ced48879be05f750aacb"):
        raise Error("rcodesign 校验失败")
    run("/usr/bin/codesign", "--verify", "--strict", "-R=anchor apple generic and "
        'certificate leaf[subject.OU] = "MK22MZP987"', SIGNER)


def generate(folder, password):
    run("/usr/bin/openssl", "req", "-newkey", "rsa:2048", "-x509", "-sha256", "-days", "3650",
        "-subj", "/CN=Hey Jarvis Local " + secrets.token_hex(6), "-addext", "basicConstraints=critical,CA:FALSE",
        "-addext", "keyUsage=critical,digitalSignature", "-addext", "extendedKeyUsage=critical,codeSigning",
        "-passout", "stdin", "-keyout", folder / "key", "-out", folder / "cert", data=password + b"\n")
    return run("/usr/bin/openssl", "x509", "-in", folder / "cert", "-outform", "DER")


def create_identity(pin):
    with tempfile.TemporaryDirectory(prefix="heyjarvis-key-", dir="/private/tmp") as tmp:
        folder = Path(tmp)
        secret = secrets.token_hex(32)
        cert = generate(folder, secret.encode())
        p12 = folder / "identity.p12"
        run("/usr/bin/openssl", "pkcs12", "-export", "-inkey", folder / "key", "-in", folder / "cert",
            "-out", p12, "-passin", "stdin", "-passout", "stdin", data=(secret + "\n").encode() * 2)
        # security -i receives secrets via an anonymous pipe. Never put them in argv or logs.
        # Limit the key ACL to the native signer. Do not change system trust settings.
        command = f'import {p12} -x -P {secret} -T {CODESIGN}\n'
        result = subprocess.run(["/usr/bin/security", "-i"], input=command.encode(), capture_output=True)
        if result.returncode or b"SecKeychain" in result.stderr or b"SecItem" in result.stderr:
            raise Error("无法导入本机签名密钥，请检查登录钥匙串")
        with pin.open("xb") as f:
            f.write(cert)
        return cert


def identity(support, allow_create):
    pin = support / "signing.der"
    if pin.is_symlink() or (pin.exists() and not pin.is_file()):
        raise Error("签名记录路径异常")
    if pin.is_file():
        cert = pin.read_bytes()
        run("/usr/bin/openssl", "x509", "-inform", "DER", "-noout", "-checkend", "0", data=cert)
        return cert
    if not allow_create or os.path.lexists(support / "unified-installed"):
        raise Error("本机签名记录丢失，已停止。请恢复原来的 signing.der。")
    return create_identity(pin)


def rule(cert):
    return f'identifier "{APP_ID}" and certificate leaf = H"{hashlib.sha1(cert).hexdigest()}"'


def sign(app, cert, credentials=None):
    if credentials is None:
        run(CODESIGN, "--force", "--timestamp=none", "-s", hashlib.sha1(cert).hexdigest(),
            "-r", "=designated => " + rule(cert), app)
        verify(app, cert)
        return
    # Integration tests use temporary PEMs and must never touch the login keychain.
    check_signer()
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "designated"
        run("/usr/bin/csreq", "-r", "=" + rule(cert), "-b", binary)
        run(SIGNER, "-C", "/dev/null", "sign", "--timestamp-url", "none",
            "--code-requirements-file", binary, *credentials, app)
    verify(app, cert)


def cdhash(app):
    result = subprocess.run(["/usr/bin/codesign", "-dv", "--verbose=4", app], capture_output=True)
    match = re.search(rb"^CDHash=([0-9a-f]{40})$", result.stderr, re.M)
    if result.returncode or not match:
        raise Error("无法读取应用签名")
    return match[1].decode()


def validate(app, requirement):
    if app.is_symlink() or not app.is_dir() or app.resolve() != app.absolute():
        raise Error(f"应用路径异常 {app}")
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", "-R=" + requirement, app)


def designated(app):
    return run("/usr/bin/codesign", "-d", "-r-", app).decode().strip()


def verify(app, cert):
    validate(app, rule(cert))
    if designated(app) != "designated => " + rule(cert):
        raise Error("应用的指定要求变化，已停止升级")
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if (info.get("CFBundleIdentifier") != APP_ID or info.get("CFBundleExecutable") != "HeyJarvis"
            or any(app.rglob("*.app")) or (app / "Contents/Helpers").exists()):
        raise Error("应用标识、可执行文件或包结构异常")
    with tempfile.TemporaryDirectory() as tmp:
        leaf = Path(tmp) / "cert"
        run("/usr/bin/codesign", "-d", "--extract-certificates=" + str(leaf), app)
        if Path(str(leaf) + "0").read_bytes() != cert:
            raise Error("签名证书与本机记录不一致")


def verify_pair(old, new, cert):
    for app in (old, new):
        verify(app, cert)
    for a, b in [(old, new), (new, old)]:
        validate(a, designated(b).split(" => ", 1)[1])


def sources():
    return sorted(path for folder in ["", "clients", "setup", "settings"]
                  for path in (NATIVE / folder).glob("*.swift"))


def archive(app, directory):
    dest = directory / (app.name + ".zip")
    if os.path.lexists(dest):
        raise Error("备份路径已占用")
    original = cdhash(app)
    run("/usr/bin/ditto", "-c", "-k", "--keepParent", app, dest)
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        run("/usr/bin/ditto", "-x", "-k", dest, tmp)
        restored = Path(tmp) / app.name
        run("/usr/bin/codesign", "--verify", "--deep", "--strict", restored)
        if cdhash(restored) != original:
            raise Error("备份签名校验不一致")
    return dest


def move(src, dst):
    # macOS renamex_np(RENAME_EXCL) won't overwrite a concurrent install.
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.renamex_np(os.fsencode(src), os.fsencode(dst), 0x4):
        raise Error(f"移动 {src} 到 {dst} 失败，{os.strerror(ctypes.get_errno())}")


def replace(new, target, activate, expected=None):
    # Only this product's bundle can be replaced.
    inode = new.stat().st_ino
    if expected is None:
        expected = {target: target.lstat().st_ino} if os.path.lexists(target) else {}
    saved = new.parent / ("previous-" + target.name)
    moved = inserted = False
    try:
        if target in expected:
            if not os.path.lexists(target) or target.lstat().st_ino != expected[target]:
                raise Error("原应用在替换前发生变化")
            move(target, saved)
            moved = True
            if saved.lstat().st_ino != expected[target]:
                raise Error("原应用在移动时发生变化")
        move(new, target)
        inserted = True
        activate()
    except BaseException:
        if inserted and os.path.lexists(target) and target.lstat().st_ino == inode:
            move(target, new)
        if moved:
            move(saved, target)
        raise


def build(app, cert, model=None):
    contents = app / "Contents"
    resources = contents / "Resources"
    binary = contents / "MacOS/HeyJarvis"
    resources.mkdir(parents=True)
    binary.parent.mkdir()
    shutil.copyfile(NATIVE / "settings/Info.plist", contents / "Info.plist")
    for src in [NATIVE / "settings/HeyJarvis.icns", NATIVE / "setup/Call.shortcut",
                ROOT / "native_listener.py", ROOT / "wake.py", ROOT / "model_files.py"]:
        shutil.copyfile(src, resources / src.name)
    runtime = SUPPORT / "Runtime/bin/python"
    if not runtime.exists():
        run("uv", "venv", "--python", "3.12", SUPPORT / "Runtime")
    # An interrupted install can leave a usable interpreter with missing wheels.
    run("uv", "pip", "install", "--python", runtime, "-r", NATIVE / "requirements.txt")
    sys.path.insert(0, str(ROOT))
    import model_files
    bundled = resources / "model"
    bundled.mkdir()
    if model is None:
        model_files.bundle_model(bundled)
    else:
        model_files.verify(model)
        for name in model_files.DIGESTS:
            shutil.copyfile(model / name, bundled / name)
        model_files.verify(bundled)
    run("/usr/bin/swiftc", "-swift-version", "5", "-target", "arm64-apple-macos13.0",
        *sources(), "-o", binary)
    sign(app, cert)
    run(binary, "--check")
    run(runtime, "-B", "-m", "tests.check_bundle", binary)


def inspect_install(apps, support):
    target = apps / APP_NAME
    if os.path.lexists(target):
        validate(target, f'identifier "{APP_ID}"')
        verify(target, identity(support, False))
    elif os.path.lexists(support / "unified-installed"):
        raise Error("原应用丢失，请先恢复备份")


def probe(target):
    # LaunchServices gives the probe the app's own TCC identity, not the shell's.
    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / "result"
        result = subprocess.run(["/usr/bin/open", "-W", "-g", "-j", "-n", "--stdout", output,
                                 target, "--args", "--check-access"], capture_output=True, timeout=20)
        report = output.read_text().splitlines() if output.is_file() else []
        if "pin=ok" not in report or "handler=" + str(target) not in report:
            raise Error(f"签名或呼叫链接注册检查失败 {report!r} ({result.returncode})")
        if not ({"AX=allowed", "AX=missing"} & set(report)):
            raise Error("无法读取辅助功能状态")
        return "AX=allowed" in report


def install(mode):
    target = APPS / APP_NAME
    inspect_install(APPS, SUPPORT)
    if mode == "--check":
        if not target.exists():
            raise Error("尚未安装")
        print("应用签名、标识和单应用结构已核对")
        return
    if not shutil.which("uv"):
        raise Error("未找到 uv。请安装到 ~/.local/bin、/opt/homebrew/bin 或 /usr/local/bin 后重试。")
    first = not target.exists()
    cert = identity(SUPPORT, first)
    current = [] if first else [target]
    snapshot = [(p, p.stat().st_ino, cdhash(p)) for p in current]
    work = Path(tempfile.mkdtemp(dir=APPS, prefix=".hey-jarvis-"))
    committed = False
    try:
        new = work / APP_NAME
        build(new, cert, None if first else target / "Contents/Resources/model")
        if not first:
            verify_pair(target, new, cert)
        if mode == "--prepare":
            print("新版已通过构建、签名与本地唤醒测试")
            return
        stop = work / "stop"
        run("/usr/bin/swiftc", NATIVE / "installer/Stop.swift", "-o", stop)
        if current:
            backups = SUPPORT / "Backups"
            if backups.is_symlink():
                raise Error("备份目录路径异常")
            backups.mkdir(mode=0o700, exist_ok=True)
            backup = Path(tempfile.mkdtemp(dir=backups, prefix=time.strftime("%Y%m%d-%H%M%S-")))
            for app in current:
                archive(app, backup)
            print("已校验备份", backup, flush=True)
        inspect_install(APPS, SUPPORT)
        if ([(p, p.stat().st_ino, cdhash(p)) for p in [target] if p.exists()]
                != snapshot):
            raise Error("安装位置发生变化，保留现有应用")
        verify(new, cert)
        if (SUPPORT / "unified-installed").is_symlink():
            raise Error("安装记录路径异常")
        if current:
            run(stop, *current)
        try:
            authorized = not first and probe(target)
            print("升级前辅助功能", "首次安装" if first else authorized, flush=True)

            def activate():
                verify(target, cert)
                run(LS, "-f", target)
                after = probe(target)
                print("安装后辅助功能", after, flush=True)
                if authorized and not after:
                    raise Error("升级后权限丢失，恢复已授权版本")
                (SUPPORT / "unified-installed").touch(exist_ok=True)

            replace(new, target, activate,
                    {p: ino for p, ino, _ in snapshot})
            committed = True
        except BaseException:
            for app in current:
                if app.exists():
                    subprocess.run([LS, "-f", app], capture_output=True)
            raise
        print("已安装", target, cdhash(target))
    finally:
        # Do not clean up an original stranded by a concurrent filesystem change.
        if not committed and any(work.glob("previous-*")):
            print("旧版保留在", work, file=sys.stderr)
        else:
            shutil.rmtree(work)


def main():
    os.umask(0o077)
    os.chdir(ROOT)
    mode = sys.argv[1:] or ["--update"]
    if mode not in [["--check"], ["--update"], ["--prepare"]]:
        raise Error("用法 zsh native/build.sh [--check | --prepare]")
    if SUPPORT.resolve() != SUPPORT or SUPPORT.is_symlink():
        raise Error("应用支持目录路径异常")
    SUPPORT.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(SUPPORT / ".install.lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        install(mode[0])


if __name__ == "__main__":
    try:
        main()
    except (Error, OSError, subprocess.TimeoutExpired, ValueError) as error:
        sys.exit(str(error))
