import AppKit
import ApplicationServices

private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
}

struct Controls {
    private let destination: Destination
    var start: AXUIElement?
    var end: AXUIElement?
    var window: AXUIElement?
    var failure: CodexVoiceFailure?

    init(_ app: NSRunningApplication, destination: Destination, within target: AXUIElement? = nil,
         checkingStart: Bool = false) {
        self.destination = destination
        guard app.bundleIdentifier == "com.openai.codex", !app.isTerminated else { return }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.35)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        guard let value = attribute(root, kAXFocusedWindowAttribute) ?? attribute(root, kAXMainWindowAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return }
        let current = value as! AXUIElement
        if let target = target, !CFEqual(current, target) { return }
        window = current
        (start, end, failure) = Self.scan(current, destination: destination, checkingStart: checkingStart,
                                         attribute: attribute)
    }

    typealias AttributeReader = (AXUIElement, String) -> CFTypeRef?

    static func scan(_ current: AXUIElement, destination: Destination, checkingStart: Bool,
                     attribute: AttributeReader) -> (start: AXUIElement?, end: AXUIElement?, failure: CodexVoiceFailure?) {
        var start: AXUIElement?
        var end: AXUIElement?
        // Inspect the whole renderer. A failure overlay or an existing call
        // takes precedence over Start regardless of traversal order.
        var duplicateStart = false
        var duplicateEnd = false
        let checkFailure = checkingStart && destination == .codex
        var todo = [(current, false)]
        let deadline = ProcessInfo.processInfo.systemUptime + 1.3
        var count = 0
        while let (element, inPage) = todo.popLast() {
            guard count < 2400, ProcessInfo.processInfo.systemUptime < deadline else { return (nil, nil, nil) }
            count += 1
            let role = attribute(element, kAXRoleAttribute) as? String ?? ""
            var scoped = inPage
            if role == "AXWebArea" {
                guard let url = attribute(element, kAXURLAttribute) as? URL,
                      Destination.isClientPage(url) else { continue }
                scoped = true
            }
            if scoped, checkFailure, role == "AXHeading",
               let problem = Self.voiceFailure(heading: element, attribute: attribute) {
                return (nil, nil, problem)
            }
            // The official Dot call control uses aria-pressed. Electron maps
            // this to AXCheckBox / AXToggleButton, including when unpressed.
            let subrole = role == kAXCheckBoxRole ? attribute(element, kAXSubroleAttribute) as? String : nil
            if scoped, VoiceButton.accepts(role: role, subrole: subrole, for: destination) {
                guard attribute(element, kAXEnabledAttribute) as? Bool == true else { continue }
                for key in [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute] {
                    guard let name = attribute(element, key) as? String,
                          let button = VoiceButton(name, for: destination) else { continue }
                    switch button {
                    case .start:
                        duplicateStart = start != nil
                        start = element
                    case .end:
                        duplicateEnd = end != nil
                        end = element
                    }
                    break
                }
            } else if role != kAXStaticTextRole && role != kAXTextAreaRole && role != kAXTextFieldRole,
                      let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] {
                todo.append(contentsOf: children.map { ($0, scoped) })
            }
        }
        guard ProcessInfo.processInfo.systemUptime < deadline else { return (nil, nil, nil) }
        if end != nil { return (nil, duplicateEnd ? nil : end, nil) }
        return (duplicateStart ? nil : start, nil, nil)
    }

    // The error panel overlays an enabled Start button. Only read the detail
    // next to the exact voice failure heading. Never click a generic retry button.
    private static func voiceFailure(heading: AXUIElement, attribute: AttributeReader) -> CodexVoiceFailure? {
        guard [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].contains(where: {
            guard let name = attribute(heading, $0) as? String else { return false }
            return CodexVoiceFailure.matches(name)
        }), let parent = attribute(heading, kAXParentAttribute),
        CFGetTypeID(parent) == AXUIElementGetTypeID(),
        let siblings = attribute(parent as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement],
        siblings.contains(where: { attribute($0, kAXRoleAttribute) as? String == kAXButtonRole }) else { return nil }
        for group in siblings where attribute(group, kAXRoleAttribute) as? String == kAXGroupRole {
            guard let children = attribute(group, kAXChildrenAttribute) as? [AXUIElement] else { continue }
            for text in children where attribute(text, kAXRoleAttribute) as? String == kAXStaticTextRole {
                if let detail = attribute(text, kAXValueAttribute) as? String,
                   CodexVoiceFailure(detail: detail) == .timeout { return .timeout }
            }
        }
        return .other
    }

    func press(_ action: VoiceButton, in app: NSRunningApplication, cancelled: () -> Bool = { false }) -> Bool {
        guard app.bundleIdentifier == "com.openai.codex", !app.isTerminated,
              app.isActive, !cancelled(), let button = action == .start ? start : end else { return false }
        guard action.requiresClick(for: destination) else {
            return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        }
        // Electron can acknowledge AXPress without starting either call.
        // Wait for the hit test to agree with the AX tree. Never retry a click.
        guard let window = window else { return false }
        return Self.clickVisible(button, in: app, window: window, cancelled: cancelled) {
            [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute].contains(where: {
                guard let title = attribute(button, $0) as? String else { return false }
                return VoiceButton(title, for: destination) == action
            })
        }
    }

    // Chromium popup buttons can report their icon or a nested button as the
    // hit. Accept descendants only for a verified popup, never its siblings.
    static func hitMatches(_ hit: AXUIElement, button: AXUIElement, popup: Bool,
                           read: AttributeReader) -> Bool {
        var node = hit
        if CFEqual(node, button) { return true }
        guard popup else { return false }
        for _ in 0..<3 {
            guard let role = read(node, kAXRoleAttribute) as? String,
                  ["AXImage", "AXGroup", "AXButton"].contains(role),
                  let value = read(node, kAXParentAttribute), CFGetTypeID(value) == AXUIElementGetTypeID()
            else { return false }
            node = value as! AXUIElement
            if CFEqual(node, button) { return true }
        }
        return false
    }

    static func clickVisible(_ button: AXUIElement, in app: NSRunningApplication, window: AXUIElement,
                             popup: Bool = false, cancelled: () -> Bool = { false },
                             matches: () -> Bool) -> Bool {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        let system = AXUIElementCreateSystemWide()
        for attempt in 0..<8 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.12) }
            guard !cancelled(), app.isActive, !app.isTerminated,
                  let focused = attribute(root, kAXFocusedWindowAttribute), CFEqual(focused, window),
                  let point = Self.center(button) else { return false }
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
                  let hit = hit, hitMatches(hit, button: button, popup: popup, read: attribute) else { continue }
            guard (attribute(button, kAXEnabledAttribute) as? Bool) == true, matches(),
                  let source = CGEventSource(stateID: .hidSystemState),
                  let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown,
                                     mouseCursorPosition: point, mouseButton: .left),
                  let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp,
                                   mouseCursorPosition: point, mouseButton: .left),
                  !CGEventSource.buttonState(.combinedSessionState, button: .left),
                  app.isActive, !cancelled() else { return false }
            down.setIntegerValueField(.mouseEventClickState, value: 1)
            up.setIntegerValueField(.mouseEventClickState, value: 1)
            down.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.04)
            up.post(tap: .cghidEventTap)
            return true
        }
        return false
    }

    private static func center(_ button: AXUIElement) -> CGPoint? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = attribute(button, kAXPositionAttribute),
              let dimensions = attribute(button, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(dimensions) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { return nil }
        return VoiceButton.clickPoint(in: CGRect(origin: origin, size: size))
    }
}

