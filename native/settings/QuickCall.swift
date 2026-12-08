import Foundation
import CoreServices

enum Availability { case available, absent, unknown }

// The action is a typed adapter handle, never a URL supplied by a plug-in.
struct VoiceProvider<Action>: Identifiable {
    let id: String
    let name: String
    let availability: Availability
    let action: Action
}

func preferredCall<Action>(_ providers: [VoiceProvider<Action>], preference: String) -> VoiceProvider<Action>? {
    if !preference.isEmpty {
        return providers.first { $0.id == preference && $0.availability != .absent }
    }
    // A missing permission or slow client must not turn a click into a chooser.
    return providers.first { $0.availability != .absent }
}

// Persist the first choice just once. The shortcut always points to this Mac,
// and therefore has the same URL for every choice.
struct AssistantSelection {
    static let key = "preferredVoiceAssistant"
    let defaults: UserDefaults
    var id: String { defaults.string(forKey: Self.key) ?? "" }

    static func hint(id: String, installed: [String]) -> String? {
        if installed.isEmpty { return "未找到支持的助手" }
        if id.isEmpty { return "正在选择…" }
        return installed.contains(id) ? nil : "已选助手不可用，请改选"
    }

    @discardableResult
    func resolve<Action>(_ items: [VoiceProvider<Action>]) -> VoiceProvider<Action>? {
        let saved = id
        let choice = preferredCall(items, preference: saved)
        if saved.isEmpty, let choice { defaults.set(choice.id, forKey: Self.key) }
        return choice
    }

    func select<Action>(_ requested: String, from items: [VoiceProvider<Action>]) -> Bool {
        guard !requested.isEmpty, preferredCall(items, preference: requested) != nil else { return false }
        defaults.set(requested, forKey: Self.key)
        return true
    }
}

enum DotEvidence {
    // AX and the window server both report global coordinates in points.
    static func visible(_ frame: CGRect, onScreen: [CGRect]) -> Bool {
        !frame.isEmpty && onScreen.filter { $0 == frame }.count == 1
    }

    static func emptyHeading(_ text: String) -> Bool {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "you don’t have any dots yet", "you don't have any dots yet",
             "你还没有任何 dot", "你还没有 dot", "你還沒有任何 dot", "你還沒有 dot": return true
        default: return false
        }
    }
}

enum LaunchIntent {
    case idle, settings, call

    static func automatic(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event = event, event.eventID == kAEOpenApplication else { return false }
        let reason = event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        return [keyAELaunchedAsLogInItem, keyAELaunchedAsServiceItem].contains {
            reason == $0 || event.paramDescriptor(forKeyword: $0) != nil
        }
    }

    static func initial(foreground: Bool, normal: Bool, login: Bool, arguments: [String]) -> LaunchIntent {
        guard !login, !arguments.contains("--background") else { return .idle }
        if arguments.contains("--settings") { return .settings }
        guard normal, foreground, arguments.allSatisfy({ $0.hasPrefix("-psn_") }) else { return .idle }
        return .call
    }
}

// The client uses the same WebArea URL for chat and Dots. Never treat arbitrary
// chat text, a generic start button or a lone creation button as account state.
struct DotScreen {
    private var empty = false, start = false, blocked = false
    private var headings = Set<Int>(), buttons = Set<Int>()

    mutating func observe(group: Int?, role: String, subrole: String?, label: String, enabled: Bool) {
        if role == "AXHeading" {
            if DotEvidence.emptyHeading(label) {
                empty = true
                if let group = group { headings.insert(group) }
            }
            return
        }
        guard VoiceButton.accepts(role: role, subrole: subrole, for: .dot) else { return }
        if VoiceButton(label, for: .dot) == .end || VoiceButton(label, for: .codex) == .end {
            blocked = true
        } else if role == "AXCheckBox", VoiceButton(label, for: .dot) == .start {
            if enabled { start = true } else { blocked = true }
        } else if role == "AXButton", enabled,
                  ["create a dot", "create dot", "创建 dot", "建立 dot"].contains(label.lowercased()) {
            if let group = group { buttons.insert(group) }
        }
    }

    var result: Availability? {
        if blocked || (start && empty) { return .unknown }
        if start { return .available }
        guard empty else { return nil }
        return headings.count == 1 && headings == buttons ? .absent : .unknown
    }
}

enum SetupGate {
    case setup, wait, focus, ready

    init(acknowledged: Bool, opening: Bool, running: Bool) {
        if running { self = .focus }
        else if opening { self = .wait }
        else { self = acknowledged ? .ready : .setup }
    }
}

// Consume exactly one outcome per click. A timed-out worker cannot dial later,
// even if the main queue was also delayed or another click came in.
struct DecisionGate {
    static let timeout = 0.7
    private var token: UUID?
    private var deadline = 0.0
    var busy: Bool { token != nil }

    mutating func begin(at time: Double) -> UUID {
        let id = UUID()
        token = id
        deadline = time + Self.timeout
        return id
    }

    mutating func cancel() { token = nil }

    mutating func finish(_ id: UUID, with result: Availability, at time: Double) -> Availability? {
        guard token == id else { return nil }
        cancel()
        return time < deadline ? result : .unknown
    }
}

enum CallTarget: Equatable {
    case original(Destination)
    case client(VoiceClient)
}

func registeredProviders(chatGPT: Bool, dot: Availability, clients: [VoiceClient]) -> [VoiceProvider<CallTarget>] {
    let original: [VoiceProvider<CallTarget>] = chatGPT ? [
        VoiceProvider(id: "dot", name: Destination.dot.rawValue, availability: dot, action: .original(.dot)),
        VoiceProvider(id: "codex", name: Destination.codex.rawValue, availability: .available, action: .original(.codex))
    ] : []
    return original + clients.map { VoiceProvider(id: $0.rawValue, name: $0.name, availability: .available, action: .client($0)) }
}
