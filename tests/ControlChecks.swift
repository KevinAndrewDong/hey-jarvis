import ApplicationServices
import Foundation

// Only use AX handles as opaque identifiers. All attributes come from this fixture.
@main struct ControlChecks {
    static func main() {
        var attributes: [AXUIElement: [String: AnyObject]] = [:]
        func node(_ role: String, _ title: String = "", children: [AXUIElement] = []) -> AXUIElement {
            let id = AXUIElementCreateApplication(pid_t(1000 + attributes.count))
            attributes[id] = [kAXRoleAttribute: role as NSString,
                              kAXEnabledAttribute: NSNumber(value: true),
                              kAXTitleAttribute: title as NSString,
                              kAXValueAttribute: title as NSString,
                              kAXChildrenAttribute: children as NSArray]
            for child in children { attributes[child]?[kAXParentAttribute] = id }
            return id
        }
        func scan(_ children: [AXUIElement], _ checking: Bool = true, _ route: Destination = .codex)
            -> (start: AXUIElement?, end: AXUIElement?, failure: CodexVoiceFailure?) {
            let page = node("AXWebArea", children: children)
            attributes[page]?[kAXURLAttribute] = NSURL(string: "app://-/index.html")!
            let window = node("AXWindow", children: [page])
            return Controls.scan(window, destination: route, checkingStart: checking) { attributes[$0]?[$1] }
        }
        func panel(_ detail: String, heading: String = "无法启动语音聊天") -> AXUIElement {
            node("AXGroup", children: [
                node("AXHeading", heading),
                node("AXGroup", children: [node("AXStaticText", detail)]),
                node("AXButton", "重试")
            ])
        }
        let icon = node("AXImage")
        let nested = node("AXButton", "更多", children: [icon])
        let popup = node("AXPopUpButton", "更多", children: [nested])
        let other = node("AXPopUpButton", "更多")
        let reader: Controls.AttributeReader = { attributes[$0]?[$1] }
        let dial = node("AXMenuItem", "打电话")
        let speak = node("AXMenuItem", "开启自动播报")
        precondition(Controls.hitMatches(dial, button: dial, popup: false, read: reader))
        precondition(!Controls.hitMatches(speak, button: dial, popup: false, read: reader))
        precondition(Controls.hitMatches(popup, button: popup, popup: false, read: reader))
        precondition(!Controls.hitMatches(icon, button: popup, popup: false, read: reader))
        precondition(Controls.hitMatches(icon, button: popup, popup: true, read: reader))
        precondition(!Controls.hitMatches(icon, button: other, popup: true, read: reader))
        let link = node("AXLink")
        let wrapped = node("AXPopUpButton", "更多", children: [link])
        precondition(!Controls.hitMatches(link, button: wrapped, popup: true, read: reader))
        let start = node("AXButton", "开始语音聊天")
        let end = node("AXButton", "End voice chat")
        for checking in [false, true] {
            for order in [[end, start], [start, end]] {
                let result = scan(order, checking)
                precondition(result.start == nil && result.end == end, "Ongoing call must win")
            }
        }
        precondition(scan([start, node("AXButton", "Start voice chat")]).start == nil)
        precondition(scan([end, node("AXButton", "End voice chat")]).end == nil)
        let foreign = node("AXWebArea", children: [start])
        attributes[foreign]?[kAXURLAttribute] = NSURL(string: "https://example.invalid/")!
        precondition(scan([foreign]).start == nil)
        let window = node("AXWindow", children: [start])
        precondition(Controls.scan(window, destination: .codex, checkingStart: false, attribute: reader).start == nil)
        precondition(scan(Array(repeating: node("AXGroup"), count: 2401) + [start]).start == nil)
        let timeout = panel("语音聊天启动时间过长")
        for button in [start, end] {
            for children in [[button, timeout], [timeout, button]] {
                let result = scan(children)
                precondition(result.failure == .timeout, "A voice error must win in either traversal order")
                precondition(result.start == nil && result.end == nil)
            }
        }
        precondition(scan([panel("其他原因"), end]).failure == .other)
        precondition(scan([start]).start == start)
        precondition(scan([end]).end == end)
        precondition(scan([start, panel("语音聊天启动时间过长", heading: "普通标题")]).start == start)
        precondition(scan([end, node("AXTextArea", children: [timeout])]).end == end)
        precondition(scan([start, timeout], false).start == start)
        let dot = node("AXButton", "开始通话")
        precondition(scan([dot, timeout], true, .dot).start == dot)
        precondition(scan([node("AXButton", "重试")]).start == nil)
        print("PASS Codex startup errors, both node orders, normal controls and Dot")
    }
}
