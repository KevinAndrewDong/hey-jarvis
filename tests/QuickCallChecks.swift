import Foundation
import CoreServices

@main
struct QuickCallChecks {
    static func main() {
        let ready = VoiceProvider(id: "codex", name: "Codex", availability: .available, action: "b")
        func first(_ availability: Availability) -> VoiceProvider<String> {
            VoiceProvider(id: "dot", name: "Dot", availability: availability, action: "a")
        }
        let third = VoiceProvider(id: "third", name: "Third", availability: .available, action: "c")
        func pick(_ items: [VoiceProvider<String>], _ preference: String = "") -> String? {
            preferredCall(items, preference: preference)?.action
        }
        precondition(pick([first(.available), ready]) == "a")
        precondition(pick([first(.absent), ready]) == "b")
        precondition(pick([first(.unknown), ready]) == "a", "Unknown first provider must dial directly")
        precondition(pick([ready, first(.available)]) == "b")
        precondition(pick([first(.unknown)]) == "a")
        let secondUnknown = VoiceProvider(id: "second", name: "Second", availability: .unknown, action: "d")
        precondition(pick([first(.absent), secondUnknown, third]) == "d")
        precondition(pick([first(.absent), third]) == "c")
        precondition(pick([]) == nil && pick([first(.absent)]) == nil)
        precondition(pick([first(.unknown), ready], "dot") == "a")
        precondition(pick([first(.available), ready], "codex") == "b")
        precondition(pick([first(.absent), ready], "dot") == nil)
        precondition(pick([first(.available), ready], "removed") == nil)
        let domain = "test.heyjarvis." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let selection = AssistantSelection(defaults: defaults)
        let link = ShortcutLinks(defaults: defaults).url
        precondition(AssistantSelection.hint(id: "", installed: []) == "未找到支持的助手")
        precondition(AssistantSelection.hint(id: "", installed: ["dot"]) == "正在选择…")
        precondition(AssistantSelection.hint(id: "dot", installed: ["codex"]) == "已选助手不可用，请改选")
        precondition(AssistantSelection.hint(id: "dot", installed: ["dot"]) == nil)
        precondition(selection.resolve([VoiceProvider<String>]()) == nil && selection.id.isEmpty)
        precondition(selection.resolve([first(.absent), ready])?.id == "codex")
        precondition(defaults.string(forKey: "preferredVoiceAssistant") == "codex")
        let reopened = AssistantSelection(defaults: defaults)
        precondition(reopened.resolve([first(.available), ready])?.id == "codex")
        precondition(!selection.select("dot", from: [ready]) && selection.id == "codex")
        precondition(!selection.select("dot", from: [first(.absent), ready]))
        precondition(selection.select("dot", from: [first(.unknown), ready]))
        precondition(reopened.resolve([ready]) == nil && reopened.id == "dot")
        precondition(reopened.resolve([first(.available), ready])?.id == "dot")
        precondition(ShortcutLinks(defaults: defaults).url == link)
        defaults.set("", forKey: "preferredVoiceAssistant")
        precondition(selection.resolve([third])?.id == "third")
        precondition(selection.resolve([ready, third])?.id == "third")
        precondition(DotEvidence.emptyHeading("You don’t have any Dots yet"))
        precondition(!DotEvidence.emptyHeading("Create a Dot"))
        precondition(!DotEvidence.emptyHeading("No Dots found"))
        let frame = CGRect(x: 10, y: 80, width: 640, height: 480)
        precondition(DotEvidence.visible(frame, onScreen: [frame]))
        precondition(!DotEvidence.visible(frame, onScreen: []))
        precondition(!DotEvidence.visible(frame, onScreen: [frame, frame]))
        precondition(!DotEvidence.visible(frame, onScreen: [frame.offsetBy(dx: 20, dy: 0)]))
        precondition(!DotEvidence.visible(.zero, onScreen: [.zero]))
        var visible = DotScreen()
        visible.observe(group: 1, role: "AXHeading", subrole: nil, label: "你还没有 Dot", enabled: true)
        precondition(visible.result == .unknown)
        visible.observe(group: 1, role: "AXButton", subrole: nil, label: "创建 Dot", enabled: true)
        precondition(visible.result == .absent)
        visible.observe(group: 1, role: "AXCheckBox", subrole: "AXToggleButton", label: "Start call", enabled: false)
        precondition(visible.result == .unknown)
        var selected = DotScreen()
        selected.observe(group: nil, role: "AXButton", subrole: nil, label: "Start call", enabled: true)
        precondition(selected.result == nil)
        selected.observe(group: nil, role: "AXCheckBox", subrole: "AXToggleButton", label: "Start call", enabled: true)
        precondition(selected.result == .available)
        selected.observe(group: nil, role: "AXButton", subrole: nil, label: "Hang up", enabled: true)
        precondition(selected.result == .unknown)
        var split = DotScreen()
        split.observe(group: 10, role: "AXHeading", subrole: nil, label: "你还没有 Dot", enabled: true)
        split.observe(group: 11, role: "AXButton", subrole: nil, label: "创建 Dot", enabled: true)
        precondition(split.result == .unknown)
        var unrelated = DotScreen()
        unrelated.observe(group: nil, role: "AXHeading", subrole: nil, label: "你还没有 Dot", enabled: true)
        unrelated.observe(group: nil, role: "AXButton", subrole: nil, label: "创建 Dot", enabled: true)
        precondition(unrelated.result != .absent)
        var gate = DecisionGate()
        let old = gate.begin(at: 100)
        let timedOut = gate.finish(old, with: .absent, at: 102)
        precondition(timedOut == .unknown)
        precondition(pick([first(timedOut!), ready]) == "a")
        precondition(gate.finish(old, with: .available, at: 103) == nil)
        let second = gate.begin(at: 104)
        precondition(gate.finish(second, with: .unknown, at: 104.7) == .unknown)
        let current = gate.begin(at: 105)
        precondition(gate.finish(second, with: .available, at: 105.1) == nil)
        precondition(gate.finish(current, with: .absent, at: 105.2) == .absent)
        let canceled = gate.begin(at: 106)
        gate.cancel()
        precondition(gate.finish(canceled, with: .available, at: 106.1) == nil)
        precondition(SetupGate(acknowledged: false, opening: false, running: false) == .setup)
        precondition(SetupGate(acknowledged: true, opening: true, running: false) == .wait)
        precondition(SetupGate(acknowledged: true, opening: false, running: true) == .focus)
        precondition(SetupGate(acknowledged: true, opening: false, running: false) == .ready)
        precondition(SetupGate(acknowledged: false, opening: false, running: true) == .focus)
        func launch(_ foreground: Bool = true, _ normal: Bool = true,
                    _ login: Bool = false, _ args: [String] = []) -> LaunchIntent {
            LaunchIntent.initial(foreground: foreground, normal: normal, login: login, arguments: args)
        }
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass),
                                           eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
                                           returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        precondition(!LaunchIntent.automatic(event))
        for reason in [keyAELaunchedAsLogInItem, keyAELaunchedAsServiceItem] {
            event.setParam(NSAppleEventDescriptor(enumCode: reason), forKeyword: keyAEPropData)
            precondition(LaunchIntent.automatic(event))
        }
        precondition(launch() == .call)
        precondition(launch(false) == .idle && launch(true, false) == .idle)
        precondition(launch(true, true, true) == .idle)
        precondition(launch(true, true, false, ["--background"]) == .idle)
        precondition(launch(true, true, false, ["--settings"]) == .settings)
        precondition(launch(true, true, false, ["-ApplePersistenceIgnoreState", "YES"]) == .idle)
        precondition(launch(true, true, false, ["-psn_0_123"]) == .call)
        print("PASS one-click priority, manual choices, unknowns and timeouts")
    }
}
