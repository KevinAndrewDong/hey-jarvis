import AppKit
import ApplicationServices

final class Dialer: NSObject {
    private var item: NSStatusItem?
    let menu = NSMenu()
    let state = NSMenuItem()
    let pause = NSMenuItem()
    var cancelSelection: (() -> Void)?
    let defaults = UserDefaults.standard
    lazy var links = ShortcutLinks(defaults: defaults)
    let requests = CallRequests(defaults: .standard)
    let actions = DispatchQueue(label: "local.heyjarvis.actions")
    var paused: Bool { requests.paused }
    var askedAX = false
    var gate = VoiceGate()
    var pending: DispatchWorkItem? { requests.pending }
    var time: Double { ProcessInfo.processInfo.systemUptime }

    func startMenu() {
        menu.autoenablesItems = false
        state.isEnabled = false
        menu.addItem(state)
        menu.addItem(.separator())
        if CallState.supportsVocalShortcuts {
            _ = links
            menu.addItem(withTitle: "复制默认呼叫链接", action: #selector(copyLink), keyEquivalent: "").target = self
            menu.addItem(withTitle: "设置人声快捷指令…", action: #selector(vocalSettings), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        pause.target = self
        pause.action = #selector(toggle)
        menu.addItem(pause)
        menu.addItem(withTitle: "检查辅助功能授权…", action: #selector(settings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "退出 Hey Jarvis", action: #selector(quit), keyEquivalent: "").target = self
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        item.menu = menu
        item.button?.imagePosition = .imageLeading
        item.button?.title = " Hey Jarvis"
        checkAccess()
    }

    func update(_ message: String, symbol: String = "phone") {
        guard state.title != message else { return }
        state.title = message
        item?.button?.toolTip = message
        item?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Hey Jarvis")
        try? (message + "\n").write(to: support.appendingPathComponent("status.txt"),
                                     atomically: true, encoding: .utf8)
    }

    func checkAccess() {
        pause.title = paused ? "恢复呼叫" : "暂停呼叫"
        if paused {
            update("已暂停呼叫", symbol: "pause.circle")
            return
        }
        if !AXIsProcessTrusted() {
            update("等待辅助功能授权", symbol: "lock")
            if !askedAX {
                askedAX = true
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                    guard let self = self, self.askedAX else { timer.invalidate(); return }
                    if AXIsProcessTrusted() {
                        timer.invalidate()
                        self.askedAX = false
                        self.checkAccess()
                    }
                }
            }
            return
        }
        askedAX = false
        if pending == nil {
            update(CallState.supportsVocalShortcuts ? "可通过 Dock 或人声快捷指令呼叫" : "单击 Dock 图标呼叫")
        }
    }

    func startCall(_ destination: Destination) {
        guard !paused, pending == nil else { return }
        guard AXIsProcessTrusted() else {
            checkAccess()
            update(destination.rawValue + " · 等待辅助功能授权，授权后请重试", symbol: "lock")
            return
        }
        guard gate.accept(at: time), let token = requests.begin() else { return }
        let existing = NSRunningApplication.runningApplications(withBundleIdentifier: Client.id).first
        update(destination.rawValue + " · 已唤醒")
        NSSound(named: "Tink")?.play()
        func finish(_ message: String) {
            DispatchQueue.main.async {
                guard self.requests.finish(token) else { return }
                self.gate.done(at: self.time)
                self.update(destination.rawValue + " · " + message)
            }
        }
        guard Client.installed, existing.map(Client.identity.matches) ?? true else {
            finish("未找到官方 ChatGPT.app")
            return
        }
        actions.async {
            if let app = existing {
                for route in [Destination.dot, .codex] {
                    let controls = Controls(app, destination: route)
                    if controls.end != nil {
                        DispatchQueue.main.async { if !token.isCancelled { app.activate(options: [.activateIgnoringOtherApps]) } }
                        finish("已有通话，请先挂断")
                        return
                    }
                }
            }
            DispatchQueue.main.async {
                guard !token.isCancelled else { return }
                guard Client.installed else {
                    finish("无法核对 ChatGPT，请检查安装")
                    return
                }
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.open([destination.url], withApplicationAt: Client.identity.url, configuration: config) { app, _ in
                    guard let app = app, Client.identity.matches(app) else {
                        finish("无法打开官方客户端")
                        return
                    }
                    self.actions.asyncAfter(deadline: .now() + 0.6) {
                        guard !token.isCancelled else { return }
                        finish(startVoiceCall(in: app, destination: destination, cancelled: { token.isCancelled }))
                    }
                }
            }
        }
    }

    func cancelCall() {
        cancelSelection?()
        guard pending != nil else { return }
        requests.cancel()
        gate.done(at: time)
        update("已取消呼叫")
    }

    @objc func toggle() {
        if !paused { cancelCall() }
        requests.setPaused(!paused)
        checkAccess()
    }

    @objc func copyLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links.url.absoluteString, forType: .string)
        update("已复制专用链接，请勿分享", symbol: "doc.on.doc")
    }

    @objc func settings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc func vocalSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?VocalShortcuts")!)
    }

    @objc func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ note: Notification) {
        cancelCall()
        update("已退出")
    }
}
