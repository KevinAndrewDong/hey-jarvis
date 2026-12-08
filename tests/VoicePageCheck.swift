import AppKit
import ApplicationServices

// Read-only smoke check. Open the official page first. No audio or AXPress.
@main
struct VoicePageCheck {
    static func main() {
        guard CommandLine.arguments.count == 3,
              let route = Destination(rawValue: CommandLine.arguments[1]),
              ["start", "end"].contains(CommandLine.arguments[2]),
              AXIsProcessTrusted(),
              let client = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").first,
              client.isActive else { print("Need the active ChatGPT page and Accessibility permission"); exit(2) }
        let controls = Controls(client, destination: route)
        let expected = CommandLine.arguments[2] == "start" ? controls.start : controls.end
        print(route.rawValue, "start", controls.start != nil, "end", controls.end != nil)
        guard controls.window != nil, expected != nil else { exit(1) }
    }
}
