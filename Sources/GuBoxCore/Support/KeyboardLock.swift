import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem

/// The keyboard that is part of a MacBook; other keyboards are never touched.
public enum BuiltInKeyboard {
    /// One entry of macOS's per-keyboard map: a key and what it types instead.
    public struct Remap: Equatable, Sendable {
        public var key: UInt64
        public var types: UInt64

        public init(key: UInt64, types: UInt64) {
            self.key = key
            self.types = types
        }
    }

    public static let exists = withService { _ in true } ?? false

    /// The map in place, the user's own if there is one.
    public static var map: [Remap] {
        let map = withService { IOHIDServiceClientCopyProperty($0, "UserKeyMapping" as CFString) as? [[String: Any]] }
        guard let map = map ?? nil else { return [] }
        return map.compactMap { entry in
            guard let key = entry[keyName] as? NSNumber, let types = entry[typesName] as? NSNumber else { return nil }
            return Remap(key: key.uint64Value, types: types.uint64Value)
        }
    }

    /// Whether the keys are really off. macOS stores any map, but its keyboard filter leaves
    /// out one with letters or digits when the app has no Input Monitoring permission, and
    /// says nothing. So this asks the filter itself.
    static var isOff: Bool {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        return isOff(in: IOHIDEventSystemClientCopyProperty(client, "ServiceRecords" as CFString) as? [[String: Any]] ?? [])
    }

    static func isOff(in records: [[String: Any]]) -> Bool {
        records.contains { record in
            record["Built-In"] as? Bool == true && (record["ServiceFilterDebug"] as? [[String: Any]] ?? []).contains { filter in
                let map = (filter["plugin"] as? [String: Any])?["UserKeyMapping"] as? [[String: Any]] ?? []
                return map.contains { ($0["Src"] as? NSNumber)?.uint64Value == letterA && ($0["Dst"] as? NSNumber)?.uint64Value == nothing }
            }
        }
    }

    static func set(_ map: [Remap]) {
        _ = withService {
            IOHIDServiceClientSetProperty($0, "UserKeyMapping" as CFString,
                                          map.map { [keyName: $0.key, typesName: $0.types] } as CFArray)
        }
    }

    static let nothing: UInt64 = 0x7_0000_0000
    private static let letterA = nothing + 0x04

    /// Every key to "no key", a HID usage that types nothing: the keyboard page, Fn, and
    /// what the top row does without Fn (brightness, Mission Control, media and volume).
    static let lockedMap: [Remap] = {
        let typing = (0x04...0xE7).map { nothing + $0 }
        let topRow: [UInt64] = [
            0xFF_0000_0003, 0xFF_0000_0004, 0xFF_0000_0005, 0xFF_0000_0008, 0xFF_0000_0009,
            0xFF01_0000_0001, 0xFF01_0000_0002, 0xFF01_0000_0003, 0xFF01_0000_0004, 0xFF01_0000_0010, 0x1_0000_009B,
            0xC_0000_006F, 0xC_0000_0070, 0xC_0000_00B3, 0xC_0000_00B4, 0xC_0000_00B5, 0xC_0000_00B6, 0xC_0000_00B8,
            0xC_0000_00CD, 0xC_0000_00CF, 0xC_0000_00E2, 0xC_0000_00E9, 0xC_0000_00EA, 0xC_0000_0221
        ]
        return (typing + topRow).map { Remap(key: $0, types: nothing) }
    }()

    private static let keyName = "HIDKeyboardModifierMappingSrc"
    private static let typesName = "HIDKeyboardModifierMappingDst"

    /// Nil without a built-in keyboard. The service only works while its client is there, and
    /// using it any longer crashes, so it stays in here.
    private static func withService<T>(_ body: (IOHIDServiceClient) -> T) -> T? {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        return withExtendedLifetime(client) {
            services.first {
                IOHIDServiceClientConformsTo($0, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0
                    && IOHIDServiceClientCopyProperty($0, "Built-In" as CFString) as? Bool == true
            }.map(body)
        }
    }

    /// The command that puts `map` on the built-in keyboard.
    static func command(_ map: [Remap], hidutil: String) -> String {
        let entries = map.map { "{\"\(keyName)\":\($0.key),\"\(typesName)\":\($0.types)}" }.joined(separator: ",")
        return "'\(hidutil)' property --matching '{\"Built-In\":1,\"PrimaryUsagePage\":1,\"PrimaryUsage\":6}'"
            + " --set '{\"UserKeyMapping\":[\(entries)]}'"
    }
}

/// Turns the built-in keyboard off for a while. macOS keeps the change when the app that
/// made it is gone, so a small shell takes it back: after the time is up, or as soon as this
/// object lets go of the shell's input, which macOS also does when the app quits, crashes or
/// hangs until it is closed by force. A restart takes it back too.
public final class KeyboardLock {
    private let shell = Process()
    private let input = Pipe()

    /// Nil when macOS refuses: it asks for Input Monitoring the first time. `onEnd` is
    /// called, on any thread, when the keyboard works again, and also after a refusal.
    public init?(seconds: Int, onEnd: @escaping @Sendable () -> Void) {
        // Locked still by a shell that was killed: that map is not the user's.
        let before = BuiltInKeyboard.map
        let script = Self.script(seconds: seconds, restoring: before == BuiltInKeyboard.lockedMap ? [] : before)
        // The shell first: from here on it takes back whatever happens.
        guard start(script, onEnd: onEnd) else { return nil }
        BuiltInKeyboard.set(BuiltInKeyboard.lockedMap)
        guard BuiltInKeyboard.isOff else { return nil }
    }

    init?(script: String, onEnd: @escaping @Sendable () -> Void) {
        guard start(script, onEnd: onEnd) else { return nil }
    }

    private func start(_ script: String, onEnd: @escaping @Sendable () -> Void) -> Bool {
        // Not passed on to the terminal's shells: they would keep the input open.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETFD, FD_CLOEXEC)
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", script]
        shell.standardInput = input
        shell.standardOutput = FileHandle.nullDevice
        shell.standardError = FileHandle.nullDevice
        shell.terminationHandler = { _ in onEnd() }
        return (try? shell.run()) != nil
    }

    deinit { unlock() }

    static func script(seconds: Int, restoring map: [BuiltInKeyboard.Remap], hidutil: String = "/usr/bin/hidutil") -> String {
        // Emptied first, which macOS never refuses: a refused map would leave the keys off.
        let commands = [BuiltInKeyboard.command([], hidutil: hidutil)]
            + (map.isEmpty ? [] : [BuiltInKeyboard.command(map, hidutil: hidutil)])
        return """
        restore() { \(commands.joined(separator: "; ")); }
        trap 'restore; exit' HUP INT TERM
        read -r -t \(seconds) line
        restore
        """
    }

    public func unlock() { try? input.fileHandleForWriting.close() }
}
