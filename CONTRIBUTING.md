# Contributing to Hey Jarvis

You can contribute a new assistant, a localized control label, a setup fix, or a clearer error message. Issues and pull requests are welcome in English or Chinese. Follow the [security guide](SECURITY.md) when sharing examples.

## Add an assistant with AI

Open this repository in a coding assistant that can inspect apps on your Mac. Replace `<assistant name>` with the official name of one installed assistant, then paste the prompt below. You handle sign-in, permission prompts, and the spoken part of a call.

```text
Add support for the installed Mac app “<assistant name>” to Hey Jarvis and prepare a pull request. Work on a separate branch, preserve my uncommitted changes, and leave my installed copy of Hey Jarvis untouched. Read CONTRIBUTING.md and docs/voice-providers.md first. Check for an existing adapter and the upstream contribution requirements.

1. Confirm the client’s official name, version, path, bundle ID, and signing team. Check the official documentation and the installed interface for a native two-way voice call. If you find only dictation, audio messages, or transcription, or cannot verify a call entry point, stop and explain what is missing. Leave sign-in, permissions, and software installation to me.

2. Prefer a documented call URL or App Intent. Otherwise, identify a reliable menu item or Accessibility control. Ask me for a demonstration if needed. Verify the process, foreground window, and exactly one enabled call action. Exclude chat text, dictation, and screen coordinates. Stop on lost focus, ambiguity, an active call, or timeout. Never redial automatically or redirect to another assistant.

3. Add regression tests first. Reuse the existing adapter code. Show the assistant only for a trusted installation. Switching the default must preserve one Dock icon, one shortcut, the current wake phrase, and existing permissions. A selection change must not start a call. Keep the existing listening modes.

4. Run /bin/zsh -f scripts/check.zsh and git diff --check. Ask before starting a live call. Use a blank chat and invite me to speak and confirm a reply. Check repeated triggers, cancellation, switching assistants, and calling again after hang-up. Distinguish starting a call, opening the call UI, two-way audio, and spoken activation. Mark unverified steps clearly. Keep version-specific observations in the PR. Update the public assistant list and adapter reference with usage and requirements only.

5. Include only files related to this adapter. Draft the PR using .github/PULL_REQUEST_TEMPLATE.md. Remove personal links, credentials, recordings, chat content, and raw logs. Show me the changes, checks, target repository, and PR text. Wait for my confirmation before pushing or opening the PR. Use my fork if needed. Return the PR link or, if blocked, the exact next command for the local branch.
```

## Other ways to contribute

| Change | Start here | Include |
| --- | --- | --- |
| Recognize a localized call control | [VoicePolicy.swift](native/VoicePolicy.swift) | A redacted label and a similar dictation label that must be ignored |
| Improve setup in another language | [SetupPolicy.swift](native/settings/SetupPolicy.swift) | A case that preserves a custom phrase already bound to the same action |
| Explain a missing system voice | [audio.py](tests/audio.py) | A temporary fixture and a message naming the missing voice |

## Check your changes

Run these commands from the repository root on an Apple silicon Mac.

```sh
/bin/zsh -f scripts/check.zsh
git diff --check
```

The script compiles the app and checks routing, setup, signatures, upgrades, rollback, and model integrity. It downloads and verifies [rcodesign](THIRD_PARTY.md#test-tools) on first use. It uses temporary signing identities and fixtures. CI runs the same script without a personal account, microphone access, or Accessibility access.

For changes to local wake detection, also run the synthetic audio checks. They need uv, a model download on first use, and the Samantha, Daniel, Eddy, Karen, Flo, and Tingting voices. Check availability with `say -v '?'`.

```sh
uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python -r native/requirements.txt
.venv/bin/python -B -m unittest -v tests.test_native tests.test_wake
```

For changes to the installer or signing identity, use a separate test environment. Check upgrades between different builds at the same path and verify existing permissions. A temporary signing fixture cannot establish macOS permission continuity.

## Open a pull request

1. Keep each branch focused on one change. For larger features, explain the use case and the expected behavior on failure or cancellation.
2. Add a regression case and run the relevant checks. For a new assistant, follow the [adapter reference](docs/voice-providers.md#add-an-adapter).
3. Use the [PR template](.github/PULL_REQUEST_TEMPLATE.md) to describe what changed and what you verified. Keep device-specific observations in the PR and product instructions in the public guides.

Original contributions are licensed under the [MIT license](LICENSE). For third-party materials, include their source, terms, and redistribution requirements.
