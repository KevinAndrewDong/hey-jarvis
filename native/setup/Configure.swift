import AppKit
import ApplicationServices
import CryptoKit

struct Configure {
    let status: @MainActor (Int, String) -> Void

    func wait<T>(_ message: String, seconds: Int = 12, _ inspect: () throws -> T?) async throws -> T {
        let end = ProcessInfo.processInfo.systemUptime + Double(seconds)
        repeat {
            try Task.checkCancellation()
            if let value = try inspect() { return value }
            try await Task.sleep(nanoseconds: 300_000_000)
        } while ProcessInfo.processInfo.systemUptime < end
        throw SetupError(message)
    }

    func run() async throws {
        await status(0, "请按系统提示，在辅助功能中允许「Hey Jarvis」操作通话按钮。")
        var state = readState(verified: isPinned())
        guard state.verified, state.supported else { throw SetupError(state.reason ?? "请检查「Hey Jarvis」。") }
        state = try await wait("请检查 Hey Jarvis 的辅助功能权限和菜单栏暂停状态，再重试。", seconds: 150) {
            let current = readState(verified: true)
            guard AXIsProcessTrusted(), current.running, !current.status.isEmpty, current.status != "正在检查权限",
                  current.route != nil else { return nil }
            return current
        }
        guard isPinned(), NSWorkspace.shared.urlForApplication(toOpen: URL(string: "heyjarvis://check-only")!)?
                .standardizedFileURL.path == Bundle.main.bundleURL.path else {
            throw SetupError("呼叫链接未指向「Hey Jarvis」，请检查是否装有多个版本。")
        }
        let target = VoiceShortcut.preferred
        await status(1, "正在核对「\(target.shortcut)」。出现导入确认时，请点「添加快捷指令」。")
        guard let link = state.link else { throw SetupError("等待「Hey Jarvis」生成链接。") }
        try await configureShortcut(target, link: link)
        try await configureVoice(target)
    }

    func configureShortcut(_ target: VoiceShortcut, link: URL) async throws {
        try Task.checkCancellation()
        let conflict = SetupError("发现同名或近似的「\(target.shortcut)」。请在「快捷指令」中核对名称，原指令已保留。")
        guard let names = shortcutNames() else { throw SetupError("无法读取快捷指令，请先打开系统「快捷指令」再重试。") }
        switch SetupPolicy.action(target, names: names) {
        case .conflict: throw conflict
        case .missing:
            guard let template = Bundle.main.url(forResource: "Call", withExtension: "shortcut") else {
                throw SetupError("缺少快捷指令模板。")
            }
            try await prepareImport(template, name: target.shortcut, link: link)
            await status(1, "请在「快捷指令」中确认添加「\(target.shortcut)」。请勿分享专用链接。")
            var checkAfter: TimeInterval = 0
            let _: Bool = try await wait("未确认导入。请完成添加或取消导入，再回到向导重试。", seconds: 120) {
                let now = ProcessInfo.processInfo.systemUptime
                guard now >= checkAfter else { return nil }
                checkAfter = now + 1
                if let w = MacApp.shortcuts.window(), !w.sheets.isEmpty { return nil }
                return SetupPolicy.action(target, names: shortcutNames()) == .existing ? true : nil
            }
        case .existing: break
        }
        var parts = URLComponents(string: "shortcuts://open-shortcut")!
        parts.queryItems = [URLQueryItem(name: "name", value: target.shortcut)]
        try await MacApp.shortcuts.open(parts.url!)
        let _: Bool = try await wait("未能核对「\(target.shortcut)」。请检查编辑窗口、打开 URL 操作和本机链接。原指令已保留。") {
            guard let w = MacApp.shortcuts.window(), w.title == target.shortcut, w.sheets.isEmpty,
                  w.validateEditor(link) else { return nil }
            return true
        }
    }

