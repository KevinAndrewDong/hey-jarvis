import AppKit
import ApplicationServices

struct SetupError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum MacApp: String {
    case shortcuts = "com.apple.shortcuts"
    case settings = "com.apple.systempreferences"

    var url: URL {
        URL(fileURLWithPath: self == .shortcuts
            ? "/System/Applications/Shortcuts.app" : "/System/Applications/System Settings.app")
    }

    func open(_ link: URL) async throws {
        try Task.checkCancellation()
        let app = try await NSWorkspace.shared.open([link], withApplicationAt: url, configuration: .init())
        guard app.bundleURL?.standardizedFileURL.path == url.path else {
            throw SetupError("系统应用位置异常，已停止设置。")
        }
    }

    func windows() throws -> [Element] {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: rawValue)
        if apps.isEmpty { return [] }
        guard let app = apps.only, app.bundleURL?.standardizedFileURL.path == url.path,
              let windows = Element(AXUIElementCreateApplication(app.processIdentifier))
                .attribute("AXWindows") as? [AXUIElement] else {
            throw SetupError("无法核对系统窗口，请关闭未完成的导入后重试。")
        }
        return windows.map(Element.init)
    }

    func window() -> Element? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == rawValue,
              app.bundleURL?.standardizedFileURL.path == url.path else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 1)
        guard let w = (Element(root).attribute("AXWindows") as? [AXUIElement])?.first else { return nil }
        let result = Element(w)
        if self == .settings && !["Vocal Shortcuts", "人声快捷指令", "人聲快速指令"].contains(result.title) { return nil }
        return result
    }
}

