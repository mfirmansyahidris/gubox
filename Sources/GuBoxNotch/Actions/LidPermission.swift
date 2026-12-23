import Foundation
import GuBoxCore
import GuBoxKit

/// Changes the sleep setting as root after macOS's own password dialog; guBOX never sees
/// the password. AppleScript shows that dialog but blocks until it is answered, so a
/// short-lived second copy of this program does it, which also puts guBOX's name on it.
/// That copy takes no script, only which of these two it is: no other app can use it to
/// run something else as root under guBOX's name.
enum LidPermission {
    /// Starts the helper of the switch with this ID.
    case keepAwake(UUID)
    /// Puts the setting back to normal.
    case restore

    private static let flag = "--lid"

    /// `completion` gets false if the user cancelled or it failed.
    @MainActor
    func ask(completion: @escaping @MainActor (Bool) -> Void) {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        switch self {
        case .keepAwake(let id): process.arguments = [Self.flag, id.uuidString]
        case .restore: process.arguments = [Self.flag]
        }
        process.terminationHandler = { process in
            let succeeded = process.terminationStatus == 0
            DispatchQueue.main.async { completion(succeeded) }
        }
        do { try process.run() } catch { completion(false) }
    }

    /// In that second copy: does the work and returns its exit code. Nil in the app itself.
    static func runIfAsked() -> Int32? {
        let arguments = CommandLine.arguments
        guard arguments.count >= 2, arguments[1] == flag else { return nil }
        let script: String, prompt: String
        if arguments.count == 2 {
            script = LidSleepSwitch.restoreScript
            prompt = L10n.Island.awakeLidRestore
        } else {
            guard let id = UUID(uuidString: arguments[2]) else { return 1 }
            script = LidSleepSwitch.script(id: id)
            prompt = L10n.Island.awakeLidPrompt
        }
        let source = "do shell script \(quoted(script)) with prompt \(quoted(prompt)) with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? 0 : 1
    }

    /// As an AppleScript string.
    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
