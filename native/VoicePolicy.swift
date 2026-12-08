import Foundation
import CoreGraphics

enum Destination: String {
    case dot = "Dot", codex = "Codex"

    static func isClientPage(_ url: URL) -> Bool {
        url.scheme == "app" && url.host == "-" && url.path == "/index.html" &&
            url.user == nil && url.password == nil && url.port == nil
    }

    var url: URL {
        URL(string: self == .dot ? "codex://dots" : "codex://new?mode=codex")!
    }
}

enum WakeMode {
    case system, local

    init(supported: Bool, preferLocal: Bool) {
        self = supported && !preferLocal ? .system : .local
    }
    var usesMicrophone: Bool { self == .local }
}

// Main-thread state shared by every adapter. Workers only inspect isCancelled.
final class CallRequests {
    private let defaults: UserDefaults
    private static let pauseKey = "callsPaused"
    private(set) var pending: DispatchWorkItem?
    private(set) var paused: Bool

    init(defaults: UserDefaults) {
        self.defaults = defaults
        paused = defaults.bool(forKey: Self.pauseKey)
    }

    func setPaused(_ value: Bool) {
        paused = value
        if value { cancel() }
        defaults.set(value, forKey: Self.pauseKey)
    }

    func begin() -> DispatchWorkItem? {
        guard !paused, pending == nil else { return nil }
        let token = DispatchWorkItem {}
        pending = token
        return token
    }

    func finish(_ token: DispatchWorkItem) -> Bool {
        guard pending === token, !token.isCancelled else { return false }
        pending = nil
        return true
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }
}

// A predictable web link must never be enough to start a microphone session.
struct ShortcutLinks {
    static let key = "shortcutID.default"
    let url: URL

    static func link(_ value: String?) -> URL? {
        guard let value = value, let id = UUID(uuidString: value) else { return nil }
        return URL(string: "heyjarvis://call/default/" + id.uuidString)
    }

    init(defaults: UserDefaults) {
        if let saved = Self.link(defaults.string(forKey: Self.key)) {
            url = saved
        } else {
            let id = UUID().uuidString
            defaults.set(id, forKey: Self.key)
            url = Self.link(id)!
        }
    }

    func accepts(_ urls: [URL]) -> Bool {
        urls.count == 1 && urls[0].absoluteString == url.absoluteString
    }
}

// AppKit can deliver URLs before the application finishes launching. Even a
// rejected URL consumes that launch, so it cannot become an ordinary Dock click.
struct ShortcutLaunch {
    enum Intent { case normal, ignore, call }
    private var intent = Intent.normal
    private var running = false

    mutating func receive(valid: Bool) -> Bool {
        if running { return valid }
        if valid { intent = .call }
        else if intent == .normal { intent = .ignore }
        return false
    }

    mutating func finish() -> Intent {
        running = true
        return intent
    }
}

enum VoiceButton {
    case start, end

    func requiresClick(for destination: Destination) -> Bool { destination == .dot || self == .start }

    static func clickPoint(in frame: CGRect) -> CGPoint? {
        guard !frame.isInfinite, !frame.isNull, frame.midX.isFinite, frame.midY.isFinite,
              (5...320).contains(frame.size.width), (5...120).contains(frame.size.height) else { return nil }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    static func accepts(role: String, subrole: String?, for destination: Destination) -> Bool {
        role == "AXButton" || (destination == .dot && role == "AXCheckBox" && subrole == "AXToggleButton")
    }

    init?(_ title: String, for destination: Destination = .codex) {
        if destination == .dot {
            switch title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "start call", "call your dot", "开始通话", "发起通话", "拨打电话",
                 "呼叫你的 dot", "開始通話", "撥打電話", "發起通話": self = .start
            case "hang up", "挂断", "掛斷", "挂断通话", "掛斷通話": self = .end
            default: return nil
            }
            return
        }
        switch title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "start voice chat", "start new voice chat", "开始语音聊天", "开始新的语音聊天",
             "开始新语音聊天", "开始语音通话", "开始新的语音通话", "开始新语音通话",
             "开始语音对话", "开始新语音对话", "开始新的语音对话", "开启语音聊天",
             "開始語音聊天", "開始新的語音聊天", "開始語音對話", "開始語音通話":
            self = .start
        case "stop voice chat", "end voice chat", "结束语音聊天", "停止语音聊天",
             "结束语音通话", "停止语音通话", "结束语音对话", "停止语音对话",
             "結束語音聊天", "停止語音聊天", "結束語音通話", "結束語音對話":
            self = .end
        default: return nil
        }
    }
}

enum CodexVoiceFailure {
    case timeout, other

    static func matches(_ heading: String) -> Bool {
        switch heading.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "voice chat couldn’t start", "voice chat couldn't start",
             "无法启动语音聊天", "无法开始语音聊天", "無法啟動語音聊天", "無法開始語音聊天": return true
        default: return false
        }
    }

    init(detail: String) {
        switch detail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "voice chat took too long to start", "语音聊天启动时间过长", "启动语音聊天用时过长",
             "語音聊天啟動時間過長": self = .timeout
        default: self = .other
        }
    }

    var message: String {
        self == .timeout ? "官方语音连接超时，请稍后再试" : "官方语音启动失败，请查看客户端提示"
    }
}

struct VoiceGate {
    private var busy = false
    private var nextTime = 0.0
    private(set) var started = false

    mutating func accept(_ action: VoiceButton, at time: Double) -> Bool {
        guard !busy, time >= nextTime, action == .start || started else { return false }
        busy = true
        return true
    }

    mutating func done(started: Bool, at time: Double) {
        busy = false
        self.started = started
        nextTime = time + 2
    }
}
