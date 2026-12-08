import AppKit
import Security

struct TrustedClient {
    let path: String
    let bundleID: String
    let teamID: String

    var url: URL { URL(fileURLWithPath: path) }

    private var requirement: SecRequirement? {
        let rule = "anchor apple generic and identifier \"\(bundleID)\" and certificate leaf[subject.OU] = \"\(teamID)\""
        var req: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &req) == errSecSuccess else { return nil }
        return req
    }

    // Check the signed application identity on discovery. Never hash gigabytes
    // of resource files on the Dock menu's main thread.
    var installed: Bool {
        var code: SecStaticCode?
        guard url.resolvingSymlinksInPath().path == path, FileManager.default.fileExists(atPath: path),
              let req = requirement, SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              let code = code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), req) == errSecSuccess
    }

    func matches(_ process: NSRunningApplication) -> Bool {
        var code: SecCode?
        let attrs = [kSecGuestAttributePid as String: process.processIdentifier] as CFDictionary
        guard !process.isTerminated, process.bundleIdentifier == bundleID,
              process.bundleURL?.standardizedFileURL.path == path, let req = requirement,
              SecCodeCopyGuestWithAttributes(nil, attrs, [], &code) == errSecSuccess,
              let code = code else { return false }
        return SecCodeCheckValidity(code, [], req) == errSecSuccess
    }
}

extension VoiceClient {
    private var identity: TrustedClient { TrustedClient(path: path, bundleID: bundleID, teamID: teamID) }
    var url: URL { identity.url }
    var installed: Bool { identity.installed }
    func matches(_ process: NSRunningApplication) -> Bool { identity.matches(process) }

    // Doubao hosts both chat controls and a separate call window in its signed browser.
    func trustedBrowser() -> NSRunningApplication? {
        guard self == .doubao else { return nil }
        let browser = TrustedClient(path: path + "/Contents/Helpers/Doubao Browser.app",
                                    bundleID: bundleID + ".browser", teamID: teamID)
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID)
        guard running.count == 1, let app = running.first, browser.matches(app) else { return nil }
        return app
    }
}
