import Foundation
import CoreGraphics

@main
struct NativeChecks {
    static func main() {
        let suite = "test.heyjarvis." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let calls = CallRequests(defaults: defaults)
        let slow = calls.begin()!
        precondition(calls.begin() == nil)
        calls.setPaused(true)
        precondition(slow.isCancelled && !calls.finish(slow))
        let relaunched = CallRequests(defaults: defaults)
        precondition(relaunched.paused && relaunched.begin() == nil)
        relaunched.setPaused(false)
        let stale = relaunched.begin()!
        relaunched.cancel()
        let fresh = relaunched.begin()!
        precondition(stale.isCancelled && !relaunched.finish(stale))
        precondition(relaunched.finish(fresh) && !relaunched.finish(fresh))
        precondition(!CallRequests(defaults: defaults).paused)
        let links = ShortcutLinks(defaults: defaults)
        let link = links.url
        precondition(link.scheme == "heyjarvis" && link.host == "call" && link.path.hasPrefix("/default/"))
        precondition(links.accepts([link]))
        defaults.set("doubao", forKey: "preferredVoiceAssistant")
        precondition(ShortcutLinks(defaults: defaults).accepts([link]))
        precondition(!links.accepts([]) && !links.accepts([link, link]))
        for invalid in ["heydot://call/dot", link.absoluteString + "?route=codex",
                        link.absoluteString.replacingOccurrences(of: "/default/", with: "/codex/"),
                        link.absoluteString.replacingOccurrences(of: "heyjarvis:", with: "heydot:"),
                        "heyjarvis://call/default/" + UUID().uuidString,
                        link.absoluteString + "#fragment", "https://call/dot"] {
            precondition(!links.accepts([URL(string: invalid)!]))
        }
        var launch = ShortcutLaunch()
        precondition(!launch.receive(valid: false) && launch.finish() == .ignore)
        precondition(launch.receive(valid: true) && !launch.receive(valid: false))
        var cold = ShortcutLaunch()
        precondition(!cold.receive(valid: true) && !cold.receive(valid: true))
        precondition(cold.finish() == .call)
        var plain = ShortcutLaunch()
        precondition(plain.finish() == .normal)
        print("PASS pause, default assistant link and launch delivery")
        let box = CGRect(x: -400, y: 34, width: 28, height: 28)
        precondition(VoiceButton.clickPoint(in: box) == CGPoint(x: -386, y: 48))
        precondition(VoiceButton.clickPoint(in: .zero) == nil)
        precondition(VoiceButton.clickPoint(in: .infinite) == nil)
        precondition(VoiceButton.clickPoint(in: CGRect(x: 0, y: 0, width: 400, height: 720)) == nil)
        precondition(CodexVoiceFailure.matches("Voice chat couldn’t start"))
        precondition(CodexVoiceFailure.matches("Voice chat couldn't start"))
        precondition(CodexVoiceFailure.matches("无法启动语音聊天"))
        precondition(!CodexVoiceFailure.matches("Starting voice chat"))
        precondition(!CodexVoiceFailure.matches("Try again"))
        precondition(CodexVoiceFailure(detail: "Voice chat took too long to start") == .timeout)
        precondition(CodexVoiceFailure(detail: "Check your microphone") == .other)
        precondition(VoiceButton("Try again") == nil)
        precondition(VoiceButton.accepts(role: "AXCheckBox", subrole: "AXToggleButton", for: .dot))
        precondition(!VoiceButton.accepts(role: "AXCheckBox", subrole: nil, for: .dot))
        precondition(!VoiceButton.accepts(role: "AXCheckBox", subrole: "AXToggleButton", for: .codex))
        precondition(!VoiceButton.accepts(role: "AXLink", subrole: nil, for: .dot))
        precondition(VoiceButton.accepts(role: "AXButton", subrole: nil, for: .codex))
        for name in ["Activity", "Customize", "Your dot actions", "Open browser"] {
            precondition(VoiceButton(name, for: .dot) == nil)
        }
        precondition(VoiceButton(" Start new voice chat ") == .start)
        precondition(VoiceButton("开始语音聊天") == .start)
        precondition(VoiceButton("End voice chat") == .end)
        precondition(VoiceButton("停止语音聊天") == .end)
        for other in ["语音输入", "Start dictation", "Stop", "End call", "语音", "Toggle voice chat", "Start voice chat please"] {
            precondition(VoiceButton(other) == nil)
        }
        precondition(VoiceButton("Start call", for: .dot) == .start)
        precondition(VoiceButton("开始通话", for: .dot) == .start)
        precondition(VoiceButton("Hang up", for: .dot) == .end)
        precondition(VoiceButton("开始语音聊天", for: .dot) == nil)
        precondition(VoiceButton("Start call", for: .codex) == nil)
        precondition(VoiceButton("Call", for: .dot) == nil)
        precondition(Destination.dot.url.absoluteString == "codex://dots")
        precondition(Destination.codex.url.absoluteString == "codex://new?mode=codex")
        var gate = VoiceGate()
        precondition(gate.accept(at: 2))
        precondition(!gate.accept(at: 9))
        gate.done(at: 10)
        precondition(!gate.accept(at: 11))
        precondition(gate.accept(at: 12))
        print("PASS native labels, cooldown and duplicate events")
    }
}
