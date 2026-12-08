import AppKit
import ApplicationServices

func dial(_ client: VoiceClient, _ process: NSRunningApplication, cancelled: () -> Bool) -> String? {
    guard client.matches(process) else { return "无法核对" + client.name + "的运行身份，已停止。" }
    let controls = ClientControls(client, process: process)
    let now = { ProcessInfo.processInfo.systemUptime }
    var deadline = now() + 9
    var activated = false
    var pressed = false
    while now() < deadline {
        if cancelled() || process.isTerminated { return nil }
        if !process.isActive {
            if activated { return nil }
            Thread.sleep(forTimeInterval: 0.15)
            continue
        }
        activated = true
        let (action, match) = controls.scan(until: deadline)
        guard !cancelled(), process.isActive else { return nil }
        if action == .ongoing { return nil }
        if !pressed {
            switch action {
            case .login: return "请先在" + client.name + "中完成登录和首次设置，再重新呼叫。"
            case .ambiguous: return "发现多个通话入口，请在" + client.name + "中打开一个新对话再试。"
            case .press, .menu:
                guard let match = match, controls.pressOnce(match, action: action, cancelled: cancelled) else {
                    if action == .menu { return "未能点按豆包的「更多 → 打电话」。请确认聊天窗口可见且菜单中有「打电话」。" }
                    return "未确认操作结果，请查看" + client.name + "。为避免重复呼叫，已停止。"
                }
                pressed = true
                deadline = now() + 5
            default: break
            }
        }
        Thread.sleep(forTimeInterval: 0.3)
    }
    // A microphone prompt or a slow connection belongs to the client. Never
    // obscure it with a modal alert or infer conversation success from a press.
    if pressed || !activated || !process.isActive { return nil }
    if client == .cursor {
        return "请打开 Cursor 的 Agents Window，确认输入框为空且显示「Start voice chat」，再重新呼叫。"
    }
    return "未找到可用的通话按钮。请在" + client.name + "中完成首次设置并打开空白对话，再重新呼叫。"
}
