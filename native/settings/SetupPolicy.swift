import Foundation

struct VoiceShortcut {
    let phrase: String
    let shortcut: String
    static let preferred = VoiceShortcut(phrase: "Hey Jarvis", shortcut: "Hey Jarvis · 呼叫默认助手")
}

struct VoiceRow {
    let phrase: String
    let action: String
}

enum SetupPolicy {
    enum Match { case missing, existing, conflict }

    private static func matches(_ value: String, _ expected: String) -> Bool {
        value.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(expected) == .orderedSame
    }

    static func action(_ target: VoiceShortcut, names: [String]?) -> Match {
        guard let names = names else { return .conflict }
        let matches = names.filter { Self.matches($0, target.shortcut) }
        if matches.isEmpty { return .missing }
        return matches == [target.shortcut] ? .existing : .conflict
    }

    static func voice(_ target: VoiceShortcut, rows: [VoiceRow]) -> Match {
        let bindings = rows.filter { matches($0.action, target.shortcut) }
        guard bindings.count <= 1, bindings.allSatisfy({ $0.action == target.shortcut }),
              !rows.contains(where: { matches($0.phrase, target.phrase) && $0.action != target.shortcut })
        else { return .conflict }
        // A user's own phrase for the same action is already a complete binding.
        return bindings.isEmpty ? .missing : .existing
    }

    static func validActions(_ actions: [String], values: [String], expected: String) -> Bool {
        guard actions == ["openurl", "nothing"] else { return false }
        // Ignore only the editor's empty insertion slot, never other URLs.
        let marks = CharacterSet(charactersIn: "\u{91}\u{2068}\u{2069}")
        return values.map { $0.trimmingCharacters(in: marks) }.filter { !$0.isEmpty } == [expected]
    }
}

// Run on a background executor. Missing or unreadable output is never an empty library.
func shortcutNames() -> [String]? {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
    process.arguments = ["list"]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: timer)
    defer { timer.cancel() }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0, let output = String(data: data, encoding: .utf8) else { return nil }
    return output.split(whereSeparator: \.isNewline).map(String.init)
}
