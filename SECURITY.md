# Security and privacy

**Keep private call links, personal shortcuts, recordings, chats, account details, preferences, and raw logs out of public issues and pull requests.** Replace sensitive values with placeholders.

## Report a vulnerability

Use **Security → Report a vulnerability** on GitHub when private reporting is available. Otherwise, ask the maintainer for a private contact channel without posting details of the vulnerability.

## Permissions and data

- **Accessibility.** The Hey Jarvis app uses this permission for setup and call controls. You approve system permissions, confirm shortcut imports, and record your phrase yourself.
- **Microphone.** Local listening uses the microphone continuously. In system mode, macOS handles the phrase and can keep listening after the app quits. Each voice client manages its own microphone access and conversation data.
- **Call links.** The shortcut contains a random identifier for the default call action on this Mac. Anyone with the link may be able to trigger a call on that Mac. The identifier lives in app preferences and the shortcut. Copying a link places it on the clipboard. Shortcuts may sync to other devices.
- **Client identity.** Hey Jarvis checks the expected client path, bundle ID, and signing team. It registers the `heyjarvis` URL scheme and rejects extra parameters, multiple links, and legacy call links.

## Replace an exposed call link

Deleting a shortcut alone leaves the link valid. To invalidate it, rotate its identifier.

1. Pause calls in the menu bar, end any active call in the client, and quit Hey Jarvis completely. The pause setting survives a restart.
2. Run the following command only if you need to invalidate the existing link.

   ```sh
   defaults delete local.heyjarvis.launcher shortcutID.default
   ```

3. Reopen Hey Jarvis and keep calls paused. Under **Settings → Advanced**, copy the new default call link.
4. Replace the URL in the shortcut’s **Open URLs** action. Check any synced copies, then resume calls from the menu bar.

Routine updates and assistant changes keep the existing link.

## Signing and updates

Build from trusted source. The first installation creates a self-signed **Hey Jarvis Local** certificate for `local.heyjarvis.launcher` and stores a non-exportable private key in the login keychain. macOS may ask you to authorize `/usr/bin/codesign`. The installer leaves the system trust roots unchanged.

Any code that can invoke an authorized signing tool could misuse that identity. Keep access restricted. Run unfamiliar build scripts in isolation and keep real accounts and signing credentials out of public CI.

Keep the original key and `~/Library/Application Support/Hey Jarvis/signing.der`. The installer checks the certificate, bundle structure, and signing requirements in both directions before an update. A missing key or expired certificate blocks upgrades. The certificate lasts ten years. Backups live in the `Backups/` folder beside the certificate record.

The signing identity belongs to this Mac. Share source code only. Before distributing a built app, review the [third-party terms](THIRD_PARTY.md), including the model and lexicon, and use a suitable distribution identity.
