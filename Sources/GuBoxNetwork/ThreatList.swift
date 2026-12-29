import Foundation

/// Servers reported for malware, phishing, scams or spam, kept on this Mac: every connection is
/// checked here and nothing about it leaves the Mac. Each list is a file of sorted 8-byte
/// hashes that macOS reads in only where it is looked at, so 130,000 domains take 1 MB.
public struct ThreatList: Sendable {
    struct Source: Sendable {
        let name: String
        let url: URL
        /// Fewer entries than this means that the download went wrong.
        let least: Int
    }

    /// The first one must arrive. Feodo Tracker is often empty, and may be gone one day.
    static let sources = [
        Source(name: "hagezi-tif-mini", url: URL(string: "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/tif.mini-onlydomains.txt")!, least: 50_000),
        Source(name: "feodo-tracker", url: URL(string: "https://feodotracker.abuse.ch/downloads/ipblocklist_recommended.txt")!, least: 0)
    ]

    public enum Failure: Error { case download, incomplete }

    /// When the first list was downloaded.
    public let updated: Date
    private let lists: [Data]

    /// Nil before the first download.
    public init?(in folder: URL) {
        let files = Self.sources.map { Self.file($0, in: folder) }
        guard let date = try? FileManager.default.attributesOfItem(atPath: files[0].path)[.modificationDate] as? Date else { return nil }
        updated = date
        lists = files.compactMap { try? Data(contentsOf: $0, options: .alwaysMapped) }.filter { !$0.isEmpty && $0.count % 8 == 0 }
    }

    /// Once a day, as often as the lists change on GitHub, and 10 minutes after a try that failed.
    public static func isDue(updated: Date?, lastTry: Date?, now: Date = Date()) -> Bool {
        if let lastTry, abs(now.timeIntervalSince(lastTry)) < 600 { return false }
        return updated.map { abs(now.timeIntervalSince($0)) >= 86_400 } ?? true
    }

    /// Downloads the lists again. One that fails keeps what it had.
    public static func download(to folder: URL, using given: (@Sendable (URL) async throws -> Data)? = nil) async throws -> ThreatList {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, source) in sources.enumerated() {
            // The lists are used once both have been tried, so the second gets less time.
            do {
                let data: Data
                if let given { data = try await given(source.url) } else { data = try await fetch(source.url, timeout: index == 0 ? 60 : 15) }
                let hashes = hashes(in: data)
                guard hashes.count >= source.least else { throw Failure.incomplete }
                try hashes.withUnsafeBytes { Data($0) }.write(to: file(source, in: folder), options: .atomic)
            } catch where index > 0 {}
        }
        guard let list = ThreatList(in: folder) else { throw Failure.incomplete }
        return list
    }

    private static func fetch(_ url: URL, timeout: TimeInterval) async throws -> Data {
        // Leaves no cache or cookies.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        let session = URLSession(configuration: configuration)
        let (data, response) = try await session.data(from: url)
        session.finishTasksAndInvalidate()
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 50_000_000 else { throw Failure.download }
        return data
    }

    /// Whether the address, the host, or a domain that the host is part of was reported.
    public func reports(host: String, address: String) -> Bool {
        if !address.isEmpty, contains(Self.hash(Array(address.utf8)[...])) { return true }
        var name = Array(host.lowercased().utf8)[...]
        if name.last == UInt8(ascii: ".") { name.removeLast() }
        // a.b.example, then b.example; a list never holds a whole top-level domain.
        while let dot = name.firstIndex(of: UInt8(ascii: ".")) {
            if contains(Self.hash(name)) { return true }
            name = name[(dot + 1)...]
        }
        return false
    }

    private func contains(_ hash: UInt64) -> Bool {
        lists.contains { list in
            list.withUnsafeBytes { bytes in
                var low = 0, high = bytes.count / 8
                while low < high {
                    let middle = (low + high) / 2
                    let value = bytes.loadUnaligned(fromByteOffset: middle * 8, as: UInt64.self)
                    if value == hash { return true }
                    if value < hash { low = middle + 1 } else { high = middle }
                }
                return false
            }
        }
    }

    /// The hash of each entry in a list with one on each line, sorted.
    static func hashes(in text: Data) -> [UInt64] {
        let entries = text.split { $0 == UInt8(ascii: "\n") || $0 == UInt8(ascii: "\r") }
        let found = entries.compactMap { line -> UInt64? in
            let isEntry = line.contains(UInt8(ascii: ".")) && line.allSatisfy {
                (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0)
                    || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: ":")
            }
            return isEntry ? hash(Array(line)[...]) : nil
        }
        return Set(found).sorted()
    }

    /// FNV-1a: the same on every run, unlike Swift's own hash.
    private static func hash(_ bytes: ArraySlice<UInt8>) -> UInt64 {
        bytes.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    private static func file(_ source: Source, in folder: URL) -> URL { folder.appending(path: source.name + ".hashes") }
}
