import Foundation

/// The two directions of an MTP connection. The phone's USB interface is one; tests use a made-up phone.
public protocol MTPLink: AnyObject {
    /// The largest USB packet towards the phone.
    var packetSize: Int { get }
    func send(_ data: Data, timeout: TimeInterval) throws
    /// One transfer from the phone, at most 1 MB.
    func receive(timeout: TimeInterval) throws -> Data
    func close()
}

public enum PhoneError: Error, Equatable {
    /// The phone was unplugged or stopped answering.
    case lost
    /// Another app on this Mac uses the phone.
    case inUse
    /// The phone refused, with its MTP answer.
    case refused(UInt16)
    case notFound
    case exists
    case full
    case notSupported
}
