import SwiftUI

@MainActor final class Guide: ObservableObject {
    @Published var step = -1
    @Published var detail = "已有的快捷指令和口令会保留。首次设置时请按系统提示确认并跟读。"
    @Published var task: Task<Void, Never>?
    @Published var failed = false
    var done: Bool { step == 3 }

    func start() {
        guard task == nil else { return }
        failed = false
        task = Task {
            do {
                try await Configure { step, message in
                    self.step = step
                    self.detail = message
                }.run()
                step = 3
                detail = "已核对默认呼叫链接和系统绑定。可以试着说出录好的口令。"
            } catch {
                failed = true
                detail = error.localizedDescription
            }
            task = nil
            if !Task.isCancelled { NSApp.activate(ignoringOtherApps: true) }
        }
    }

    func close() {
        task?.cancel()
    }
}

struct Welcome: View {
    @ObservedObject var guide: Guide
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(guide.done ? "语音唤醒已就绪" : "设置语音唤醒").font(.title.bold())
                    Text("Hey Jarvis · 呼叫默认助手").foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 15) {
                row(0, "允许辅助功能", "只需允许「Hey Jarvis」操作通话按钮和填写设置。")
                Divider()
                row(1, "核对唯一的呼叫指令", "仅在缺少时添加「Hey Jarvis · 呼叫默认助手」。")
                Divider()
                row(2, "核对语音口令", "首次跟读 Hey Jarvis，切换助手无需重录。")
            }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 14))
            HStack(alignment: .top, spacing: 9) {
                if guide.task != nil { ProgressView().controlSize(.small) }
                Text(guide.detail).foregroundColor(guide.failed ? .orange : .primary)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
            Text("系统会在本机持续识别口令，菜单栏会显示麦克风橙点。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                if guide.step == 0 {
                    Button("查看权限…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
                Spacer()
                if !guide.done {
                    Button(guide.task == nil ? "稍后设置" : "停止设置") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                if guide.task == nil {
                    Button(guide.done ? "完成" : guide.failed ? "重试" : "开始设置") {
                        if guide.done { dismiss() } else { guide.start() }
                    }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }
            }.controlSize(.large)
        }
        .padding(26).frame(width: 490)
        .onAppear { NSApp.activate(ignoringOtherApps: true) }
        .onDisappear { guide.close() }
    }

    private func row(_ number: Int, _ title: String, _ text: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: number < guide.step ? "checkmark.circle.fill" : "\(number + 1).circle.fill")
                .font(.title2).foregroundColor(number < guide.step ? .green : number == guide.step ? .accentColor : .secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
