import AppKit

// Run only from the installer. Refuse to close any other application or copy.
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path).standardizedFileURL
    guard let id = Bundle(url: url)?.bundleIdentifier,
          id == "local.heyjarvis.launcher" else { exit(1) }
    let instances = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        .filter { !$0.isTerminated && $0.bundleURL?.standardizedFileURL == url }
    for instance in instances {
        guard instance.terminate() else { exit(1) }
        let deadline = Date(timeIntervalSinceNow: 6)
        while !instance.isTerminated && Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        guard instance.isTerminated else { exit(1) }
    }
}
