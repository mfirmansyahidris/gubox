import Foundation
import IOKit

public struct Fan: Equatable, Sendable {
    /// Turns per minute; 0 while it stands still.
    public var speed: Double
    public var minimum: Double
    public var maximum: Double

    public init(speed: Double, minimum: Double, maximum: Double) {
        self.speed = speed
        self.minimum = minimum
        self.maximum = maximum
    }
}

/// Reads the fans from the system management controller, as most monitors do. It only
/// reads: setting a speed would need root.
public final class FanReader {
    private var connection: io_connect_t = 0

    public init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        IOServiceOpen(service, MachTask.current, 0, &connection)
        IOObjectRelease(service)
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    /// Empty on Macs without a fan.
    public func read() -> [Fan] {
        guard connection != 0, let count = value(of: "FNum")?.first, count > 0 else { return [] }
        return (0..<min(count, 8)).compactMap { index in
            guard let speed = float("F\(index)Ac"), let minimum = float("F\(index)Mn"), let maximum = float("F\(index)Mx"),
                  maximum > 0 else { return nil }
            return Fan(speed: speed, minimum: minimum, maximum: maximum)
        }
    }

    private func float(_ key: String) -> Double? {
        guard let bytes = value(of: key), bytes.count == 4 else { return nil }
        return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
    }

    // The controller's request and reply share one 80-byte layout: the key at 0, the size and
    // type of its value from 28, the result at 40, the command at 42 and the value from 48.
    private static let size = 80
    private static let keyInfo = 28..<32
    private enum Request: UInt8 { case value = 5, info = 9 }

    private func value(of key: String) -> [UInt8]? {
        var message = [UInt8](repeating: 0, count: Self.size)
        message.replaceSubrange(0..<4, with: key.utf8.reversed())
        guard let info = send(.info, message) else { return nil }
        message.replaceSubrange(Self.keyInfo, with: info[Self.keyInfo])
        return send(.value, message).map { Array($0[48..<(48 + min(Int(info[28]), 32))]) }
    }

    private func send(_ request: Request, _ message: [UInt8]) -> [UInt8]? {
        var message = message
        message[42] = request.rawValue
        var reply = [UInt8](repeating: 0, count: Self.size)
        var size = Self.size
        let result = IOConnectCallStructMethod(connection, 2, message, message.count, &reply, &size)
        return result == KERN_SUCCESS && reply[40] == 0 ? reply : nil
    }
}
