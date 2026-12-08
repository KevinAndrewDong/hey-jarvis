import Foundation

@main struct SetupChecks {
    static func main() {
        let target = VoiceShortcut.preferred
        precondition(target.shortcut == "Hey Jarvis · 呼叫默认助手" && target.phrase == "Hey Jarvis")
        precondition(SetupPolicy.action(target, names: nil) == .conflict)
        precondition(SetupPolicy.action(target, names: [target.shortcut, target.shortcut]) == .conflict)
        precondition(SetupPolicy.action(target, names: ["呼叫 Dot", "呼叫 Codex"]) == .missing)
        precondition(SetupPolicy.action(target, names: [target.shortcut]) == .existing)
        precondition(SetupPolicy.action(target, names: [target.shortcut.lowercased()]) == .conflict)
        let custom = VoiceRow(phrase: "贾维斯", action: target.shortcut)
        precondition(SetupPolicy.voice(target, rows: [custom]) == .existing)
        precondition(SetupPolicy.voice(target, rows: [.init(phrase: "Hey Dot", action: "呼叫 Dot")]) == .missing)
        precondition(SetupPolicy.voice(target, rows: [custom, .init(phrase: "hey jarvis", action: "Other")]) == .conflict)
        let recorded = VoiceRow(phrase: target.phrase, action: target.shortcut)
        precondition(SetupPolicy.voice(target, rows: [recorded]) == .existing)
        precondition(SetupPolicy.voice(target, rows: [recorded, recorded]) == .conflict,
                     "Duplicate recordings require review, never a new recording")
        precondition(SetupPolicy.voice(target, rows: [custom, recorded]) == .conflict)
        precondition(SetupPolicy.voice(target, rows: [.init(phrase: " Hey Jarvis ", action: "Other")]) == .conflict)
        precondition(SetupPolicy.voice(target, rows: [.init(phrase: "custom", action: target.shortcut.lowercased())]) == .conflict)
        precondition(SetupPolicy.action(target, names: [target.shortcut + " "]) == .conflict)
        // Use visual top-to-bottom order, regardless of AX enumeration order.
        let normal = ["openurl", "nothing"]
        precondition(SetupPolicy.validActions(normal, values: ["\u{91}\u{2068}test-link\u{2069}\u{91}", "\u{91}\u{2068}\u{2069}\u{91}"], expected: "test-link"))
        precondition(!SetupPolicy.validActions(["nothing","openurl"], values: ["test-link"], expected: "test-link"))
        precondition(!SetupPolicy.validActions(["url","openurl","nothing"], values: ["test-link","https://example.invalid"], expected: "test-link"))
        precondition(!SetupPolicy.validActions(["openurl","nothing","runsshscript"], values: ["test-link"], expected: "test-link"))
        precondition(!SetupPolicy.validActions(normal, values: ["test-link","https://example.invalid"], expected: "test-link"))
        precondition(!SetupPolicy.validActions(normal, values: ["test-link/another"], expected: "test-link"))
        print("PASS one default shortcut, conflicts, custom phrases and shortcut validation")
    }
}
