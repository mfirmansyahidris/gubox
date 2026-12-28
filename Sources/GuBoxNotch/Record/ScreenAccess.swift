import AppKit

/// The Screen Recording permission, for recording and for Present's zoom. macOS lists it under
/// guBOX, the app guBOX Notch is inside.
@MainActor
enum ScreenAccess {
    private static let askedKey = "island.present.zoomAsked"
    private static let flag = "--screen-access"
    private static var waiting: Task<Void, Never>?
    /// It was allowed while the user was in System Settings, and counts after opening again.
    static var onAllowed: (() -> Void)?

    /// macOS answers once and keeps to it until guBOX Notch is opened again.
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }
    static var wasAsked: Bool { UserDefaults.standard.bool(forKey: askedKey) }

    /// The first time macOS asks by itself; after that only its settings can allow it.
    static func ask() {
        if wasAsked {
            IslandUI.openPrivacySettings("Privacy_ScreenCapture")
        } else {
            UserDefaults.standard.set(true, forKey: askedKey)
            CGRequestScreenCaptureAccess()
        }
        waiting?.cancel()
        waiting = Task {
            if await wait(isInSettings: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences" },
                          isAllowed: isAllowedNow) { onAllowed?() }
        }
    }

    /// Looks every 2 seconds, for 10 minutes, and only while the user is in System Settings or
    /// has just left it. False when it was not allowed by then.
    static func wait(rounds: Int = 300, every pause: Duration = .seconds(2), isInSettings: () -> Bool, isAllowed: () async -> Bool) async -> Bool {
        var wasInSettings = false
        for _ in 0..<rounds {
            guard (try? await Task.sleep(for: pause)) != nil else { return false }
            let isIn = isInSettings()
            if isIn || wasInSettings, await isAllowed() { return !Task.isCancelled }
            wasInSettings = isIn
        }
        return false
    }

    /// The answer a newly opened guBOX Notch would get, from a short-lived second copy of it.
    private static func isAllowedNow() async -> Bool {
        await withCheckedContinuation { answer in
            let process = Process()
            process.executableURL = Bundle.main.executableURL
            process.arguments = [flag]
            process.terminationHandler = { answer.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch { answer.resume(returning: false) }
        }
    }

    /// In that second copy: its exit code. Nil in the app itself.
    static func runIfAsked() -> Int32? {
        guard CommandLine.arguments.dropFirst().first == flag else { return nil }
        return isAllowed ? 0 : 1
    }
}
