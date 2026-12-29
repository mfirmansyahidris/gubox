import Foundation

/// guBOX Mic: the audio driver that makes guBOX Voice show up as a microphone. It is inside
/// guBOX Voice.app, and macOS only loads it from a folder that needs an administrator's
/// password.
///
/// macOS shows its own password dialog; guBOX never sees the password. AppleScript shows that
/// dialog but blocks until it is answered, so a second, short-lived copy of guBOX Voice does
/// it. That copy takes no script, only which of these two it is: no other app can use it to
/// run something else as root under guBOX's name.
public enum VoiceDriver: String, Sendable {
    case install
    case remove

    public enum State: Equatable, Sendable { case missing, outdated, installed }

    private static let flag = "--driver"
    private static let fileName = "guBOX Mic.driver"
    static let folder = URL(fileURLWithPath: "/Library/Audio/Plug-Ins/HAL", isDirectory: true)
    private static var installed: URL { folder.appendingPathComponent(fileName, isDirectory: true) }
    private static func bundled(in app: URL) -> URL { app.appendingPathComponent("Contents/Resources/\(fileName)", isDirectory: true) }

    public static var isInstalled: Bool { FileManager.default.fileExists(atPath: installed.path) }

    public static var state: State {
        state(installed: version(installed), bundled: GuBoxFeature.voice.appURL.flatMap { version(bundled(in: $0)) })
    }

    static func state(installed: Int?, bundled: Int?) -> State {
        guard let installed else { return .missing }
        return installed < bundled ?? 0 ? .outdated : .installed
    }

    private static func version(_ driver: URL) -> Int? {
        let info = NSDictionary(contentsOf: driver.appendingPathComponent("Contents/Info.plist"))
        return (info?["CFBundleVersion"] as? String).flatMap(Int.init)
    }

    /// False if the user cancelled or it failed.
    @MainActor
    public func run() async -> Bool {
        guard let app = GuBoxFeature.voice.appURL else { return self == .remove && runHere() }
        let process = Process()
        process.executableURL = app.appendingPathComponent("Contents/MacOS/GuBoxVoice")
        process.arguments = [Self.flag, rawValue]
        return await withCheckedContinuation { done in
            process.terminationHandler = { done.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                done.resume(returning: false)
            }
        }
    }

    /// In that second copy: does the work and returns its exit code. Nil in the app itself.
    public static func runIfAsked() -> Int32? {
        let arguments = CommandLine.arguments
        guard arguments.count == 3, arguments[1] == flag else { return nil }
        return VoiceDriver(rawValue: arguments[2])?.runHere() == true ? 0 : 1
    }

    /// Asks for the password in this process and waits for the answer.
    public func runHere() -> Bool {
        let script: String, prompt: String
        switch self {
        case .install:
            script = Self.installScript(from: Self.bundled(in: Bundle.main.bundleURL), to: Self.folder)
            prompt = L10n.Voice.driverInstallPrompt
        case .remove:
            script = Self.removeScript(in: Self.folder)
            prompt = L10n.Voice.driverRemovePrompt
        }
        let source = "do shell script \(Self.quoted(script + Self.restart)) with prompt \(Self.quoted(prompt)) with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil
    }

    /// Core Audio looks for drivers only when it starts; macOS starts it again by itself.
    private static let restart = "\n/usr/bin/killall coreaudiod || true"

    /// Copies the driver to a place only root can change, checks it there, and only then puts
    /// it where macOS loads it from. The mark macOS puts on downloads goes: the user already
    /// allowed guBOX to open, and this is part of it.
    static func installScript(from source: URL, to folder: URL) -> String {
        """
        set -e
        T=$(/usr/bin/mktemp -d /private/var/tmp/gubox.XXXXXX)
        trap '/bin/rm -rf "$T"' EXIT
        D="$T/driver"
        /bin/cp -R \(shell(source.path)) "$D"
        /usr/bin/xattr -cr "$D"
        /bin/chmod -R u+w,go-w,a+rX "$D"
        /usr/bin/codesign --verify --strict "$D"
        /bin/mkdir -p \(shell(folder.path))
        /bin/rm -rf \(shell(folder.appendingPathComponent(fileName).path))
        /bin/mv "$D" \(shell(folder.appendingPathComponent(fileName).path))
        """
    }

    static func removeScript(in folder: URL) -> String {
        "set -e\n/bin/rm -rf \(shell(folder.appendingPathComponent(fileName).path))"
    }

    private static func shell(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// As an AppleScript string.
    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
