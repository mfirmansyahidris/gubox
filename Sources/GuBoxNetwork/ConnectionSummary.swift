import Foundation

public extension RequestLog {
    /// The servers each app connected to, for an agent: no paths, and no more than `most` lines.
    func connections(app: String?, most: Int = 100) -> String {
        struct Key: Hashable { let process, host: String, port: Int }
        var found: [Key: (count: Int, last: Date, isSuspicious: Bool)] = [:]
        for entry in entries where app.map({ entry.process.localizedCaseInsensitiveContains($0) }) ?? true {
            let key = Key(process: entry.process, host: entry.host.isEmpty ? entry.address : entry.host, port: entry.port)
            let old = found[key]
            found[key] = ((old?.count ?? 0) + 1, max(old?.last ?? entry.start, entry.start), (old?.isSuspicious ?? false) || entry.isSuspicious)
        }
        guard !found.isEmpty else { return "No connections recorded yet." }
        let sorted = found.sorted { ($0.value.isSuspicious ? 1 : 0, $0.value.last) > ($1.value.isSuspicious ? 1 : 0, $1.value.last) }
        let lines = sorted.prefix(most).map { key, value in
            "- \(key.process) → \(key.host):\(key.port), \(value.count)×, last at \(value.last.formatted(.iso8601.time(includingFractionalSeconds: false).timeZone(separator: .omitted)))"
                + (value.isSuspicious ? ", REPORTED for malware, phishing or scams" : "")
        }
        return (lines + (found.count > most ? ["and \(found.count - most) more"] : [])).joined(separator: "\n")
    }
}
