import Foundation
import IOKit

/// The lid of a MacBook, as macOS reports it. Needs no permission.
public enum LidReader {
    /// Nil on a Mac without a lid.
    public static var isClosed: Bool? { flag("AppleClamshellState") }

    /// The `disablesleep` power setting: while on, the Mac never sleeps, lid closed or not.
    public static var sleepIsDisabled: Bool { flag("SleepDisabled") ?? false }

    private static func flag(_ key: String) -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
    }
}

/// Turns the `disablesleep` power setting on and off. Only root may change it, so `script`
/// has to be started as root, once: it leaves a small shell waiting on a pipe that this
/// object holds open. The setting goes back to normal when the pipe closes, which macOS
/// also does when this process quits or crashes.
public final class LidSleepSwitch {
    public let id = UUID()
    private let path: String
    private var pipe: Int32

    public init?() {
        path = Self.path(id)
        guard mkfifo(path, 0o600) == 0 else { return nil }
        // Not passed on to the terminal's shells: they would keep the pipe open.
        pipe = open(path, O_RDWR | O_CLOEXEC)
        guard pipe >= 0 else { unlink(path); return nil }
    }

    deinit { close() }

    /// `set -m` gives the waiting shell a process group of its own, so it outlives this
    /// app long enough to put the setting back.
    public static func script(id: UUID, pmset: String = "/usr/bin/pmset") -> String {
        """
        exec 3<\(quoted(path(id))) || exit 1
        set -m
        {
          trap '\(pmset) -a disablesleep 0; exit' TERM INT HUP
          while read -r want <&3; do
            case $want in
              1) \(pmset) -a disablesleep 1 ;;
              0) \(pmset) -a disablesleep 0 ;;
            esac
          done
          \(pmset) -a disablesleep 0
        } </dev/null >/dev/null 2>&1 &
        """
    }

    /// For a Mac that lost power while the setting was on. Also as root.
    public static let restoreScript = "/usr/bin/pmset -a disablesleep 0"

    private static func path(_ id: UUID) -> String { NSTemporaryDirectory() + "gubox-lid-" + id.uuidString }

    /// As one word for the shell, whatever is in it.
    private static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The script has the pipe open now, or never will: its name can go.
    public func scriptReturned() { unlink(path) }

    public func set(_ disabled: Bool) {
        guard pipe >= 0 else { return }
        _ = (disabled ? "1\n" : "0\n").withCString { write(pipe, $0, 2) }
    }

    public func close() {
        guard pipe >= 0 else { return }
        Darwin.close(pipe)
        pipe = -1
        unlink(path)
    }
}
