import Foundation

@main
struct PanelChecks {
    static func main() throws {
        let name = "test.heyjarvis.panel." + UUID().uuidString
        let prefs = UserDefaults(suiteName: name)!
        defer { prefs.removePersistentDomain(forName: name) }
        let old = ShortcutLinks(defaults: prefs)
        let saved = prefs.persistentDomain(forName: name)!
        let unavailable = CallState(verified: true, running: true, supported: false,
                                    status: "", preferences: saved)
        precondition(unavailable.reason?.contains("本地") == true)
        precondition(unavailable.link == nil)
        var local = saved
        local["preferLocal"] = true
        let localChoice = CallState(verified: true, running: true, supported: true,
                                    status: "", preferences: local)
        precondition(localChoice.reason?.contains("切换到人声快捷指令") == true)
        precondition(localChoice.route == nil)
        func panel(_ status: String = "", pinned: Bool = true, supported: Bool = true,
                   running: Bool = true, domain: [String: Any]? = nil) -> CallState {
            CallState(verified: pinned, running: running, supported: supported, status: status,
                      preferences: domain ?? saved)
        }
        precondition(panel("等待辅助功能授权").reason?.contains("Hey Jarvis") == true)
        precondition(panel("已暂停快捷指令呼叫").reason?.contains("Hey Jarvis") == true)
        let route = panel().route
        precondition(route == old.url && old.accepts([route!]))
        precondition(panel(pinned: false).route == nil)
        precondition(panel(supported: false).route == nil)
        precondition(panel("已暂停快捷指令呼叫").route == nil)
        precondition(panel("等待辅助功能授权").route == nil)
        precondition(panel("Dot · 已唤醒").route == nil)
        precondition(panel("已暂停快捷指令呼叫", running: false).route == route)
        precondition(panel(domain: [:]).route == nil)
        precondition(panel(domain: ["shortcutID.dot": UUID().uuidString]).route == nil)
        var invalid = saved
        invalid[ShortcutLinks.key] = "bad/fragment"
        precondition(panel(domain: invalid).route == nil)
        precondition(panel("Dot · 官方通话界面已打开").route != nil)
        precondition((prefs.persistentDomain(forName: name)! as NSDictionary).isEqual(to: saved))
        print("PASS default assistant link, invalid states blocked, defaults unchanged")
    }
}
