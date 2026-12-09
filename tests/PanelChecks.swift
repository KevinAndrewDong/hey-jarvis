import Foundation

// Use a disposable status file. Never start the menu or request Accessibility.
let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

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
        precondition(unavailable.reason?.contains("Dock") == true, "macOS 13 and 14 use Dock calling only")
        precondition(unavailable.link == nil)
        var local = saved
        local["preferLocal"] = true
        local["wakePhrase"] = "Legacy phrase"
        let localChoice = CallState(verified: true, running: true, supported: true,
                                    status: "", preferences: local)
        precondition(localChoice.route == old.url, "An old local preference must not block a recorded shortcut")
        precondition(localChoice.reason == nil)
        func panel(_ status: String = "", pinned: Bool = true, supported: Bool = true,
                   running: Bool = true, domain: [String: Any]? = nil) -> CallState {
            CallState(verified: pinned, running: running, supported: supported, status: status,
                      preferences: domain ?? saved)
        }
        precondition(panel("等待辅助功能授权").reason?.contains("Hey Jarvis") == true)
        precondition(panel("已暂停呼叫").reason?.contains("Hey Jarvis") == true)
        let route = panel().route
        precondition(route == old.url && old.accepts([route!]))
        precondition(panel(pinned: false).route == nil)
        precondition(panel(supported: false).route == nil)
        precondition(panel("已暂停快捷指令呼叫").route == nil)
        precondition(panel("等待辅助功能授权").route == nil)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: support) }
        let dialer = Dialer()
        let pending = dialer.requests.begin()!
        let file = support.appendingPathComponent("status.txt")
        func current() throws -> CallState {
            panel(try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        dialer.update("Dot · 已唤醒")
        let busy = try current()
        precondition(busy.route == nil)
        dialer.cancelCall()
        precondition(pending.isCancelled && !dialer.requests.finish(pending))
        let cancelled = try current()
        precondition(cancelled.route == route, "Switching assistants must unblock setup immediately")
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
