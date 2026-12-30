import Foundation

public struct DriveItem: Equatable {
    public var name: String
    public var isFolder: Bool
    public var size: UInt64
    public var modified: Date?
}

/// What the drive in Finder shows. A path is the names on the way from the top, which is empty.
public protocol DriveFiles: AnyObject {
    func item(at path: [String]) throws -> DriveItem?
    func children(of path: [String]) throws -> [DriveItem]
    /// Fewer bytes than asked for only at the end of the file.
    func read(_ path: [String], from offset: UInt64, count: Int) throws -> Data
    /// Makes the file or replaces it.
    func write(_ file: FileHandle, size: UInt64, to path: [String]) throws
    func makeFolder(_ path: [String]) throws
    func delete(_ path: [String]) throws
    /// Fails when something is at `new` already.
    func move(_ path: [String], to new: [String]) throws
    func space() throws -> (total: UInt64, free: UInt64)
}
