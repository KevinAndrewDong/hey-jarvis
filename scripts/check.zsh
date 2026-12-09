#!/bin/zsh -f
# Run from any directory. No real installation, Accessibility, calls or microphone.
set -euo pipefail
cd "${0:A:h:h}"
[[ "$(uname -s)" == Darwin ]] || { print -u2 'The native checks require macOS.'; exit 1; }
out=$(mktemp -d "${TMPDIR:-/tmp}/hey-jarvis-checks.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
for script in native/build.sh native/*.zsh scripts/*.zsh; do /bin/zsh -fn "$script"; done
plutil -lint native/settings/Info.plist native/setup/Call.plist
swiftc -swift-version 5 native/installer/Stop.swift -o "$out/stop"
swiftc -swift-version 5 native/VoicePolicy.swift native/Controls.swift tests/VoicePageCheck.swift -o "$out/VoicePageCheck"
swiftc -swift-version 5 native/VoicePolicy.swift native/Controls.swift tests/ControlChecks.swift -o "$out/ControlChecks"
"$out/ControlChecks"
swiftc -swift-version 5 native/VoicePolicy.swift tests/NativeChecks.swift -o "$out/NativeChecks"
"$out/NativeChecks"
swiftc -swift-version 5 native/{VoicePolicy,Controls,DialerEngine}.swift native/clients/{ClientPolicy,Trust}.swift \
    native/settings/{CallState,Client,QuickCall}.swift tests/PanelChecks.swift -o "$out/PanelChecks"
"$out/PanelChecks"
swiftc -swift-version 5 native/VoicePolicy.swift native/settings/QuickCall.swift native/clients/ClientPolicy.swift tests/QuickCallChecks.swift -o "$out/QuickCallChecks"
"$out/QuickCallChecks"
swiftc -swift-version 5 native/VoicePolicy.swift native/settings/QuickCall.swift native/clients/ClientPolicy.swift tests/ClientChecks.swift -o "$out/ClientChecks"
"$out/ClientChecks"
# Build the app, check setup policy and exercise real signatures in temporary directories.
python3 -B -m unittest -v tests.test_fixed_dialer tests.test_unified tests.test_vocal_shortcuts
