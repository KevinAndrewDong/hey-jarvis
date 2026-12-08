# Hey Jarvis

**Say “Hey Jarvis” or click the Dock icon to start a voice call with your default AI assistant on macOS.**

Right-click the Dock icon to switch assistants. Changing the default keeps the same wake phrase and shortcut.

[Set up voice activation](docs/setup.md) · [Add an assistant](CONTRIBUTING.md#add-an-assistant-with-ai) · [Privacy](SECURITY.md) · [MIT license](LICENSE)

## Supported assistants

The Dock menu lists assistants whose Mac apps are installed in `/Applications` and pass signature checks. Voice access depends on your account.

| Assistant | Mac app | Voice entry point |
| --- | --- | --- |
| **Dot** | ChatGPT | Call the Dot you selected in ChatGPT. |
| **Codex** | ChatGPT | Start a voice session with Codex. |
| **Claude** | Claude Desktop | Start voice mode in the current chat. |
| **Doubao** | Doubao | Open the voice call window from the chat menu. |
| **Cursor** | Cursor | Start voice chat in the Agents Window. |

On first use, Hey Jarvis picks the first available assistant in the order above. It remembers your choice. If that assistant becomes unavailable, calls stop until you choose another one or restore the app. [How selection works](docs/setup.md#choose-your-assistant)

**Want to add Qoder or another assistant?** [Copy the contributor prompt](CONTRIBUTING.md#add-an-assistant-with-ai) to check for a native voice call feature and prepare an adapter for review.

## Install from source

You need an Apple silicon Mac running macOS 13 or later, Xcode Command Line Tools, [uv](https://docs.astral.sh/uv/), and write access to `/Applications`. The build uses the Samantha and Tingting system voices. The first build needs internet access to fetch Python 3.12, [dependencies and a wake word model](THIRD_PARTY.md).

1. Install a supported Mac app, sign in, and try its voice feature.
2. Review the source, then run the following command from the repository root without `sudo`.

   ```sh
   zsh native/build.sh
   ```

3. Open `/Applications/Hey Jarvis.app` and grant Accessibility access. Keep the app in the Dock.
4. Right-click the Dock icon to choose an assistant. Click once to call. End the call in the assistant’s app.

## Voice activation

On **macOS 15 or later**, the setup assistant uses Apple’s Vocal Shortcuts. Confirm one shortcut and repeat “Hey Jarvis” when prompted. You can skip setup to use the Dock alone.

On **macOS 13 and 14**, the app defaults to local listening. This requires microphone access. You can decline it and still use the Dock.

Both listening modes show the macOS microphone indicator. The assistant handles the conversation, follow-up questions, and tasks. [Setup and troubleshooting](docs/setup.md) covers permissions, custom phrases, and pausing calls. The app interface currently uses Simplified Chinese.

## Updates and contributions

Run `zsh native/build.sh` again to update. Keep your local signing key and certificate record. Run `zsh native/build.sh --check` to inspect the installed app. Each Mac builds and signs its own copy.

Run `zsh -f scripts/check.zsh` to check the source without installing the app. See the [contributing guide](CONTRIBUTING.md) and [adapter reference](docs/voice-providers.md).

Hey Jarvis is an independent community project. Product names and trademarks belong to their respective owners.
