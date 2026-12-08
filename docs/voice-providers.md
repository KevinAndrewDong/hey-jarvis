# Voice assistant adapters

An adapter starts a native, two-way voice call in an official Mac client. The client handles conversation audio, follow-up requests, and the end of the session. Dictation, recorded messages, and command-line transcription alone do not qualify.

See [supported assistants](../README.md#supported-assistants) for the user-facing list and [choosing an assistant](setup.md#choose-your-assistant) for the default selection rules.

## Registered clients

One client can expose multiple assistants. The strings below identify the installed apps and the assistant preferences that survive updates.

| Client path | Bundle ID | Apple team ID | Assistant IDs |
| --- | --- | --- | --- |
| `/Applications/ChatGPT.app` | `com.openai.codex` | `2DC432GLL2` | `dot`, `codex` |
| `/Applications/Claude.app` | `com.anthropic.claudefordesktop` | `Q6L2SF6YDW` | `claude` |
| `/Applications/Doubao.app` | `com.bot.pc.doubao` | `96L78H6LMH` | `doubao` |
| `/Applications/Cursor.app` | `com.todesktop.230313mzl4w4u92` | `VDXQ22DGB9` | `cursor` |

[TrustedClient](../native/clients/Trust.swift) checks the path, bundle ID, and signing team during discovery and verifies the running process before interaction. The client still controls account access and feature availability.

## How a call reaches the client

1. The Dock, Vocal Shortcuts, and the local listener all reach `quickCall()` in [main.swift](../native/settings/main.swift). The shortcut identifies this Mac’s default call action. The assistant ID lives in a separate preference.
2. [QuickCall.swift](../native/settings/QuickCall.swift) resolves the saved choice against the installed clients. [Client.swift](../native/settings/Client.swift) checks Dot availability during initial selection.
3. [DialerEngine.swift](../native/DialerEngine.swift) handles Dot and Codex. [Call.swift](../native/clients/Call.swift) handles Claude, Doubao, and Cursor. All adapters share one pending request. Pausing calls or changing assistants cancels pending work.

Claude and Doubao use the current chat. Open a blank chat first if you want a separate conversation. For Doubao, the adapter checks the signed embedded browser, opens the chat header’s **More** menu, and selects the unique **Call** action. An existing Doubao voice window blocks a second call.

For Cursor, keep the Agents Window open with an empty prompt. The adapter checks the bundled workbench page and the agent composer before pressing **Start voice chat**. It ignores **Start voice input** and leaves your workspace and draft untouched.

Cross-client call detection is incomplete. End the current call before switching assistants.

## Add an adapter

1. **Confirm voice support.** Identify the official client, its signing identity, and a native two-way call entry point. Keep account setup and consent under the user’s control.
2. **Register the client.** Give the assistant a stable ID. Add the signed app identity and allowed page and button labels to [ClientPolicy.swift](../native/clients/ClientPolicy.swift). Review the order in `registeredProviders`.
3. **Use a reliable entry point.** Prefer a documented call URL or App Intent. For Accessibility, verify the foreground window, page, control owner, and a single enabled action. Exclude dictation, screen sharing, and chat text. Stop on ambiguity, lost focus, an active call, sign-in, or timeout.
4. **Cover failure paths.** Add tests for lookalike controls, duplicate triggers, cancellation, and missing clients. Run `zsh -f scripts/check.zsh`. Put any version-specific observations and redacted validation details in the pull request.

[Use the contributor prompt](../CONTRIBUTING.md#add-an-assistant-with-ai) to work through these steps with a coding assistant.
