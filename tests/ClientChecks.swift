import Foundation

@main struct ClientChecks {
    static func main() {
        let only = registeredProviders(chatGPT: false, dot: .unknown, clients: [.doubao])
        precondition(only.map(\.id) == ["doubao"])
        precondition(only.first?.name == "豆包")
        precondition(preferredCall(only, preference: "")?.action == .client(.doubao))
        precondition(preferredCall(only, preference: "codex") == nil)
        precondition(registeredProviders(chatGPT: false, dot: .available, clients: []).isEmpty)
        let all = registeredProviders(chatGPT: true, dot: .unknown, clients: VoiceClient.allCases)
        precondition(all.map(\.name) == ["Dot", "Codex", "Claude", "豆包", "Cursor"])
        guard let cursor = VoiceClient(rawValue: "cursor") else { fatalError("Cursor is missing") }
        precondition(preferredCall(all, preference: "cursor")?.action == .client(cursor))
        precondition(preferredCall(only, preference: "cursor") == nil)
        let standalone = registeredProviders(chatGPT: false, dot: .unknown, clients: [cursor])
        precondition(preferredCall(standalone, preference: "")?.id == "cursor")
        var input = ClientScreen(client: cursor)
        input.observe(["Start voice input", "Start voice chat"], enabled: true, selected: false)
        input.observe(["Send", "Start voice chat"], enabled: true, selected: false)
        precondition(input.action == .wait)
        let workbench = "vscode-file://vscode-app/Applications/Cursor.app/Contents/Resources/app/out/vs/code/electron-sandbox/workbench/workbench.html"
        precondition(cursor.page(workbench) == .chat)
        for bad in [workbench + ".bak", workbench + "?embed=1", "https://claude.ai/new",
                    workbench.replacingOccurrences(of: "vscode-app", with: "vscode-app.invalid"),
                    workbench.replacingOccurrences(of: "Cursor.app", with: "CursorPro.app"),
                    workbench.replacingOccurrences(of: "vscode-file", with: "file")] {
            precondition(cursor.page(bad) == .other)
        }
        for state in ["Connecting…", "Connecting...", "Mute", "Unmute", "Hang up"] {
            var active = ClientScreen(client: cursor)
            active.observe(["Start voice chat"], enabled: true, selected: false)
            active.observe([state], enabled: true, selected: false)
            precondition(active.action == .ongoing)
        }
        precondition(preferredCall(all, preference: "")?.id == "dot")
        precondition(preferredCall(all, preference: "doubao")?.action == .client(.doubao))
        let old = registeredProviders(chatGPT: true, dot: .absent, clients: [])
        precondition(preferredCall(old, preference: "")?.id == "codex")
        precondition(preferredCall(old, preference: "claude") == nil)
        precondition(VoiceClient.claude.page("https://claude.ai/new") == .chat)
        precondition(VoiceClient.claude.page("https://claude.ai/login") == .login)
        precondition(VoiceClient.claude.page("https://claude.ai/onboarding") == .login)
        precondition(VoiceClient.doubao.page("https://www.doubao.com/settings") == .other)
        precondition(VoiceClient.doubao.page("https://www.doubao.com.evil.test/chat/") == .other)
        for bad in ["https://claude.ai.evil.test/new","https://claude.ai@evil.test/chat","https://claude.ai/settings","http://claude.ai/chat","https://claude.ai:8443/new","https://www.doubao.com/chat/"] {
            precondition(VoiceClient.claude.page(bad) == .other)
        }
        precondition(VoiceClient.doubao.page("chrome://doubao-chat/chat/") == .chat)
        precondition(VoiceClient.doubao.page("chrome://doubao-chat/chat/123") == .chat)
        precondition(VoiceClient.doubao.page("chrome://doubao-voice-chat/") == .voice)
        precondition(VoiceClient.claude.page("chrome://doubao-voice-chat/") == .other)
        for url in ["https://doubao-voice-chat/", "chrome://doubao-voice-chat.evil/",
                    "chrome://user@doubao-voice-chat/", "chrome://doubao-voice-chat:443/"] {
            precondition(VoiceClient.doubao.page(url) == .other)
        }
        for client in VoiceClient.allCases {
            precondition(client.acceptsControl(owner: 11, primary: 11, verifiedBrowser: nil))
            precondition(client.acceptsControl(owner: 12, primary: 11, verifiedBrowser: 12) == (client == .doubao))
            precondition(!client.acceptsControl(owner: 12, primary: 11, verifiedBrowser: nil))
            precondition(!client.acceptsControl(owner: 13, primary: 11, verifiedBrowser: 12))
            precondition(!client.acceptsControl(owner: 0, primary: 11, verifiedBrowser: 0))
        }
        for url in ["chrome://doubao-chat/chat/workbench", "chrome://doubao-chat/chat/drive/",
                    "chrome://doubao-chat/chat/123/settings", "chrome://doubao-chat.evil/chat/", "chrome://doubao-chat/settings", "https://www.doubao.com/chat/", "chrome://doubao-chat:443/chat/"] {
            precondition(VoiceClient.doubao.page(url) == .other)
        }
        precondition(VoiceClient.claude.page("chrome://doubao-chat/chat/") == .other)
        for (client, start) in [(VoiceClient.claude, "Use voice mode"), (.doubao, "语音通话"), (cursor, "Start voice chat")] {
            var screen = ClientScreen(client: client)
            for label in ["Dictate", "Start Dictation…", "Voice input", "Start voice input", "语音输入", "听写", "通话记录", "阅读语音通话"] {
                screen.observe([label], enabled: true, selected: false)
            }
            precondition(screen.action == .wait)
            screen.observe([start, start], enabled: true, selected: false)
            precondition(screen.action == .press)
            screen.observe([start], enabled: true, selected: false)
            precondition(screen.action == .ambiguous)
            screen.observe(["Hang up"], enabled: true, selected: false)
            precondition(screen.action == .ongoing)
            var login = ClientScreen(client: client)
            login.observe([start], enabled: true, selected: false)
            login.observe(["登录"], enabled: true, selected: false)
            precondition(login.action == .login)
            var blocked = ClientScreen(client: client)
            blocked.observe([start], enabled: false, selected: false)
            precondition(blocked.action != .press)
            blocked.observe([start], enabled: true, selected: true)
            precondition(blocked.action == .ongoing)
        }
        // Doubao 2.38.20 exposes the call as an item of the chat header popup.
        var menu = ClientScreen(client: .doubao)
        menu.observe(["打电话", "更多", "自动播报"], enabled: true, selected: false)
        precondition(menu.action == .wait)
        precondition(menu.observeMore(role: "AXPopUpButton", names: ["更多"], header: true, enabled: true))
        precondition(menu.action == .menu)
        menu.observe(["挂断"], enabled: true, selected: false)
        precondition(menu.action == .ongoing)
        for client in VoiceClient.allCases {
            var rejected = ClientScreen(client: client)
            let allowed = client == .doubao
            precondition(!rejected.observeMore(role: "AXButton", names: ["更多"], header: true, enabled: true))
            precondition(!rejected.observeMore(role: "AXPopUpButton", names: ["更多"], header: false, enabled: true))
            precondition(!rejected.observeMore(role: "AXPopUpButton", names: ["更多"], header: true, enabled: false))
            precondition(!rejected.observeMore(role: "AXPopUpButton", names: ["更多技能"], header: true, enabled: true))
            precondition(rejected.action == .wait)
            for _ in 0..<2 {
                precondition(rejected.observeMore(role: "AXPopUpButton", names: ["更多"], header: true, enabled: true) == allowed)
            }
            precondition(rejected.action == (allowed ? .ambiguous : .wait))
            rejected.observe(["登录"], enabled: true, selected: false)
            precondition(rejected.action == .login)
        }
        let call = DoubaoMenu.Item(role: "AXMenuItem", title: "打电话", enabled: true)
        let read = DoubaoMenu.Item(role: "AXMenuItem", title: "开启自动播报", enabled: true)
        precondition(DoubaoMenu.index([read]) == nil)
        precondition(DoubaoMenu.index([call, read]) == 0)
        precondition(DoubaoMenu.index([call, .init(role: "AXMenuItem", title: "结束语音通话", enabled: true)]) == nil)
        precondition(DoubaoMenu.index([read, call]) == 1)
        precondition(DoubaoMenu.index([call, call]) == nil)
        precondition(DoubaoMenu.index([call, .init(role: "AXMenuItem", title: "挂断", enabled: true)]) == nil)
        precondition(DoubaoMenu.index([read, .init(role: "AXMenuItem", title: "打电话", enabled: false)]) == nil)
        precondition(DoubaoMenu.index([.init(role: "AXButton", title: "打电话", enabled: true)]) == nil)
        precondition(DoubaoMenu.index([.init(role: "AXMenuItem", title: "给他打电话", enabled: true)]) == nil)
        for mic in ["Turn off microphone", "Turn on microphone"] {
            var active = ClientScreen(client: .claude)
            active.observe(["Use voice mode"], enabled: true, selected: false)
            active.observe(["Stop"], enabled: true, selected: false)
            precondition(active.action != .press && active.action != .ongoing)
            active.observe([mic], enabled: true, selected: false)
            precondition(active.action == .ongoing)
        }
        print("Client routing, origins and call controls passed")
    }
}
