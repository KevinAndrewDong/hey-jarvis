import Foundation

// Snapshot of the existing user preferences. Never mint a second call link.
struct CallState {
    let verified: Bool
    let running: Bool
    let supported: Bool
    let status: String
    let preferences: [String: Any]

    static var supportsVocalShortcuts: Bool {
        #if arch(arm64)
        if #available(macOS 15, *) { return true }
        #endif
        return false
    }

    var reason: String? {
        if !verified { return "应用签名校验失败，请检查安装" }
        if running {
            if status.hasPrefix("已暂停") { return "请在菜单栏的 Hey Jarvis 中恢复呼叫" }
            if status.contains("等待辅助功能授权") { return "请检查「Hey Jarvis」的辅助功能权限" }
            if status.hasSuffix(" · 已唤醒") { return "正在处理通话请求" }
        }
        if !supported && status.isEmpty { return "单击 Dock 图标呼叫。语音唤醒需要 macOS 15 或更高版本。" }
        return nil
    }

    var link: URL? {
        guard verified, supported else { return nil }
        return ShortcutLinks.link(preferences[ShortcutLinks.key] as? String)
    }

    var route: URL? { reason == nil ? link : nil }
}
