"""Real signatures, disposable keys, no login keychain, calls or TCC prompts."""
import plistlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from native import install as i


class RuntimeChecks(unittest.TestCase):
    def test_preflight_before_creating_signing_identity(self):
        with patch.object(i, "inspect_install"), patch.object(i.shutil, "which", return_value=None), \
                patch.object(i, "identity", side_effect=AssertionError("created a key before checking uv")):
            with self.assertRaisesRegex(i.Error, "uv"):
                i.install("--prepare")

    def test_retry_after_interrupted_dependency_download(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(i, "SUPPORT", Path(tmp)), \
                patch.object(i, "run", side_effect=i.Error("interrupted")) as run:
            runtime = Path(tmp) / "Runtime/bin/python"
            runtime.parent.mkdir(parents=True)
            runtime.touch()
            with self.assertRaisesRegex(i.Error, "interrupted"):
                i.build(Path(tmp) / i.APP_NAME, None, model=Path(tmp))
            run.assert_called_once_with("uv", "pip", "install", "--python", runtime,
                                        "-r", i.NATIVE / "requirements.txt")


class Unified(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.support = self.root / "support"
        self.support.mkdir()
        self.key = self.fixture("one")

    def fixture(self, name):
        directory = self.root / name
        directory.mkdir()
        cert = i.generate(directory, b"temporary-test-password")
        pem = directory / "test.pem"
        i.run("/usr/bin/openssl", "pkcs8", "-topk8", "-nocrypt", "-in", directory / "key",
              "-passin", "stdin", "-out", pem, data=b"temporary-test-password\n")
        return cert, ["--pem-file", pem, "--pem-file", directory / "cert"]

    def build(self, build, key=None):
        app = self.root / (str(build) + ".app")
        contents = app / "Contents"
        (contents / "MacOS").mkdir(parents=True)
        (contents / "Resources").mkdir()
        info = plistlib.loads((i.NATIVE / "settings/Info.plist").read_bytes())
        info["CFBundleVersion"] = str(build)
        (contents / "Info.plist").write_bytes(plistlib.dumps(info))
        i.run("cc", "-x", "c", "-", "-o", contents / "MacOS/HeyJarvis",
              data=f"int main(void) {{return {build};}}".encode())
        cert, args = key or self.key
        i.sign(app, cert, args)
        return app

    def test_product_name_upgrade(self):
        old, new = self.build(1), self.build(2)
        info = plistlib.loads((new / "Contents/Info.plist").read_bytes())
        self.assertEqual(info["CFBundleName"], "Hey Jarvis")
        self.assertEqual(info.get("CFBundleDisplayName"), "Hey Jarvis")
        self.assertEqual(info["CFBundleIdentifier"], "local.heyjarvis.launcher")
        self.assertEqual(info["CFBundleExecutable"], "HeyJarvis")
        self.assertEqual(i.APP_NAME, "Hey Jarvis.app")
        self.assertEqual(i.SUPPORT, Path.home() / "Library/Application Support/Hey Jarvis")
        self.assertIn(b"Hey Jarvis Local", i.run("openssl", "x509", "-inform", "DER", "-noout",
                                                 "-subject", data=self.key[0]))
        self.assertEqual(info["CFBundleURLTypes"][0]["CFBundleURLSchemes"], ["heyjarvis"])
        i.verify_pair(old, new, self.key[0])

    def test_different_builds_same_identity(self):
        a, b = self.build(1), self.build(2)
        self.assertNotEqual(i.cdhash(a), i.cdhash(b))
        i.verify_pair(a, b, self.key[0])

    def test_keychain_trust_matches_the_production_signer(self):
        # No interaction with the login keychain. Only inspect the import policy.
        with patch.object(i, "generate", return_value=self.key[0]), patch.object(i, "run"), \
                patch.object(i.subprocess, "run") as security:
            security.return_value.returncode = 0
            security.return_value.stderr = b""
            cert = i.create_identity(self.support / "signing.der")
            flags = security.call_args.kwargs["input"].split()
        self.assertIn(b"-x", flags)
        self.assertNotIn(b"-A", flags)
        self.assertEqual(flags.count(b"-T"), 1)
        trusted = flags[flags.index(b"-T") + 1].decode()
        self.assertEqual(trusted, "/usr/bin/codesign")
        with patch.object(i, "run") as sign, patch.object(i, "verify"):
            i.sign(self.root / "upgrade.app", cert)
            self.assertEqual(sign.call_args.args[0], trusted)

    def test_wrong_key_adhoc_and_damage_rejected(self):
        a = self.build(1)
        b = self.build(2, self.fixture("other"))
        with self.assertRaises(i.Error):
            i.verify_pair(a, b, self.key[0])
        i.run("codesign", "--force", "-s", "-", b)
        with self.assertRaises(i.Error):
            i.verify(b, self.key[0])
        with (a / "Contents/Info.plist").open("ab") as stream:
            stream.write(b" ")
        with self.assertRaises(i.Error):
            i.verify(a, self.key[0])

    def test_missing_or_redirected_pin_does_not_rotate(self):
        pin = self.support / "signing.der"
        with patch.object(i, "create_identity", side_effect=AssertionError):
            with self.assertRaises(i.Error):
                i.identity(self.support, False)
            pin.symlink_to(self.root / "missing")
            with self.assertRaises(i.Error):
                i.identity(self.support, True)

    def test_archive_then_restore_on_failed_activation(self):
        old, new = self.build(1), self.build(2)
        initial = i.cdhash(old)
        archive = i.archive(old, self.support)
        self.assertTrue(archive.is_file())
        def fail():
            self.assertNotEqual(i.cdhash(old), initial)
            raise i.Error("simulated failure")
        with self.assertRaisesRegex(i.Error, "simulated failure"):
            i.replace(new, old, fail)
        self.assertEqual(i.cdhash(old), initial)
        i.verify(old, self.key[0])

    def test_concurrent_first_install_stays_untouched(self):
        new = self.build(1)
        target = self.root / "occupied.app"
        target.mkdir()
        (target / "marker").write_text("other")
        with self.assertRaises(i.Error):
            i.replace(new, target, lambda: None, expected={})
        self.assertEqual((target / "marker").read_text(), "other")
        i.verify(new, self.key[0])

    def test_recorded_install_cannot_regenerate_identity(self):
        (self.support / "unified-installed").touch()
        with patch.object(i, "create_identity", side_effect=AssertionError):
            with self.assertRaises(i.Error):
                i.identity(self.support, True)

    def test_launcher_rejects_bundled_helpers(self):
        # A client may have its own helpers. Check the launcher's bundle itself.
        app = self.build(1)
        i.verify(app, self.key[0])
        (app / "Contents/Helpers").mkdir()
        with self.assertRaises(i.Error):
            i.verify(app, self.key[0])

    def test_one_permission_owner_and_url_handler(self):
        info = plistlib.loads((i.NATIVE / "settings/Info.plist").read_bytes())
        self.assertEqual(info["CFBundleURLTypes"][0]["CFBundleURLSchemes"], ["heyjarvis"])
        sources = "\n".join(path.read_text() for path in i.sources())
        self.assertEqual(sources.count("AXIsProcessTrustedWithOptions("), 1)
        for legacy in ["Hey Dot 扩展.app", "Hey Dot 配置.app", "sendRequest("]:
            self.assertNotIn(legacy, sources)
        # macOS rejects a defaults suite named after the main app itself.
        dialer = (i.NATIVE / "DialerEngine.swift").read_text()
        self.assertNotIn("UserDefaults(suiteName: identifier)", dialer)
        self.assertIn("let defaults = UserDefaults.standard", dialer)
