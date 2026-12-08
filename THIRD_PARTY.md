# Third-party components and assets

The [MIT license](LICENSE) applies to original contributions to Hey Jarvis (formerly Hey Dot). The source tree excludes Python wheels, model weights, recordings, personal shortcuts, and third-party assistant apps.

## Runtime inputs

The installer uses uv and Python 3.12. Direct dependencies are pinned in [native/requirements.txt](native/requirements.txt). The license labels below come from package metadata. Consult the upstream distributions for complete terms and bundled components.

| Input | Version | Terms or provenance |
| --- | --- | --- |
| [NumPy](https://pypi.org/project/numpy/) | 2.5.5 | BSD-3-Clause, 0BSD, MIT, Zlib, CC0-1.0 |
| [pypinyin](https://pypi.org/project/pypinyin/) | 0.55.0 | MIT |
| [sherpa-onnx](https://pypi.org/project/sherpa-onnx/) | 2.0.3 | Apache license, see the upstream package |
| [Keyword model archive](https://github.com/k2-fsa/sherpa-onnx/releases/tag/kws-models) | sherpa-onnx-kws-zipformer-zh-en-3M-2025-12-20 | Downloaded on first installation if absent. Check model and lexicon redistribution terms separately before shipping any binaries. |

[model_files.py](model_files.py) records the archive URL and SHA-256 digests for the archive and five selected files. The local build embeds those five files. A source release does not grant permission to distribute a built app containing those files. Apple provides the system voices and frameworks. Each assistant runs in its own official client.

## Repository assets

- [HeyJarvis.icns](native/settings/HeyJarvis.icns) comes from [Icon.swift](native/artwork/Icon.swift). The source includes iconutil instructions.
- [Call.shortcut](native/setup/Call.shortcut) is the signed blank template for [Call.plist](native/setup/Call.plist). Its two actions are Open URLs and Nothing. The installation-specific URL is filled at import time. Never sign a populated shortcut for distribution.
- If the template changes, review the blank plist before using the macOS Shortcuts signing tool. Recheck the signed payload and update the expected digest in [Configure.swift](native/setup/Configure.swift). Signing may contact Apple. Do not submit local links.

## Test tools

The macOS signature fixtures use [rcodesign 0.29.0](https://github.com/indygreg/apple-platform-rs/releases/tag/apple-codesign/0.29.0) to sign disposable app bundles with temporary keys outside the login keychain. The bootstrap verifies the archive and executable digests and the tool's Apple signing team. The executable stays under `.build/` and is excluded from the product. Installed builds use the system `codesign` tool.
