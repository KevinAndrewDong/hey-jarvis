import Foundation

enum VoiceClient: String, CaseIterable {
    case claude, doubao, cursor

    private var app: (name: String, path: String, bundleID: String, teamID: String) {
        switch self {
        case .claude:
            return ("Claude", "/Applications/Claude.app", "com.anthropic.claudefordesktop", "Q6L2SF6YDW")
        case .doubao:
            return ("豆包", "/Applications/Doubao.app", "com.bot.pc.doubao", "96L78H6LMH")
        case .cursor:
            return ("Cursor", "/Applications/Cursor.app", "com.todesktop.230313mzl4w4u92", "VDXQ22DGB9")
        }
    }

    var name: String { app.name }
    var path: String { app.path }
    var bundleID: String { app.bundleID }
    var teamID: String { app.teamID }

    enum Page { case chat, login, voice, other }

    func acceptsControl(owner: Int32, primary: Int32, verifiedBrowser: Int32?) -> Bool {
        owner > 0 && (owner == primary || (self == .doubao && owner == verifiedBrowser))
    }

    func page(_ address: String) -> Page {
        if self == .cursor {
            let workbench = "vscode-file://vscode-app" + path +
                "/Contents/Resources/app/out/vs/code/electron-sandbox/workbench/workbench.html"
            return address == workbench ? .chat : .other
        }
        guard let url = URL(string: address), url.user == nil, url.password == nil else { return .other }
        let first = url.pathComponents.dropFirst().first
        if self == .doubao {
            // The Mac client also browses external sites. Its built-in assistant
            // has its own Chromium origin, distinct from an ordinary web tab.
            guard url.scheme == "chrome", url.port == nil else { return .other }
            if url.host == "doubao-voice-chat" { return .voice }
            guard url.host == "doubao-chat", first == "chat" else { return .other }
            let tail = url.pathComponents.dropFirst(2)
            if tail.isEmpty { return .chat }
            guard tail.count == 1, let id = tail.first, !id.isEmpty,
                  id.utf8.allSatisfy({ (48...57).contains($0) }) else { return .other }
            return .chat
        }
        guard url.scheme == "https", url.host == "claude.ai", url.port == nil || url.port == 443 else {
            return .other
        }
        if first == "login" || first == "signin" || first == "onboarding" { return .login }
        if first == "chat" || url.path == "/new" { return .chat }
        return .other
    }

    func isStart(_ label: String) -> Bool {
        switch self {
        case .claude:
            return ["use voice mode", "voice mode", "start voice mode", "start voice chat", "enter voice mode",
                    "语音模式", "进入语音模式", "开启语音模式", "开始语音对话"].contains(label)
        case .doubao:
            return ["语音通话", "发起语音通话", "开始语音通话", "voice call", "start voice call"].contains(label)
        case .cursor:
            return label == "start voice chat"
        }
    }
}

// Combine all labels of one AX element before counting distinct controls.
struct ClientScreen {
    enum Action { case wait, menu, press, ambiguous, ongoing, login }
    let client: VoiceClient
    private var candidates = 0, menus = 0
    private var busy = false
    private var signedOut = false
    private var stopButton = false, micToggle = false

    init(client: VoiceClient) { self.client = client }

    @discardableResult
    mutating func observe(_ labels: [String], enabled: Bool, selected: Bool) -> Bool {
        let names = labels.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        if client == .claude {
            if names.contains("stop") { stopButton = true }
            if names.contains("turn off microphone") || names.contains("turn on microphone") { micToggle = true }
        }
        if client == .cursor && names.contains(where: ["connecting…", "connecting...", "mute", "unmute"].contains) {
            busy = true
        }
        // Cursor reuses the submit button. A conflicting label can mean it
        // has switched to Send or dictation while the window was updating.
        let start = names.contains(where: client.isStart) &&
            (client != .cursor || names.allSatisfy { $0.isEmpty || client.isStart($0) })
        let stop = ["hang up", "end call", "end voice call", "end voice chat", "end voice mode",
                    "stop voice mode", "exit voice mode", "挂断", "挂断通话", "结束通话", "退出语音模式", "结束语音通话"]
        if names.contains(where: stop.contains) || (selected && start) { busy = true }
        if names.contains(where: ["登录", "立即登录", "登录/注册", "sign in", "log in"].contains) { signedOut = true }
        guard start && enabled && !selected else { return false }
        candidates += 1
        return true
    }

    mutating func observeMore(role: String, names: [String], header: Bool, enabled: Bool) -> Bool {
        guard client == .doubao, role == "AXPopUpButton", names.contains("更多"), header, enabled else {
            return false
        }
        menus += 1
        return true
    }

    var action: Action {
        if busy || (stopButton && micToggle) { return .ongoing }
        if stopButton || micToggle { return .wait }
        if signedOut { return .login }
        if candidates > 0 { return candidates == 1 ? .press : .ambiguous }
        return menus == 0 ? .wait : (menus == 1 ? .menu : .ambiguous)
    }
}

enum DoubaoMenu {
    struct Item {
        let role, title: String
        let enabled: Bool
    }

    static func index(_ items: [Item]) -> Int? {
        guard !items.contains(where: { ["挂断", "挂断通话", "结束通话", "结束语音通话"].contains($0.title) }) else { return nil }
        let calls = items.indices.filter { items[$0].role == "AXMenuItem" && items[$0].title == "打电话" }
        guard calls.count == 1, let index = calls.first, items[index].enabled else { return nil }
        return index
    }
}
