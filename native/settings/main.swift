import SwiftUI
import ApplicationServices

signal(SIGPIPE, SIG_IGN)
if CommandLine.arguments.contains("--check-access") {
    print(AXIsProcessTrusted() ? "AX=allowed" : "AX=missing")
    print("handler=" + (NSWorkspace.shared.urlForApplication(toOpen: URL(string: "heyjarvis://check-only")!)?.path ?? "none"))
    print("pin=" + (isPinned() ? "ok" : "invalid"))
    exit(0)
}

// File-only test mode never instantiates NSApplication, the microphone or AX.
if CommandLine.arguments.contains("--check-pcm") {
    let p = worker(VoiceShortcut.preferred.phrase)
    try p.run()
    p.waitUntilExit()
    exit(p.terminationStatus)
}


if CommandLine.arguments.contains("--check") {
    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
       let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
        print("Hey Jarvis \(version) (\(build))")
    }
    let state = readState(verified: isPinned())
    print(state.verified ? "应用签名与本机记录一致。" : "无法核对应用签名。")
    for item in providers() {
        print(item.name, "已核对客户端签名，尚未检查语音连接")
    }
    let preference = AssistantSelection(defaults: .standard).id
    let current: Availability = preference.isEmpty ? Client.dot() : .unknown
    let target = preferredCall(providers(dot: current), preference: preference)
    print("单击呼叫", target?.name ?? "未找到已设置的助手")
    exit(state.verified ? 0 : 1)
}

