import AppKit
import AVFoundation
import ApplicationServices

let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Hey Jarvis")
let runtime = support.appendingPathComponent("Runtime/bin/python")
let listener = Bundle.main.url(forResource: "native_listener", withExtension: "py")!
let clientID = Client.id
let clientURL = Client.identity.url

func worker(_ phrase: String) -> Process {
    let p = Process()
    p.executableURL = runtime
    p.arguments = ["-E", "-s", "-B", "-u", listener.path, phrase]
    p.currentDirectoryURL = listener.deletingLastPathComponent()
    p.standardError = FileHandle.nullDevice
    return p
}

final class Dialer: NSObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    let state = NSMenuItem()
    let level = NSMenuItem()
    let pause = NSMenuItem()
    let phraseItem = NSMenuItem()
    var requestDefault: (() -> Void)?
    var cancelSelection: (() -> Void)?
    let sourceItem = NSMenuItem()
    let setupItem = NSMenuItem()
    let resetItem = NSMenuItem()
    let defaults = UserDefaults.standard
    lazy var links = ShortcutLinks(defaults: defaults)
    let requests = CallRequests(defaults: .standard)
    var systemAvailable: Bool {
        #if arch(arm64)
        if #available(macOS 15, *) { return true }
        #endif
        return false
    }
    var mode: WakeMode {
        WakeMode(supported: systemAvailable, preferLocal: defaults.bool(forKey: "preferLocal"))
    }
    let capture = DispatchQueue(label: "local.heyjarvis.capture")
    let actions = DispatchQueue(label: "local.heyjarvis.actions")
    var process: Process?
    var mic: Microphone?
    private var failed = false
    var paused: Bool { requests.paused || failed }
    var askedAX = false
    var askedMic = false
    var gate = VoiceGate()
    var callWindow: AXUIElement?
    var owner: Destination?
    var pending: DispatchWorkItem? { requests.pending }
    var time: Double { ProcessInfo.processInfo.systemUptime }
    var phrase: String { defaults.string(forKey: "wakePhrase") ?? VoiceShortcut.preferred.phrase }

    func startMenu() {
        _ = links
        menu.autoenablesItems = false
        state.isEnabled = false
        menu.addItem(state)
        level.isEnabled = false
        level.title = "麦克风未启动"
        menu.addItem(level)
        menu.addItem(.separator())
        phraseItem.target = self
        phraseItem.action = #selector(change)
        menu.addItem(phraseItem)
        resetItem.title = "恢复默认唤醒词"
        resetItem.target = self
        resetItem.action = #selector(reset)
        menu.addItem(resetItem)
        setupItem.title = "设置人声快捷指令…"
        setupItem.target = self
        setupItem.action = #selector(vocalSettings)
        menu.addItem(setupItem)
        menu.addItem(.separator())
        if systemAvailable {
            sourceItem.target = self
            sourceItem.action = #selector(switchSource)
            menu.addItem(sourceItem)
        }
        pause.target = self
        pause.action = #selector(toggle)
        menu.addItem(pause)
        menu.addItem(withTitle: "检查系统授权…", action: #selector(settings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "退出 Hey Jarvis", action: #selector(quit), keyEquivalent: "").target = self
        item.menu = menu
        item.button?.imagePosition = .imageLeading
        item.button?.title = " Hey Jarvis"
        refreshNames()
        if !paused { update("正在检查权限") }
        checkAccess()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self = self, self.mode.usesMicrophone || self.askedAX else { return }
            self.checkAccess()
        }
    }

    func startCall(_ destination: Destination) {
        guard !paused, pending == nil else { return }
        guard AXIsProcessTrusted() else {
            checkAccess()
            update(destination.rawValue + " · 等待辅助功能授权，授权后请重试", symbol: "lock")
            return
        }
        handle(.start, destination)
    }

    func refreshNames() {
        let local = mode.usesMicrophone
        sourceItem.title = local ? "切换到人声快捷指令" : "切换到本地麦克风监听…"
        level.isHidden = !local
        resetItem.isHidden = !local
        setupItem.isHidden = local
        phraseItem.title = local ? "唤醒词 · " + phrase + "…" : "复制默认呼叫链接"
        pause.title = local ? (paused ? "继续监听" : "暂停监听") : (paused ? "允许快捷指令呼叫" : "暂停快捷指令呼叫")
    }

    func update(_ message: String, symbol: String = "waveform") {
        guard state.title != message else { return }
        state.title = message
        item.button?.toolTip = message
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Hey Jarvis")
        try? (message + "\n").write(to: support.appendingPathComponent("status.txt"),
                                     atomically: true, encoding: .utf8)
    }

    func checkAccess() {
        if requests.paused {
            update(mode == .system ? "已暂停快捷指令呼叫" : "已暂停监听", symbol: "mic.slash")
            return
        }
        if failed { return }
        if mode.usesMicrophone && AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            if process != nil { stop() }
            update("等待麦克风授权", symbol: "mic.slash")
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined && !askedMic {
                askedMic = true
                AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                    DispatchQueue.main.async { self?.checkAccess() }
                }
            }
            return
        }
        if !AXIsProcessTrusted() {
            if process != nil { stop() }
            if !askedAX {
                update("等待辅助功能授权", symbol: "lock")
                askedAX = true
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            }
            return
        }
        askedAX = false
        if mode == .system {
            if pending == nil { update("人声快捷指令 · 启动器未用麦克风", symbol: "phone") }
        } else if process == nil { start() }
    }

    func start() {
        update("正在加载唤醒词…")
        let p = worker(phrase)
        let input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        do { try p.run() } catch { fail("本机组件缺失，请重新安装"); return }
        process = p
        let send = input.fileHandleForWriting
        let read = output.fileHandleForReading
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var buffer = Data()
            while true {
                let data = read.availableData
                if data.isEmpty { break }
                buffer.append(data)
                while let n = buffer.firstIndex(of: 10) {
                    let event = String(decoding: buffer[..<n], as: UTF8.self)
                    buffer.removeSubrange(...n)
                    DispatchQueue.main.async {
                        guard let self = self, self.process === p else { return }
                        self.receive(event, send: send, from: p)
                    }
                }
            }
            DispatchQueue.main.async {
                if self?.process === p { self?.fail("识别进程退出，请点继续监听重试") }
            }
        }
    }

    func receive(_ event: String, send: FileHandle, from p: Process) {
        switch event {
        case "ready":
            let microphone = Microphone(input: send) { [weak self] in
                DispatchQueue.main.async {
                    if self?.process === p { self?.fail("麦克风数据异常，请重新选择输入设备") }
                }
            }
            microphone.meter = { [weak self] peak in
                DispatchQueue.main.async {
                    guard let self = self, self.process === p else { return }
                    let db = Int(20 * log10(Double(max(1, peak)) / 32768))
                    let bars = max(0, min(10, (db + 60) / 6))
                    self.level.title = "麦克风  " + String(repeating: "▮", count: bars)
                        + String(repeating: "·", count: 10 - bars) + "  " + String(db) + " dBFS"
                }
            }
            mic = microphone
            capture.async {
                let ok = microphone.start()
                DispatchQueue.main.async {
                    guard self.process === p else { return }
                    if !ok { self.fail("未能打开麦克风，请检查输入设备") }
                }
            }
        case "listening": update("本地待机 · " + phrase)
        case "invalid": fail("请换用模型支持的中英文唤醒词")
        case "wake": requestDefault?()
        case "end": if let destination = owner { handle(.end, destination) }
        default: break
        }
    }

    func handle(_ action: VoiceButton, _ destination: Destination) {
        guard !paused, pending == nil, AXIsProcessTrusted(), gate.accept(action, at: time),
              let token = requests.begin() else { return }
        let previous = callWindow
        let oldOwner = owner
        let existing = NSRunningApplication.runningApplications(withBundleIdentifier: clientID).first
        update(destination.rawValue + (action == .start ? " · 已唤醒" : " · 正在挂断"), symbol: "phone")
        if action == .start { NSSound(named: "Tink")?.play() }
        func finish(_ message: String, _ window: AXUIElement?, _ route: Destination?) {
            DispatchQueue.main.async {
                guard self.requests.finish(token) else { return }
                self.callWindow = window
                self.owner = window == nil ? nil : route
                self.gate.done(started: window != nil, at: self.time)
                self.update(destination.rawValue + " · " + message, symbol: window == nil ? "waveform" : "phone")
            }
        }
        func perform(_ app: NSRunningApplication) {
            self.actions.asyncAfter(deadline: .now() + 0.6) {
                guard !token.isCancelled else { return }
                let result = operate(action, in: app, destination: destination,
                                     ownedWindow: oldOwner == destination ? previous : nil,
                                     cancelled: { token.isCancelled })
                finish(result.message, result.window, destination)
            }
        }
        guard Client.installed, existing.map(Client.identity.matches) ?? true else {
            finish("未找到官方 ChatGPT.app", previous, oldOwner)
            return
        }
        if action == .end {
            guard let app = existing, oldOwner == destination else {
                finish("原通话窗口已关闭", nil, nil)
                return
            }
            app.activate(options: [.activateIgnoringOtherApps])
            perform(app)
            return
        }
        actions.async {
            if let app = existing {
                for route in [Destination.dot, .codex] {
                    let controls = Controls(app, destination: route)
                    if controls.end != nil {
                        DispatchQueue.main.async { if !token.isCancelled { app.activate(options: [.activateIgnoringOtherApps]) } }
                        finish("已有通话，请先挂断", previous, oldOwner)
                        return
                    }
                }
            }
            DispatchQueue.main.async {
                guard !token.isCancelled else { return }
                guard Client.installed else {
                    finish("无法核对 ChatGPT，请检查安装", previous, oldOwner)
                    return
                }
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.open([destination.url], withApplicationAt: clientURL, configuration: config) { app, _ in
                    guard let app = app, Client.identity.matches(app) else {
                        finish("无法打开官方客户端", previous, oldOwner)
                        return
                    }
                    perform(app)
                }
            }
        }
    }

    func cancelCall() {
        cancelSelection?()
        guard pending != nil else { return }
        requests.cancel()
        gate.done(started: callWindow != nil, at: time)
    }

    func stop() {
        cancelCall()
        let p = process
        process = nil
        if let p = p, p.isRunning { p.terminate() }
        if let old = mic { capture.async { old.stop() } }
        mic = nil
        level.title = "麦克风未启动"
    }

    func fail(_ reason: String) {
        failed = true
        stop()
        refreshNames()
        update(reason, symbol: "exclamationmark.triangle")
    }

    @objc func toggle() {
        let pause = !paused
        if pause { stop() }
        failed = false
        requests.setPaused(pause)
        refreshNames()
        checkAccess()
    }

    @objc func switchSource() {
        if mode == .system {
            let alert = NSAlert()
            alert.messageText = "开启本地麦克风监听？"
            alert.informativeText = "Hey Jarvis 将持续使用麦克风。请先在系统设置中关闭不需要的人声快捷指令。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "开启本地监听")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        defaults.set(mode == .system, forKey: "preferLocal")
        reload()
    }

    @objc func change() {
        if mode == .system {
            let link = links.url
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(link.absoluteString, forType: .string)
            update("已复制专用链接，请勿分享", symbol: "doc.on.doc")
            return
        }
        let alert = NSAlert()
        alert.messageText = "呼叫默认助手的唤醒词"
        alert.informativeText = "输入中英文短语。Dot 和 Codex 可尝试用「挂断通话」结束。"
        let field = NSTextField(string: phrase)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty && name.count <= 60 else { return }
        defaults.set(name, forKey: "wakePhrase")
        reload()
    }

    @objc func reset() {
        defaults.removeObject(forKey: "wakePhrase")
        reload()
    }

    func reload() {
        stop()
        failed = false
        refreshNames()
        checkAccess()
    }

    @objc func settings() {
        let key = mode.usesMicrophone && AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
            ? "Microphone" : "Accessibility"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + key)!)
    }

    @objc func vocalSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?VocalShortcuts")!)
    }

    @objc func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ note: Notification) {
        stop()
        update("已退出")
    }
}
