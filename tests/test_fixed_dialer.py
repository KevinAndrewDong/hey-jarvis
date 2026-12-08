"""Exercise real code signatures in a private, disposable Applications folder."""
import hashlib
import plistlib
from native import install as installer
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


def snapshot(folder):
    return {p.relative_to(folder): (p.stat().st_ino, p.stat().st_mtime_ns,
                                    hashlib.sha256(p.read_bytes()).digest())
            for p in folder.rglob('*') if p.is_file()}


@unittest.skipUnless(sys.platform == 'darwin', 'requires macOS codesign')
class FixedDialer(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.apps = self.root / 'Applications'
        self.apps.mkdir()
        self.support = self.root / 'Application Support'
        self.support.mkdir()
        self.pin = self.support / 'dialer.cdhash'
        self.native = self.root / 'native'
        shutil.copytree(ROOT / 'native', self.native, ignore=shutil.ignore_patterns('._*'))
        self.app = self.apps / 'Hey Dot.app'
        self.legacy = self.apps / 'Hey Dot 设置.app'
        self.settings = self.apps / 'Hey Jarvis.app'
        self.make_app(self.app)
        self.pin.write_text(installer.cdhash(self.app))

    def make_app(self, app, identifier='local.heycodex.heydot'):
        contents = app / 'Contents'
        (contents / 'MacOS').mkdir(parents=True)
        info = dict(CFBundleExecutable="HeyDot", CFBundleIdentifier=identifier, CFBundlePackageType="APPL",
                    CFBundleURLTypes=[dict(CFBundleURLSchemes=["heydot"])])
        (contents / "Info.plist").write_bytes(plistlib.dumps(info))
        subprocess.run(['cc', '-x', 'c', '-', '-o', contents / 'MacOS/HeyDot'],
                       input=b'int main(void) {return 0;}', check=True)
        self.sign(app, identifier)

    def sign(self, app, identifier='local.heycodex.heydot'):
        subprocess.run(['codesign', '--force', '-s', '-', '-i', identifier, app],
                       check=True, capture_output=True)

    def inspect(self):
        return installer.inspect_install(self.apps, self.support)

    def test_signed_shortcut_contains_only_blank_template_actions(self):
        source = self.native / 'setup'
        template = plistlib.loads((source / 'Call.plist').read_bytes())
        signed = source / 'Call.shortcut'
        raw = signed.read_bytes()
        self.assertEqual(raw[:4], b'AEA1')
        metadata = plistlib.loads(raw[12:12 + int.from_bytes(raw[8:12], 'little')])
        leaf = metadata['SigningCertificateChain'][0]
        public = self.root / 'public.pem'
        public.write_bytes(subprocess.check_output(
            ['/usr/bin/openssl', 'x509', '-inform', 'DER', '-noout', '-pubkey'], input=leaf))
        archive = self.root / 'payload.aar'
        # Check payload integrity and the exact actions, without importing a shortcut.
        subprocess.run(['/usr/bin/aea', 'decrypt', '-i', signed, '-sign-pub', public, '-o', archive], check=True)
        self.assertEqual(subprocess.check_output(['/usr/bin/aa', 'list', '-i', archive]).split(),
                         [b'Shortcut.wflow'])
        subprocess.run(['/usr/bin/aa', 'extract', '-i', archive, '-d', self.root], check=True)
        payload = self.root / 'Shortcut.wflow'
        self.assertFalse(payload.is_symlink())
        workflow = plistlib.loads(payload.read_bytes())
        for key in ['WFWorkflowActions', 'WFWorkflowImportQuestions']:
            self.assertEqual(workflow[key], template[key])

    def test_setup_template_and_policy(self):
        source = self.native / 'setup'
        template = plistlib.loads((source / 'Call.plist').read_bytes())
        actions = template['WFWorkflowActions']
        self.assertEqual([item['WFWorkflowActionIdentifier'] for item in actions],
                         ['is.workflow.actions.openurl', 'is.workflow.actions.nothing'])
        self.assertTrue(all(not step['WFWorkflowActionParameters'] for step in actions))
        self.assertEqual(template['WFWorkflowImportQuestions'], [
            dict(ActionIndex=0, Category='Parameter', ParameterKey='WFInput',
                 DefaultValue='', Text='Hey Jarvis · 本机呼叫链接')])
        digest = hashlib.sha256((source / 'Call.shortcut').read_bytes()).hexdigest()
        self.assertIn(digest, (source / 'Configure.swift').read_text())
        check = self.root / 'SetupChecks'
        subprocess.run(['swiftc', '-swift-version', '5', self.native / 'VoicePolicy.swift',
                        self.native / 'settings/CallState.swift', self.native / 'settings/SetupPolicy.swift',
                        ROOT / 'tests/SetupChecks.swift', '-o', check], check=True)
        subprocess.run([check], check=True, capture_output=True)

    def test_old_installations_are_unrelated(self):
        self.make_app(self.legacy, 'other.app')
        self.make_app(self.apps / 'Hey Dot 通话.app', 'local.heycodex.heydot.settings')
        before = snapshot(self.apps)
        self.assertIsNone(self.inspect())
        self.assertEqual(snapshot(self.apps), before)
        self.assertFalse((self.support / "signing.der").exists())

    def test_reject_foreign_application_at_new_location(self):
        self.make_app(self.settings)
        before = snapshot(self.settings)
        with self.assertRaises(installer.Error):
            self.inspect()
        self.assertEqual(snapshot(self.settings), before)

    def test_refuse_unpinned_or_redirected_application(self):
        self.make_app(self.settings, installer.APP_ID)
        with self.assertRaises(installer.Error):
            self.inspect()
        moved = self.settings.rename(self.root / "other.app")
        self.settings.symlink_to(moved)
        with self.assertRaises(installer.Error):
            self.inspect()

    def test_missing_previous_installation_is_not_a_new_install(self):
        (self.support / "unified-installed").touch()
        with self.assertRaises(installer.Error):
            self.inspect()

    def test_concurrent_directory_is_never_nested_or_removed(self):
        self.settings.mkdir()
        (self.settings / "marker").write_text("other")
        with self.assertRaises(installer.Error):
            installer.move(self.app, self.settings)
        self.assertEqual(list(self.settings.iterdir()), [self.settings / "marker"])
        self.assertTrue(self.app.is_dir())

    def test_rollback_leaves_replacement_alone(self):
        stage = self.root / "stage"
        stage.mkdir()
        new = stage / self.settings.name
        self.make_app(new, installer.APP_ID)
        def conflict():
            self.settings.rename(self.apps / "replaced")
            self.settings.mkdir()
            (self.settings / "marker").write_text("other")
            raise installer.Error("simulated concurrent replacement")
        with self.assertRaises(installer.Error):
            installer.replace(new, self.settings, conflict)
        self.assertEqual(list(self.settings.iterdir()), [self.settings / "marker"])
        self.assertEqual(installer.cdhash(self.app), self.pin.read_text())
