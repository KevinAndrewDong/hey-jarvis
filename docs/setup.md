# Set up Hey Jarvis

**Start with a Dock call.** Once it works, add a wake phrase. The app currently displays its controls in Simplified Chinese. This guide gives English descriptions and preserves the exact shortcut name you need for manual setup.

## Make your first call

1. Sign in to a [supported client](../README.md#supported-assistants) and finish its onboarding. For Dot, select a Dot in ChatGPT. For Claude or Doubao, open the chat you want to use. For Cursor, open the Agents Window with an empty prompt.
2. Open `/Applications/Hey Jarvis.app`. Under **System Settings → Privacy & Security → Accessibility**, allow Hey Jarvis. The setup assistant and dialer share this permission. Your voice client may request its own microphone access.
3. Keep Hey Jarvis in the Dock. For click-only use, choose **Set Up Later** in the voice setup window. On macOS 13 and 14 you can decline the local listener’s microphone request.
4. Right-click the running app’s Dock icon and select an assistant. Click the icon once to call. End the call in the client before switching to another assistant.

## Choose your assistant

On first use, Hey Jarvis saves the first installed, signature-matched option in the [assistant list](../README.md#supported-assistants). For example, if you have only Doubao, it becomes the default.

Hey Jarvis skips Dot during initial selection only when ChatGPT clearly shows an empty Dot list and a creation button together. If the window is hidden or the check takes longer than 0.7 seconds, Dot stays eligible. You can choose Codex manually.

Installing a supported client adds it to the menu the next time you open it. Your saved choice stays the same. Selecting an assistant never places a call. If the selected client disappears, reinstall it or choose another. Sign-in and network errors also stop the call without redirecting it.

In Cursor, look for **Start voice chat** next to the dictation button. Hey Jarvis currently recognizes the English voice chat button in the Agents Window. If you only see **Start voice input**, check that voice chat is available for your account and that the prompt is empty.

## Enable hands-free calling

On **macOS 15 or later**, use Vocal Shortcuts. The same shortcut follows your default assistant.

1. Right-click the Dock icon and choose **Voice Activation Setup**, then **Start Setup**.
2. Confirm the shortcut import if prompted. The setup assistant reuses a matching shortcut and an existing phrase for the same action.
3. Repeat “Hey Jarvis” when macOS prompts you. Check that **System Settings → Accessibility → Vocal Shortcuts** is on.
4. Say the phrase. To call a different assistant, change your Dock selection and use the same phrase again.

### Set up the shortcut manually

1. In Hey Jarvis, open **Settings → Advanced → Copy Default Call Link**. Keep this Mac-specific link private.
2. In Apple Shortcuts, create a shortcut named exactly `Hey Jarvis · 呼叫默认助手`. Add **Open URLs**, paste the link into that action, then add **Nothing**. If the shortcut already exists, inspect it before making changes.
3. Under **System Settings → Accessibility → Vocal Shortcuts**, choose that shortcut and record “Hey Jarvis” or a phrase of your choice.

If setup stops, look for duplicate shortcuts, mismatched links, conflicting phrases, or an unfinished system dialog. Keep one matching shortcut and one phrase bound to it. A shortcut synced from another Mac may contain that Mac’s link. Keep the other Mac’s copy intact.

## Microphone and pause controls

| Mode | Who listens | How to stop listening |
| --- | --- | --- |
| Vocal Shortcuts on macOS 15 or later | macOS listens for the phrase, even after Hey Jarvis quits. | Turn off Vocal Shortcuts in System Settings. This affects all system phrases. |
| Local listening, the default on macOS 13 and 14 | Hey Jarvis uses the microphone continuously to recognize an English or Chinese phrase on the Mac. | Pause listening in the menu bar or quit Hey Jarvis. |

Both modes show the microphone indicator. If you switch to local listening from the menu bar, turn off any redundant system trigger. Local listening defaults to “Hey Jarvis”. Its optional spoken hang-up command, `挂断通话`, works only for Dot or Codex calls that Hey Jarvis started and can still match to the original window.

**Pause** in the Hey Jarvis menu bar blocks new Dock and voice calls, cancels pending requests, and persists across restarts. Resume from the same menu. Pausing leaves an active call and macOS voice recognition running.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The build stopped or cannot find uv | Install uv in `~/.local/bin`, `/opt/homebrew/bin`, or `/usr/local/bin`. Reconnect to the internet and rerun `zsh native/build.sh`. |
| A Dock click works but the phrase does nothing | Run the shortcut in Apple Shortcuts. Then check that Vocal Shortcuts is enabled and that the recorded phrase points to the same shortcut. |
| The menu is empty or a click does nothing | Check the [expected client path](voice-providers.md#registered-clients), Accessibility access, and the pause state in the menu bar. |
| A chat opens without audio | Start a call directly in the client. Check sign-in, microphone access, and connection errors. Wait for banners covering the call control to disappear. |
| An update prompts for Keychain access | Check access to the Hey Jarvis Local key for `/usr/bin/codesign`. Limit access to trusted tools. See [signing and updates](../SECURITY.md#signing-and-updates). |

Run `zsh native/build.sh --check` to inspect an existing installation. To build and sign without replacing the installed app, run `zsh native/build.sh --prepare`. This can create a signing key and download dependencies.

Hey Jarvis uses its own identity. The installer leaves older Hey Dot apps, shortcuts, and phrases in place. During updates, it checks for loss of existing Accessibility access and attempts to restore the previous app if necessary.
