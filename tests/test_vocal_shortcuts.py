from pathlib import Path
import plistlib
import unittest


class ShortcutRegistration(unittest.TestCase):
    def test_macos_can_find_the_handler_for_call_links(self):
        info = plistlib.loads((Path(__file__).resolve().parents[1] / 'native/settings/Info.plist').read_bytes())
        schemes = [scheme for group in info.get('CFBundleURLTypes', [])
                   for scheme in group.get('CFBundleURLSchemes', [])]
        self.assertEqual(schemes, ['heyjarvis'])
