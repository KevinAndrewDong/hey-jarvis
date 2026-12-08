import AppKit
import ApplicationServices

// Only the focused first-party chat may supply a call button. Never traverse
// transcript text, editable fields, links, or foreign frames for a match.
final class ClientControls {
    let client: VoiceClient
    let process: NSRunningApplication
    private let root: AXUIElement
    private var browser: NSRunningApplication?
    private var deadline = 0.0
    private var incomplete = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ client: VoiceClient, process: NSRunningApplication) {
        self.client = client
        self.process = process
        root = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private func get(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
        guard !incomplete, now < deadline, AXUIElementSetMessagingTimeout(node, 0.15) == .success else {
            incomplete = true
            return nil
        }
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(node, key as CFString, &value)
        if result == .cannotComplete || result == .invalidUIElement { incomplete = true }
        return result == .success ? value : nil
    }

    private func focusedWindow() -> AXUIElement? {
        guard let window = get(root, kAXFocusedWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return (window as! AXUIElement)
    }

    // The Agents Window and editor share a workbench URL. Bind the voice
    // action to the agent composer, including the last check before AXPress.
    private func cursorComposer(_ button: AXUIElement, area: AXUIElement) -> Bool {
        guard get(button, kAXRoleAttribute) as? String == "AXButton",
              get(button, kAXDescriptionAttribute) as? String == "Start voice chat",
              (get(button, "AXDOMClassList") as? [String])?.contains("ui-prompt-input-submit-button") == true
        else { return false }
        var node = button
        var agentPanel = false
        for depth in 0..<16 {
            guard let parent = get(node, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID()
            else { return false }
            node = parent as! AXUIElement
            if CFEqual(node, area) { return agentPanel }
            guard get(node, kAXRoleAttribute) as? String == "AXGroup" else { return false }
            let classes = get(node, "AXDOMClassList") as? [String] ?? []
            if depth == 0 && !classes.contains("ui-prompt-input__container") { return false }
            if classes.contains("agent-panel") { agentPanel = true }
        }
        return false
    }

    private func observe(_ node: AXUIElement, area: AXUIElement, in screen: inout ClientScreen) -> Bool {
        let labels = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].compactMap {
            get(node, $0) as? String
        }
        if client == .cursor,
           labels.contains(where: { client.isStart($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }),
           !cursorComposer(node, area: area) {
            return false
        }
        let selected = (get(node, kAXValueAttribute) as? NSNumber)?.boolValue == true ||
            (get(node, kAXSelectedAttribute) as? Bool == true)
        return screen.observe(labels, enabled: get(node, kAXEnabledAttribute) as? Bool == true, selected: selected)
    }

    // The blank and existing chat layouts wrap the same header popup in
    // different numbers of groups. Other “更多” buttons belong to messages.
    private func inChatHeader(_ popup: AXUIElement) -> Bool {
        var node = popup
        for _ in 0..<3 {
            guard let parent = get(node, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID()
            else { return false }
            node = parent as! AXUIElement
            guard get(node, kAXRoleAttribute) as? String == "AXGroup" else { return false }
            if (get(node, "AXDOMClassList") as? [String])?.contains("h-header-height") == true { return true }
        }
        return false
    }

    private func observePopup(_ node: AXUIElement, in screen: inout ClientScreen) -> Bool {
        let names = [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { get(node, $0) as? String }
        guard names.contains("更多"), let role = get(node, kAXRoleAttribute) as? String else { return false }
        return screen.observeMore(role: role, names: names, header: inChatHeader(node),
                                  enabled: get(node, kAXEnabledAttribute) as? Bool == true)
    }

    struct Match {
        let window, area, button: AXUIElement
        let address: URL
    }

    // Inspect only the origins of top-level web areas. No call title, chat
    // contents, or window dimensions are needed to recognize the voice panel.
    private func browserHasCall(_ app: NSRunningApplication) -> Bool {
        let browserRoot = AXUIElementCreateApplication(app.processIdentifier)
        guard var pending = get(browserRoot, kAXWindowsAttribute) as? [AXUIElement] else {
            incomplete = true
            return false
        }
        var remaining = 256
        while let node = pending.popLast() {
            guard !incomplete, remaining > 0 else { incomplete = true; return false }
            remaining -= 1
            if get(node, kAXRoleAttribute) as? String == "AXWebArea" {
                if let url = get(node, kAXURLAttribute) as? URL, client.page(url.absoluteString) == .voice {
                    return true
                }
                continue
            }
            pending.append(contentsOf: get(node, kAXChildrenAttribute) as? [AXUIElement] ?? [])
        }
        return false
    }

    func scan(until limit: Double) -> (ClientScreen.Action, Match?) {
        deadline = min(now + 2.0, limit)
        incomplete = false
        if client == .doubao {
            browser = client.trustedBrowser()
            guard let browser else { return (.wait, nil) }
            if browserHasCall(browser) { return (.ongoing, nil) }
        }
        guard let window = focusedWindow() else { return (.wait, nil) }
        var stack: [(AXUIElement, AXUIElement?, URL?)] = [(window, nil, nil)]
        var screen = ClientScreen(client: client)
        var match: Match?, popup: Match?
        var count = 0
        while let (node, parentArea, parentURL) = stack.popLast() {
            count += 1
            guard !incomplete, now < deadline, count <= 3000 else { return (.wait, nil) }
            guard let role = get(node, kAXRoleAttribute) as? String else { continue }
            if ["AXStaticText", "AXTextField", "AXTextArea", "AXLink", "AXImage"].contains(role) { continue }
            var area = parentArea, address = parentURL
            if role == "AXWebArea" {
                if client == .cursor && parentArea != nil { continue }
                guard let url = get(node, kAXURLAttribute) as? URL else { continue }
                switch client.page(url.absoluteString) {
                case .login: return (.login, nil)
                case .voice: return (.ongoing, nil)
                case .chat: area = node; address = url
                case .other:
                    // Claude wraps claude.ai in the signed app's local renderer.
                    guard client == .claude, parentArea == nil, url.isFileURL,
                          url.path.hasPrefix(client.path + "/") else { continue }
                }
            }
            if let area = area, let address = address, ["AXButton", "AXCheckBox"].contains(role),
               observe(node, area: area, in: &screen) {
                match = Match(window: window, area: area, button: node, address: address)
            }
            if client == .doubao, role == "AXPopUpButton", let area, let address,
               observePopup(node, in: &screen) {
                popup = Match(window: window, area: area, button: node, address: address)
            }
            for child in get(node, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                stack.append((child, area, address))
            }
        }
        guard !incomplete, now < deadline else { return (.wait, nil) }
        switch screen.action {
        case .menu: return (.menu, popup)
        case .press: return (.press, match)
        default: return (screen.action, nil)
        }
    }

    private func current(_ match: Match) -> Bool {
        var pid: pid_t = 0
        guard browser?.isTerminated != true, AXUIElementGetPid(match.button, &pid) == .success,
              client.acceptsControl(owner: pid, primary: process.processIdentifier,
                                    verifiedBrowser: browser?.processIdentifier),
              let window = focusedWindow(), CFEqual(window, match.window),
              get(match.area, kAXURLAttribute) as? URL == match.address else { return false }
        return process.isActive && !incomplete && now < deadline
    }

    // Radix renders the menu outside the toolbar. Follow only the popup's own
    // AX link, never a menu in the transcript or another application window.
    private func callItem(_ popup: AXUIElement) -> AXUIElement? {
        guard let links = get(popup, "AXLinkedUIElements") as? [AXUIElement], links.count == 1,
              let menu = links.first, get(menu, kAXRoleAttribute) as? String == "AXMenu",
              get(menu, kAXTitleAttribute) as? String == "更多",
              let children = get(menu, kAXChildrenAttribute) as? [AXUIElement], children.count <= 32
        else { return nil }
        let items = children.map {
            DoubaoMenu.Item(role: get($0, kAXRoleAttribute) as? String ?? "",
                            title: get($0, kAXTitleAttribute) as? String ?? "",
                            enabled: get($0, kAXEnabledAttribute) as? Bool == true)
        }
        return DoubaoMenu.index(items).map { children[$0] }
    }

    // A press that times out might already have reached the client. Do not retry.
    func pressOnce(_ match: Match, action: ClientScreen.Action, cancelled: () -> Bool) -> Bool {
        var check = ClientScreen(client: client)
        guard client.matches(process), current(match) else { return false }
        if action == .press {
            guard observe(match.button, area: match.area, in: &check), check.action == .press,
                  current(match), !cancelled() else { return false }
            return AXUIElementPerformAction(match.button, kAXPressAction as CFString) == .success
        }
        guard action == .menu, client == .doubao, observePopup(match.button, in: &check),
              let expanded = get(match.button, kAXExpandedAttribute) as? Bool, current(match) else { return false }
        if !expanded {
            // The Doubao header opens on pointer down. AXPress alone leaves it closed.
            let opened = Controls.clickVisible(match.button, in: process, window: match.window, popup: true, cancelled: cancelled) {
                var fresh = ClientScreen(client: self.client)
                return self.observePopup(match.button, in: &fresh) &&
                    self.get(match.button, kAXExpandedAttribute) as? Bool == false && self.current(match)
            }
            guard opened else { return false }
        }
        // The first render of an existing chat can omit 打电话. Poll only
        // the linked menu, never repeat either pointer action.
        deadline = now + 4
        var sawOpen = expanded
        while !cancelled(), current(match) {
            guard let open = get(match.button, kAXExpandedAttribute) as? Bool else { return false }
            if sawOpen && !open { return false }
            sawOpen = open
            if open, let item = callItem(match.button) {
                let call = Match(window: match.window, area: match.area, button: item, address: match.address)
                guard current(call) else { return false }
                // Chromium can acknowledge AXPress while leaving the menu open.
                // Require the exact item under the pointer and in the same menu.
                return Controls.clickVisible(item, in: process, window: match.window, cancelled: cancelled) {
                    guard self.get(match.button, kAXExpandedAttribute) as? Bool == true,
                          let fresh = self.callItem(match.button), CFEqual(fresh, item) else { return false }
                    return self.current(call)
                }
            }
            Thread.sleep(forTimeInterval: 0.08)
        }
        return false
    }
}
