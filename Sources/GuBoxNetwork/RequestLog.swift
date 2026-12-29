import Foundation

/// One line of the log. Headers, bodies and the part of a URL after "?" are never kept.
public struct Entry: Identifiable, Equatable, Sendable {
    public let id: Int
    public let start: Date
    public var process: String
    /// GET, POST and so on, or nil for a connection whose requests can't be seen.
    public var method: String?
    public var host: String
    public var path: String
    public var port: Int
    public var address: String
    public var status: Int?
    public var duration: TimeInterval?
    /// Bytes of the answer's body, as sent over the network.
    public var size: Int
    public var failure: String?
    public var isNewHost: Bool
    /// Its server is on a `ThreatList`.
    public var isSuspicious = false

    public var url: String { host + path }
    public var isError: Bool { failure != nil || (status ?? 0) >= 400 }
}

public struct EntryFilter: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case get = "GET", post = "POST", other = "Other", connection = "Connection" }

    public var url = ""
    /// Only this program, or nil for all.
    public var process: String?
    public var address = ""
    public var port = ""
    public var kinds: Set<Kind> = []
    public var errorsOnly = false
    public var newHostsOnly = false
    public var suspiciousOnly = false
    /// Only lines from the last so many seconds.
    public var seconds: TimeInterval?

    public init() {}

    public func matches(_ entry: Entry, now: Date) -> Bool {
        if let seconds, now.timeIntervalSince(entry.start) > seconds { return false }
        if let process, entry.process != process { return false }
        if errorsOnly, !entry.isError { return false }
        if newHostsOnly, !entry.isNewHost { return false }
        if suspiciousOnly, !entry.isSuspicious { return false }
        if !port.isEmpty, String(entry.port) != port { return false }
        if !address.isEmpty, !entry.address.hasPrefix(address) { return false }
        if !kinds.isEmpty {
            let kind: Kind = switch entry.method {
            case nil: .connection
            case "GET": .get
            case "POST": .post
            default: .other
            }
            if !kinds.contains(kind) { return false }
        }
        if url.hasPrefix("-") {
            let text = url.dropFirst()
            return text.isEmpty || !entry.url.localizedCaseInsensitiveContains(text)
        }
        return url.isEmpty || entry.url.localizedCaseInsensitiveContains(url)
    }
}

/// The newest lines of a recording, up to `limit`. Ids run without gaps, so an entry is
/// found by its place.
public struct RequestLog {
    public private(set) var entries: [Entry] = []
    public private(set) var firstID = 0
    public let limit: Int

    public init(limit: Int = 50_000) { self.limit = limit }

    /// Adds a new entry or replaces the one with the same id.
    public mutating func apply(_ entry: Entry) {
        if entries.isEmpty, entry.id >= firstID { firstID = entry.id }
        let index = entry.id - firstID
        if index < 0 { return }
        if index < entries.count { entries[index] = entry } else if index == entries.count { entries.append(entry) }
        // Dropped in blocks: moving the whole array for every new line would be slow.
        if entries.count >= limit + limit / 10 {
            let extra = entries.count - limit
            entries.removeFirst(extra)
            firstID += extra
        }
    }

    public mutating func clear() {
        firstID += entries.count
        entries = []
    }

    public subscript(id id: Int) -> Entry? {
        let index = id - firstID
        return entries.indices.contains(index) ? entries[index] : nil
    }
}
