import SwiftUI
import Combine

private let voiceSettings = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?VocalShortcuts")!
private let accessSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

final class Phone: ObservableObject {
    @Published var state = readState(verified: isPinned())
    @Published var notice: String?
    private var clear: DispatchWorkItem?

    func refresh(check: Bool = false) {
        state = readState(verified: check ? isPinned() : state.verified)
    }

    func show(_ text: String) {
        notice = text
        clear?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.notice = nil }
        clear = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private let setupKey = "offeredVoiceSetup"
    var needsSetup: Bool { state.supported && !UserDefaults.standard.bool(forKey: setupKey) }

    func firstLaunch() {
        guard state.verified, needsSetup else { return }
        openSetup()
    }

    let selection = AssistantSelection(defaults: .standard)
    var discoverDefault: (() -> Void)?

    @discardableResult
    func choose(_ id: String) -> Bool {
        dialer.cancelCall()
        // Recheck the installation in case it changed while the menu was open.
        guard selection.select(id, from: providers()) else {
            show("所选助手已不可用，请重新选择。")
            return false
        }
        notice = nil
        return true
    }

    let dialer = Dialer()
    var presentGuide: (() -> Void)?

    func openSetup() {
        refresh(check: true)
        guard state.verified, state.supported else { show(state.reason ?? "请检查安装"); return }
        presentGuide?()
        UserDefaults.standard.set(true, forKey: setupKey)
    }

    func openClient(_ client: VoiceClient, onFailure: @escaping () -> Void) {
        guard !dialer.paused, AXIsProcessTrusted(), client.installed,
              let token = dialer.requests.begin() else {
            onFailure()
            show("请检查辅助功能权限及" + client.name + "的安装位置")
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.promptsUserIfNeeded = false
        func finish(_ message: String?) {
            DispatchQueue.main.async {
                guard self.dialer.requests.finish(token) else { return }
                if let message = message { onFailure(); self.show(message) }
            }
        }
        workspace.openApplication(at: client.url, configuration: config) { process, error in
            guard let process = process, error == nil else { finish("无法打开" + client.name); return }
            DispatchQueue.global(qos: .userInitiated).async {
                guard !token.isCancelled else { return }
                finish(dial(client, process, cancelled: { token.isCancelled }))
            }
        }
    }

    func copy() {
        refresh(check: true)
        guard let link = state.link else { show("专用链接暂不可用"); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link.absoluteString, forType: .string)
        show("已复制默认呼叫链接，请勿分享")
    }

    func open(_ target: Destination, onFailure: @escaping () -> Void) {
        refresh(check: true)
        guard state.verified, dialer.pending == nil else { onFailure(); return }
        dialer.startCall(target)
    }
}

struct Preferences: View {
    @ObservedObject var phone: Phone
    @AppStorage(AssistantSelection.key) private var preferred = ""
    @State private var advanced = false
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()
    private var state: CallState { phone.state }

    var body: some View {
        let items = providers()
        Form {
            Section {
                Picker("默认语音助手", selection: Binding(get: { preferred }, set: { phone.choose($0) })) {
                    if let hint = AssistantSelection.hint(id: preferred, installed: items.map(\.id)) {
                        Text(hint).tag(preferred).disabled(true)
                    }
                    ForEach(items) { item in Text(item.name).tag(item.id) }
                }.disabled(items.isEmpty)
                Text(state.supported ? "单击 Dock 或说「Hey Jarvis」呼叫默认助手。" : "单击 Dock 图标呼叫默认助手。")
                    .foregroundStyle(.secondary).font(.callout)
            }
            Section {
                if state.supported {
                    HStack {
                        Text("语音唤醒")
                        Spacer()
                        Button("设置向导…") { phone.openSetup() }.disabled(!state.verified)
                    }
                }
                Text(phone.notice ?? state.reason ?? (state.status.isEmpty ? "暂无通话记录" : state.status))
                    .foregroundStyle(.secondary).font(.callout).lineLimit(2)
            }
            DisclosureGroup("高级", isExpanded: $advanced) {
                if state.supported { Button("管理人声快捷指令…") { workspace.open(voiceSettings) } }
                Button("查看辅助功能权限…") { workspace.open(accessSettings) }
                if state.supported {
                    Button("复制默认呼叫链接") { phone.copy() }.disabled(state.link == nil)
                }
            }
        }
        .formStyle(.grouped).frame(width: 430, height: advanced ? 460 : 320)
        .onChange(of: items.map(\.id)) { _ in
            if preferred.isEmpty { phone.discoverDefault?() }
        }
        .onReceive(tick) { _ in if NSApp.isActive { phone.refresh() } }
    }
}
