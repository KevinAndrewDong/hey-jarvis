import AppKit
import Security
import CryptoKit

let workspace = NSWorkspace.shared
let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Hey Jarvis")

// One private preferences domain for settings and the built-in dialer.
let identifier = "local.heyjarvis.launcher"

func isPinned() -> Bool {
    let pin = support.appendingPathComponent("signing.der")
    guard let values = try? pin.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
          values.isRegularFile == true, values.isSymbolicLink == false,
          let cert = try? Data(contentsOf: pin) else { return false }
    let hash = Insecure.SHA1.hash(data: cert).map { String(format: "%02x", $0) }.joined()
    let rule = #"identifier "local.heyjarvis.launcher" and certificate leaf = H"\#(hash)""#
    var code: SecCode?
    var requirement: SecRequirement?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code = code,
          SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
          let requirement = requirement else { return false }
    return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
}

func readState(verified: Bool) -> CallState {
    let preferences = UserDefaults.standard.persistentDomain(forName: identifier) ?? [:]
    let running = NSRunningApplication.current.bundleIdentifier == Bundle.main.bundleIdentifier
    let status = (try? String(contentsOf: support.appendingPathComponent("status.txt"), encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return CallState(verified: verified, running: running, supported: CallState.supportsVocalShortcuts,
                     status: status, preferences: preferences)
}