final class Launcher: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var shortcutLaunch = ShortcutLaunch()
    private var guide: Guide?

    func application(_ application: NSApplication, open urls: [URL]) {
        let dialer = phone.dialer
        let valid = guide == nil && !wantsCall && dialer.pending == nil
            && dialer.mode == .system && !dialer.paused && isPinned() && dialer.links.accepts(urls)
        if shortcutLaunch.receive(valid: valid) { quickCall() }
    }

    func applicationWillTerminate(_ note: Notification) {
        guide?.close()
        phone.dialer.applicationWillTerminate(note)
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === panel {
            guide?.close()
            guide = nil
        }
    }

    let phone = Phone()
    private var panel: NSWindow?
    private var gate = DecisionGate()
    private var wantsCall = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard isPinned() else { NSApp.terminate(nil); return }
        phone.presentGuide = { [weak self] in self?.showGuide() }
        phone.dialer.cancelSelection = { [weak self] in self?.wantsCall = false }
        phone.discoverDefault = { [weak self] in self?.resolve(providers()) }
        phone.dialer.requestDefault = { [weak self] in self?.quickCall() }
        phone.dialer.startMenu()
        let menu = NSMenu()
        let app = menu.addItem(withTitle: "Hey Jarvis", action: nil, keyEquivalent: "")
        app.submenu = actions(quit: true)
        app.submenu?.delegate = self
        NSApp.mainMenu = menu

        switch shortcutLaunch.finish() {
        case .ignore: return
        case .call: quickCall(); return
        case .normal: break
        }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let intent = LaunchIntent.initial(
            foreground: NSApp.isActive,
            normal: notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool == true,
            login: LaunchIntent.automatic(event), arguments: Array(CommandLine.arguments.dropFirst()))
        switch intent {
        case .idle: break
        case .settings: settings()
        case .call: quickCall()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if sender.isActive { quickCall() }
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { actions(quit: false) }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        _ = actions(quit: true, menu: menu)
    }

    private func actions(quit: Bool, menu: NSMenu = NSMenu()) -> NSMenu {
        let items = providers()
        resolve(items)
        let selected = phone.selection.id
        menu.addItem(withTitle: "默认语音助手", action: nil, keyEquivalent: "")
        if let hint = AssistantSelection.hint(id: selected, installed: items.map(\.id)) {
            menu.addItem(withTitle: hint, action: nil, keyEquivalent: "")
        }
        for item in items {
            let button = menu.addItem(withTitle: item.name, action: #selector(selectAssistant(_:)), keyEquivalent: "")
            button.representedObject = item.id
            button.state = item.id == selected ? .on : .off
            button.target = self
        }
        menu.addItem(.separator())
        if phone.dialer.mode == .system {
            menu.addItem(withTitle: "语音唤醒设置…", action: #selector(voiceSetup), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: "设置…", action: #selector(settings), keyEquivalent: quit ? "," : "").target = self
        if quit {
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出 Hey Jarvis", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        }
        return menu
    }

    private func show<Content: View>(_ view: Content, title: String) {
        wantsCall = false
        panel?.close()
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.title = title
        window.center()
        window.delegate = self
        panel = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor private func showGuide() {
        let current = Guide()
        show(Welcome(guide: current) { [weak self] in self?.panel?.close() }, title: "设置语音唤醒")
        guide = current
    }

    @objc private func voiceSetup() {
        if guide != nil {
            panel?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            phone.openSetup()
        }
    }

    @objc private func settings() {
        if phone.selection.id.isEmpty { resolve(providers()) }
        phone.refresh(check: true)
        show(Preferences(phone: phone), title: "Hey Jarvis 设置")
    }

    @objc private func selectAssistant(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        if !phone.choose(id) { settings() }
    }

    private func ready() -> Bool {
        guard phone.dialer.pending == nil else { return false }
        phone.refresh(check: true)
        guard phone.state.verified else { settings(); return false }
        guard !phone.dialer.paused else {
            settings()
            phone.show("请先在菜单栏的 Hey Jarvis 中恢复呼叫")
            return false
        }
        guard AXIsProcessTrusted() else {
            phone.dialer.checkAccess()
            settings()
            if phone.needsSetup { phone.firstLaunch() }
            else { phone.show("请在辅助功能中允许「Hey Jarvis」，再重新呼叫") }
            return false
        }
        switch SetupGate(acknowledged: !phone.needsSetup, opening: false, running: guide != nil) {
        case .focus:
            panel?.makeKeyAndOrderFront(nil)
            return false
        case .wait: return false
        case .ready: break
        case .setup:
            settings()
            phone.firstLaunch()
            return false
        }
        return true
    }

    private func call(_ target: CallTarget) {
        guard ready() else { return }
        panel?.close()
        panel = nil
        switch target {
        case .original(let destination):
            guard Client.installed else { settings(); phone.show("未找到官方 ChatGPT.app"); return }
            phone.open(destination) { [weak self] in self?.settings() }
        case .client(let client):
            phone.openClient(client) { [weak self] in self?.settings() }
        }
    }

    private func quickCall() {
        guard !wantsCall, ready() else { return }
        resolve(providers(), callRequested: true)
    }

    // Launch and the first real call can share the same bounded Dot check.
    // Opening settings or selecting an assistant cancels only the pending call.
    private func resolve(_ items: [VoiceProvider<CallTarget>], callRequested: Bool = false) {
        if callRequested { wantsCall = true }
        guard !gate.busy else { return }
        if !phone.selection.id.isEmpty || !items.contains(where: { $0.id == "dot" }) {
            finishSelection(items)
            return
        }
        let token = gate.begin(at: ProcessInfo.processInfo.systemUptime)
        let finish: (Availability) -> Void = { [weak self] value in
            guard let self = self,
                  let result = self.gate.finish(token, with: value, at: ProcessInfo.processInfo.systemUptime) else { return }
            self.finishSelection(providers(dot: result))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + DecisionGate.timeout) { finish(.unknown) }
        DispatchQueue.global(qos: .userInitiated).async {
            let availability = Client.dot()
            DispatchQueue.main.async { finish(availability) }
        }
    }

    private func finishSelection(_ items: [VoiceProvider<CallTarget>]) {
        let item = phone.selection.resolve(items)
        guard wantsCall else { return }
        wantsCall = false
        if let item {
            call(item.action)
        } else if ready() {
            settings()
            phone.show(phone.selection.id.isEmpty ? "未找到支持的官方客户端，请先安装到「应用程序」"
                       : "默认助手不可用，请检查安装位置或更改默认助手")
        }
    }
}

let app = NSApplication.shared
let launcher = Launcher()
app.delegate = launcher
app.run()
