import AppKit
import ApplicationServices

// This optional, read-only observation never
// asks macOS for permission or navigates away from the user's current window.
enum Client {
    static let id = "com.openai.codex"
    static let path = "/Applications/ChatGPT.app"
    static let identity = TrustedClient(path: path, bundleID: id, teamID: "2DC432GLL2")
    static var installed: Bool { identity.installed }

    static func dot() -> Availability {
        let clients = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        guard clients.count == 1, let client = clients.first,
              identity.matches(client) else { return .unknown }
        return visibleDot(client) ?? .unknown
    }

    private static func visibleDot(_ client: NSRunningApplication) -> Availability? {
        guard AXIsProcessTrusted(), !client.isHidden else { return nil }
        let root = AXUIElementCreateApplication(client.processIdentifier)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.55
        var incomplete = false
        func get(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard !incomplete, remaining > 0,
                  AXUIElementSetMessagingTimeout(element, Float(min(0.12, remaining))) == .success else {
                incomplete = true
                return nil
            }
            var value: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
            if result == .cannotComplete || result == .invalidUIElement { incomplete = true }
            guard result == .success else { return nil }
            return value
        }
        guard let window = get(root, kAXMainWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        var nodes: [(AXUIElement, Bool, Int?)] = [(window as! AXUIElement, false, nil)]
        var index = 0
        var screen = DotScreen()
        while let (element, inClient, parent) = nodes.popLast() {
            index += 1
            guard !incomplete, index <= 2400, ProcessInfo.processInfo.systemUptime < deadline else { return .unknown }
            let role = get(element, kAXRoleAttribute) as? String ?? ""
            if [kAXStaticTextRole, kAXTextAreaRole, kAXTextFieldRole].contains(role) { continue }
            var scoped = inClient
            if role == "AXWebArea" {
                guard let url = get(element, kAXURLAttribute) as? URL,
                      Destination.isClientPage(url) else { continue }
                scoped = true
            }
            if scoped && ["AXHeading", kAXCheckBoxRole, kAXButtonRole].contains(role) {
                let subrole = role == kAXCheckBoxRole ? get(element, kAXSubroleAttribute) as? String : nil
                let enabled = get(element, kAXEnabledAttribute) as? Bool == true
                for key in [kAXTitleAttribute, kAXDescriptionAttribute, role == "AXHeading" ? kAXValueAttribute : kAXHelpAttribute] {
                    guard let label = get(element, key) as? String else { continue }
                    screen.observe(group: parent, role: role, subrole: subrole, label: label, enabled: enabled)
                }
            }
            for child in get(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                nodes.append((child, scoped, scoped && role == kAXGroupRole ? index : nil))
            }
        }
        if screen.result == .absent {
            // A hidden or stale empty page must never redirect a call. Dock
            // activation can take focus, so compare geometry instead of focus.
            let element = window as! AXUIElement
            var origin = CGPoint.zero, size = CGSize.zero
            guard !client.isHidden, !client.isTerminated,
                  let current = get(root, kAXMainWindowAttribute), CFEqual(current, window),
                  get(element, kAXMinimizedAttribute) as? Bool == false,
                  let p = get(element, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
                  let s = get(element, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID(),
                  AXValueGetValue(p as! AXValue, .cgPoint, &origin),
                  AXValueGetValue(s as! AXValue, .cgSize, &size),
                  let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
                    as? [[String: Any]] else { return .unknown }
            let frames = windows.compactMap { info -> CGRect? in
                guard info[kCGWindowOwnerPID as String] as? pid_t == client.processIdentifier,
                      info[kCGWindowLayer as String] as? Int == 0,
                      let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
                return CGRect(dictionaryRepresentation: bounds)
            }
            guard DotEvidence.visible(CGRect(origin: origin, size: size), onScreen: frames) else { return .unknown }
        }
        return incomplete || ProcessInfo.processInfo.systemUptime >= deadline ? .unknown : screen.result
    }
}

func providers(dot: Availability = .unknown) -> [VoiceProvider<CallTarget>] {
    registeredProviders(chatGPT: Client.installed, dot: dot, clients: VoiceClient.allCases.filter { $0.installed })
}