// Work only in the foreground Apple window. No global keystrokes, simulated speech or
// permission dialog actions. Check the original window again before every mutation.
struct Element {
    private let element: AXUIElement
    init(_ element: AXUIElement) { self.element = element }
    func attribute(_ name: String) -> AnyObject? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }
    var role: String { attribute("AXRole") as? String ?? "" }
    var title: String { attribute("AXTitle") as? String ?? "" }
    var id: String { attribute("AXIdentifier") as? String ?? "" }
    var value: String { attribute("AXValue") as? String ?? "" }
    var labels: [String] { [title, attribute("AXDescription") as? String ?? "", value] }
    var children: [Element] { (attribute("AXChildren") as? [AXUIElement] ?? []).map(Element.init) }
    var sheets: [Element] { children.filter { $0.role == "AXSheet" } }
    var enabled: Bool { attribute("AXEnabled") as? Bool != false }
    func same(_ other: Element) -> Bool { CFEqual(element, other.element) }

    func descendants(depth: Int = 20) -> [Element] {
        var result = [Element]()
        func append(_ node: Element, _ remaining: Int) {
            guard remaining > 0, result.count < 900 else { return }
            result.append(node)
            for child in node.children { append(child, remaining - 1) }
        }
        append(self, depth)
        return result.count == 900 ? [] : result
    }

    func button(_ names: [String]) -> Element? {
        descendants().filter { node in
            node.role == "AXButton" && node.labels.contains(where: names.contains)
        }.only
    }

    private func belongs(to window: Element) -> Bool {
        var node = self
        for _ in 0..<26 {
            guard let parent = node.attribute("AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return false }
            node = Element(parent as! AXUIElement)
            if node.same(window) { return true }
        }
        return false
    }

    private func check(_ app: MacApp, _ window: Element) throws {
        try Task.checkCancellation()
        guard let current = app.window(), current.same(window), enabled,
              belongs(to: window) else {
            throw SetupError("窗口已切换，请回到向导重试。")
        }
    }

    func press(_ app: MacApp, in window: Element, awaitingSheet: Bool = false) throws {
        try check(app, window)
        let result = AXUIElementPerformAction(element, "AXPress" as CFString)
        guard result == .success || (awaitingSheet && result == .cannotComplete) else {
            throw SetupError("系统没有接受操作，请检查当前窗口后重试。")
        }
    }

    func fill(_ text: String, in window: Element, app: MacApp) throws {
        try check(app, window)
        guard role == "AXTextField", attribute("AXValue") as? String == "",
              AXUIElementSetAttributeValue(element, "AXValue" as CFString, text as CFString) == .success,
              value == text else { throw SetupError("无法安全填写空白字段，已停止设置。") }
    }

    var top: CGFloat? {
        guard let point = attribute("AXPosition"), CFGetTypeID(point) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        guard AXValueGetValue(point as! AXValue, .cgPoint, &position) else { return nil }
        return position.y
    }

    // On macOS 15 the picker buttons do not expose AXSelected. A selected
    // label changes its foreground color. Compare with the unselected label
    // in this sheet to accommodate light mode, dark mode and accent colors.
    var labelColor: CGColor? {
        guard let label = attribute("AXAttributedDescription") as? NSAttributedString, label.length > 0,
              let color = label.attribute(.init("AXForegroundColor"), at: 0, effectiveRange: nil),
              CFGetTypeID(color as CFTypeRef) == CGColor.typeID else { return nil }
        return (color as! CGColor)
    }

    func isImport(_ name: String) -> Bool {
        guard title.isEmpty else { return false }
        let nodes = descendants(depth: 5)
        return nodes.filter { $0.role == "AXHeading" && $0.labels.contains(name) }.count == 1 &&
               nodes.filter { $0.role == "AXButton" && $0.labels.contains(name) }.count == 1
    }

    // AX enumerates these actions in reverse on some versions. Validate
    // visual order and the direct input of Open URLs, with no variable steps.
    func validateEditor(_ expected: URL) -> Bool {
        let prefix = "editor.action.is.workflow.actions."
        guard let editor = descendants(depth: 4).filter({ $0.id == "editor.content" }).only else { return false }
        let actions = editor.descendants().filter { $0.id.hasPrefix("editor.action.") }
        guard actions.count == 2, let y0 = actions[0].top, let y1 = actions[1].top, y0 != y1 else { return false }
        let ordered = y0 < y1 ? actions : Array(actions.reversed())
        let names = ordered.map { String($0.id.dropFirst($0.id.hasPrefix(prefix) ? prefix.count : 0)) }
        let inputs = ordered[0].children.filter { $0.role == "AXButton" && $0.id != "xmark" }
        guard !inputs.isEmpty, inputs.allSatisfy({ !$0.labels.allSatisfy(\.isEmpty) }) else { return false }
        let values = inputs.flatMap { Set($0.labels.filter { !$0.isEmpty }) }
        return SetupPolicy.validActions(names, values: values, expected: expected.absoluteString)
    }

    // macOS 15 exposes each action as two consecutive labels followed by its detail button.
    // An incomplete or unfamiliar list must not be interpreted as an empty installation.
    func voicePage() -> VoicePage? {
        guard sheets.isEmpty else { return nil }
        let nodes = descendants()
        if let add = nodes.filter({ $0.role == "AXButton" && $0.id == "AX_ADAPTIVE_VOICE_SHORTCUTS_ADD" }).only {
            guard let toggle = nodes.filter({ $0.id == "AX_ADAPTIVE_VOICE_SHORTCUTS" && $0.role == "AXCheckBox" }).only,
                  let active = toggle.attribute("AXValue") as? NSNumber else { return nil }
            let groups = nodes.filter { $0.role == "AXGroup" }.map { $0.children }.filter { children in
                children.contains { $0.role == "AXButton" && $0.labels.contains(where: ["Show Detail", "显示详细信息", "显示详情", "顯示詳細資訊"].contains) }
            }
            guard let items = groups.only, !items.isEmpty, items.count % 3 == 0 else { return nil }
            var rows = [VoiceRow]()
            for i in stride(from: 0, to: items.count, by: 3) {
                guard items[i].role == "AXStaticText", items[i+1].role == "AXStaticText",
                      items[i+2].role == "AXButton", !items[i].value.isEmpty, !items[i+1].value.isEmpty else { return nil }
                rows.append(VoiceRow(phrase: items[i].value, action: items[i+1].value))
            }
            return VoicePage(rows: rows, add: add, active: active.boolValue)
        }
        guard !nodes.contains(where: { $0.id == "AX_ADAPTIVE_VOICE_SHORTCUTS" }),
              let setup = nodes.filter({ $0.role == "AXButton" && $0.id == "AX_ADAPTIVE_VOICE_SHORTCUTS_ONBOARDING" }).only
        else { return nil }
        return VoicePage(rows: [], add: setup, active: false)
    }
}

struct VoicePage {
    let rows: [VoiceRow]
    let add: Element
    let active: Bool
}

extension Array {
    var only: Element? { count == 1 ? first : nil }
}
