# Third-party components and assets

The [MIT license](LICENSE) applies to original contributions to Hey Jarvis (formerly Hey Dot). The app uses Apple frameworks and macOS Vocal Shortcuts. Each assistant runs in its own official client. The installer uses the system Python 3 standard library and Apple command-line tools.

## Repository assets

- [HeyJarvis.icns](native/settings/HeyJarvis.icns) comes from [Icon.swift](native/artwork/Icon.swift). The source includes iconutil instructions.
- [Call.shortcut](native/setup/Call.shortcut) is the signed blank template for [Call.plist](native/setup/Call.plist). Its two actions are Open URLs and Nothing. The installation-specific URL is filled at import time. Never sign a populated shortcut for distribution.
- If the template changes, review the blank plist before using the macOS Shortcuts signing tool. Recheck the signed payload and update the expected digest in [Configure.swift](native/setup/Configure.swift). Signing may contact Apple. Do not submit local links.

## Test tools

The macOS signature fixtures use [rcodesign 0.29.0](https://github.com/indygreg/apple-platform-rs/releases/tag/apple-codesign/0.29.0) to sign disposable app bundles with temporary keys outside the login keychain. The bootstrap verifies the archive and executable digests and the tool's Apple signing team. The executable stays under `.build/` and is excluded from the product. Installed builds use the system `codesign` tool.
