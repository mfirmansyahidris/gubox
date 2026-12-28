import AppKit

extension GuBoxProcess {
    /// Quits this app and opens it again. Some permissions, such as Screen Recording, count only
    /// for an app opened after they were given. A small shell waits for this one to be gone, so
    /// that two copies never run at once.
    @MainActor
    public static func reopen() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        let wait = "for i in $(seq 100); do kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null || break; sleep 0.1; done"
        process.arguments = ["-c", wait + "; exec /usr/bin/open -g \"$0\"", Bundle.main.bundlePath]
        guard (try? process.run()) != nil else { return }
        NSApp.terminate(nil)
    }
}
