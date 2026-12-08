import Foundation

// Snapshot of the existing user preferences. Never mint a second call link.
struct CallState {
    let verified: Bool
    let running: Bool
    let supported: Bool
    let status: String
    let preferences: [String: Any]

    var system: Bool {
        WakeMode(supported: supported, preferLocal: preferences["preferLocal"] as? Bool == true) == .system
    }

    var reason: String? {
        if !verified { return "应用签名校验失败，请检查安装" }
        if !supported { return "这台 Mac 仅支持本地唤醒，请在菜单栏的 Hey Jarvis 中设置口令" }
        if !system { return "请在菜单栏的 Hey Jarvis 中切换到人声快捷指令" }
        guard running else { return nil }
        if status.hasPrefix("已暂停") { return "请在菜单栏的 Hey Jarvis 中允许快捷指令呼叫" }
        if status.contains("等待辅助功能授权") { return "请检查「Hey Jarvis」的辅助功能权限" }
        if status.hasSuffix(" · 已唤醒") || status.hasSuffix(" · 正在挂断") {
            return "正在处理通话请求"
        }
        return nil
    }

    var link: URL? {
        guard verified, system else { return nil }
        return ShortcutLinks.link(preferences[ShortcutLinks.key] as? String)
    }

    var route: URL? { reason == nil ? link : nil }
}
