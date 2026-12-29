import Foundation

/// Entries added or changed since the window last asked, passed between threads.
final class Changes {
    private let lock = NSLock()
    private var waiting: [Entry] = []

    func note(_ entry: Entry) {
        lock.lock()
        defer { lock.unlock() }
        // A change soon after the last one for the same line replaces it.
        if let last = waiting.indices.last, waiting[last].id == entry.id { waiting[last] = entry } else { waiting.append(entry) }
    }

    /// Oldest first.
    func take() -> [Entry] {
        lock.lock()
        defer { lock.unlock() }
        let taken = waiting
        waiting = []
        return taken
    }
}
