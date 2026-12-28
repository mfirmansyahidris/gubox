import Foundation

/// Moves files. The tests have one of their own.
public protocol FileMover: Sendable {
    /// Keeps the name. Nothing by that name may be in the folder.
    func move(_ url: URL, into folder: URL) throws
    /// Returns where it is now.
    func trash(_ url: URL) throws -> URL
    /// For good. Follows no links.
    func erase(_ url: URL) throws
}

public enum MoveError: Error, Equatable {
    /// The user has not let guBOX ask Finder, or said no to the password.
    case notAllowed, cancelled
    case failed
}

/// macOS keeps apps from moving other apps, and the Trash from being read. Finder may do
/// both, and asks for a password by itself where one is needed.
public struct SystemMover: FileMover {
    public init() {}

    public func move(_ url: URL, into folder: URL) throws {
        if url.pathExtension == "app" { return try Finder.move(url, into: folder) }
        do {
            try FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent))
        } catch where url.path.contains("/.Trash/") {
            try Finder.move(url, into: folder)
        }
    }

    public func trash(_ url: URL) throws -> URL {
        var place: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &place)
        guard let place else { throw MoveError.failed }
        return place as URL
    }

    /// macOS allows this for other apps only with App Management on.
    public func erase(_ url: URL) throws { try FileManager.default.removeItem(at: url) }
}

private enum Finder {
    private static let move = AEEventID(0x6D6F_7665) // 'move'
    private static let to = AEKeyword(0x696E_7368) // 'insh'

    static func move(_ url: URL, into folder: URL) throws {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite), eventID: move,
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder"),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(fileURL: url), forKeyword: keyDirectObject)
        event.setParam(NSAppleEventDescriptor(fileURL: folder), forKeyword: to)
        let reply: NSAppleEventDescriptor
        do {
            // Long enough to type a password.
            reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 300)
        } catch {
            throw Self.error((error as NSError).code)
        }
        if let code = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value, code != 0 { throw Self.error(Int(code)) }
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(url.lastPathComponent).path) else { throw MoveError.failed }
    }

    private static func error(_ code: Int) -> MoveError {
        switch code {
        case Int(errAEEventNotPermitted): .notAllowed
        case Int(userCanceledErr), -8087: .cancelled // -8087: Finder's own, for the password.
        default: .failed
        }
    }
}