    func prepareImport(_ template: URL, name: String, link: URL) async throws {
        let file = try Data(contentsOf: template)
        let digest = SHA256.hash(data: file).map { String(format: "%02x", $0) }.joined()
        guard digest == "b3ccd7eac0ebb8b7d49cdccc4cd9e5389b64492caef11ece8d5645e81709fa73" else {
            throw SetupError("快捷指令模板校验失败。")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(name + ".shortcut")
        try file.write(to: url)
        let failure = "无法确认「\(name)」的导入窗口。请取消未完成的导入后重试。"
        let previous = try MacApp.shortcuts.windows()
        guard !previous.contains(where: { $0.isImport(name) }) else { throw SetupError(failure) }
        try await MacApp.shortcuts.open(url)
        func activeImport() throws -> Element? {
            guard let active = MacApp.shortcuts.window(), active.isImport(name),
                  !previous.contains(where: { $0.same(active) }),
                  let unique = try MacApp.shortcuts.windows().filter({ $0.isImport(name) }).only,
                  active.same(unique) else { return nil }
            return active
        }
        let (w, add): (Element, Element) = try await wait(failure) {
            guard let w = try activeImport(), w.sheets.isEmpty,
                  let add = w.button(["Add Shortcut…", "添加快捷指令…", "加入捷徑…"]) else { return nil }
            return (w, add)
        }
        try add.press(.shortcuts, in: w)
        let field: Element = try await wait(failure) {
            guard let current = try activeImport(), current.same(w), let sheet = current.sheets.only,
                  sheet.button(["Add Shortcut", "添加快捷指令", "加入捷徑"]) != nil else { return nil }
            let nodes = sheet.descendants()
            guard nodes.contains(where: { $0.role == "AXHeading" && $0.labels.contains("Hey Jarvis · 本机呼叫链接") }),
                  nodes.filter({ $0.role == "AXOutline" }).count == 1,
                  nodes.filter({ $0.role == "AXRow" }).count == 1,
                  let field = nodes.filter({ $0.role == "AXTextField" }).only else { return nil }
            return field
        }
        guard let live = try activeImport(), live.same(w), let sheet = live.sheets.only,
              sheet.descendants().filter({ $0.role == "AXTextField" }).only?.same(field) == true else {
            throw SetupError(failure)
        }
        try field.fill(link.absoluteString, in: w, app: .shortcuts)
    }

    static let voiceSettings = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?VocalShortcuts")!
    let next = ["Continue", "继续", "繼續"]
    let interrupted = "未找到预期的系统表单。请关闭未完成的设置，回向导重试。"

    func page() async throws -> (Element, VoicePage) {
        try await wait(interrupted) {
            guard let w = MacApp.settings.window() else { return nil }
            guard w.sheets.isEmpty else {
                throw SetupError("「人声快捷指令」有未完成的表单。请先处理该表单，再回到向导重试。")
            }
            guard let page = w.voicePage() else { return nil }
            return (w, page)
        }
    }

    func configureVoice(_ target: VoiceShortcut) async throws {
        await status(2, "正在核对系统人声快捷指令。已有的自定义口令会保留。")
        try await MacApp.settings.open(Self.voiceSettings)
        let (w, current) = try await page()
        switch SetupPolicy.voice(target, rows: current.rows) {
        case .conflict:
            throw SetupError("发现重复绑定或口令已被占用。请在「人声快捷指令」中核对，原口令已保留。")
        case .existing: break
        case .missing:
            guard SetupPolicy.action(target, names: shortcutNames()) == .existing else {
                throw SetupError("未能唯一识别「\(target.shortcut)」，已停止。")
            }
            // The shortcuts listing can take seconds. Never submit a stale Add button.
            let (live, latest) = try await page()
            guard live.same(w), latest.add.same(current.add) else { throw SetupError(interrupted) }
            switch SetupPolicy.voice(target, rows: latest.rows) {
            case .existing: break
            case .conflict: throw SetupError("口令绑定已变化，请核对后重试。原口令已保留。")
            case .missing:
                await status(2, "请跟随系统提示说「\(target.phrase)」。系统需要本人跟读。")
                try await fillVoice(target, window: live, add: latest.add)
                try await train(target, window: live)
            }
        }
        let (_, final) = try await page()
        guard SetupPolicy.voice(target, rows: final.rows) == .existing else {
            throw SetupError("还没有核对到默认助手的口令，请检查系统设置。")
        }
        guard final.active else { throw SetupError("口令已保存。请本人打开「人声快捷指令」总开关，再点重试。") }
    }

    func fillVoice(_ target: VoiceShortcut, window: Element, add: Element) async throws {
        // Opening a modal sheet can outlast the AX timeout. Never press twice.
        // Only a matching introduction in this same window lets us continue.
        try add.press(.settings, in: window, awaitingSheet: true)
        func sheet() -> Element? {
            guard let w = MacApp.settings.window(), w.same(window) else { return nil }
            return w.sheets.only
        }
        let intro: Element = try await wait(interrupted) {
            guard let s = sheet(), s.descendants().contains(where: { node in
                node.role == "AXStaticText" && node.labels.contains { text in
                    text == "Set Up Vocal Shortcuts" || text.contains("人声快捷指令") || text.contains("人聲快速指令")
                }
            }) else { return nil }
            return s.button(next)
        }
        try intro.press(.settings, in: window)
        let action: Element = try await wait(interrupted) {
            guard let s = sheet(), s.button(next)?.enabled == false else { return nil }
            return s.button([target.shortcut])
        }
        guard let original = action.labelColor else { throw SetupError(interrupted) }
        try action.press(.settings, in: window)
        let proceed: Element = try await wait(interrupted) {
            guard let s = sheet(), let b = s.button(next), b.enabled,
                  let selected = s.button([target.shortcut]), selected.same(action),
                  let highlight = selected.labelColor, highlight != original else { return nil }
            return b
        }
        guard let current = action.labelColor, current != original else { throw SetupError(interrupted) }
        try proceed.press(.settings, in: window)
        let field: Element = try await wait(interrupted) {
            guard let s = sheet(), s.button(next) != nil else { return nil }
            return s.descendants().filter { $0.role == "AXTextField" }.only
        }
        try field.fill(target.phrase, in: window, app: .settings)
    }

    func train(_ target: VoiceShortcut, window: Element) async throws {
        let proceed: Element = try await wait(interrupted) {
            guard let w = MacApp.settings.window(), w.same(window), let sheet = w.sheets.only,
                  sheet.descendants().filter({ $0.role == "AXTextField" }).only?.value == target.phrase,
                  let b = sheet.button(next), b.enabled else { return nil }
            return b
        }
        try proceed.press(.settings, in: window)
        var saved = false
        let _: Bool = try await wait("尚未确认「\(target.phrase)」录制完成。请完成跟读后重试。", seconds: 180) {
            guard let w = MacApp.settings.window(), w.same(window) else { return nil }
            if let page = w.voicePage() {
                guard page.rows.contains(where: { $0.phrase == target.phrase && $0.action == target.shortcut })
                else { throw SetupError("录制已中断，已保留完成的设置。") }
                return true
            }
            if !saved, let sheet = w.sheets.only, let done = sheet.button(["Done", "完成"]), done.enabled,
               sheet.descendants().contains(where: { $0.labels.contains(where: { $0.contains(target.phrase) }) }) {
                try done.press(.settings, in: w)
                saved = true
            }
            return nil
        }
    }
}