struct CallResult {
    var message: String
    var window: AXUIElement?
}

func operate(_ action: VoiceButton, in app: NSRunningApplication, destination: Destination,
             ownedWindow: AXUIElement?, cancelled: () -> Bool) -> CallResult {
    var controls = Controls(app, destination: destination)
    for _ in 0..<6 {
        if cancelled() || !app.isActive || controls.end != nil || controls.start != nil { break }
        Thread.sleep(forTimeInterval: 0.38)
        controls = Controls(app, destination: destination)
    }
    if action == .start, controls.end != nil {
        return CallResult(message: "官方通话界面已打开", window: ownedWindow)
    }
    if action == .end {
        guard let owned = ownedWindow, let current = controls.window, CFEqual(current, owned),
              controls.end != nil else {
            return CallResult(message: "未找到原通话，未操作其他窗口", window: ownedWindow)
        }
    }
    guard !cancelled(), controls.press(action, in: app, cancelled: cancelled) else {
        if action.requiresClick(for: destination), (action == .start ? controls.start : controls.end) != nil {
            return CallResult(message: "请让 " + destination.rawValue + " 通话按钮保持可见后重试", window: ownedWindow)
        }
        let hint = destination == .dot ? "未找到 Dot 通话按钮，请检查是否已选好 Dot" : "未找到 Codex 语音按钮，请检查客户端和授权"
        return CallResult(message: hint, window: ownedWindow)
    }
    let startingCodex = destination == .codex && action == .start
    let deadline = ProcessInfo.processInfo.systemUptime + (startingCodex ? 12.0 : 3.5)
    while ProcessInfo.processInfo.systemUptime < deadline {
        Thread.sleep(forTimeInterval: 0.45)
        if cancelled() || !app.isActive { break }
        let updated = Controls(app, destination: destination, within: controls.window, checkingStart: startingCodex)
        if let failure = updated.failure {
            return CallResult(message: failure.message, window: nil)
        }
        if updated.window == nil { break }
        if action == .start, updated.end != nil {
            return CallResult(message: "官方通话界面已打开", window: controls.window)
        }
        if action == .end, updated.start != nil {
            return CallResult(message: "已退出通话界面，继续待机", window: nil)
        }
    }
    if destination == .dot {
        return CallResult(message: action == .start ? "尚未确认拨通，请查看 Dot 界面" : "尚未确认挂断，请查看 Dot 界面",
                          window: ownedWindow)
    }
    return CallResult(message: action == .start ? "尚未确认接通，请查看 Codex 语音界面" : "尚未确认挂断，请查看 Codex 语音界面",
                      window: action == .start ? nil : ownedWindow)
}
