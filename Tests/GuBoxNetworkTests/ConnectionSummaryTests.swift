import Foundation
import Testing
@testable import GuBoxNetwork

struct ConnectionSummaryTests {
    private func entry(_ id: Int, _ process: String, _ host: String, suspicious: Bool = false) -> Entry {
        var entry = Entry(id: id, start: Date(timeIntervalSince1970: Double(id)), process: process, method: "GET", host: host, path: "/secret", port: 443,
                          address: "1.2.3.4", status: 200, duration: nil, size: 0, failure: nil, isNewHost: false)
        entry.isSuspicious = suspicious
        return entry
    }

    @Test func groupsServersWithoutPaths() {
        var log = RequestLog(limit: 100)
        #expect(log.connections(app: nil) == "No connections recorded yet.")
        for entry in [entry(0, "curl", "bad.example", suspicious: true), entry(1, "curl", "a.example"), entry(2, "curl", "a.example"), entry(3, "Mail", "m.example")] {
            log.apply(entry)
        }
        let lines = log.connections(app: nil).split(separator: "\n")
        #expect(lines.count == 3)
        #expect(lines[0].contains("bad.example:443, 1×") && lines[0].contains("REPORTED"))
        #expect(lines[1].contains("Mail"))
        #expect(lines[2].contains("a.example:443, 2×"))
        #expect(!log.connections(app: nil).contains("secret"))
        #expect(log.connections(app: "mail").split(separator: "\n").count == 1)
        #expect(log.connections(app: nil, most: 1).hasSuffix("and 2 more"))
    }
}
