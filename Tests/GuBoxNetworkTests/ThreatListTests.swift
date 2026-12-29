import XCTest
@testable import GuBoxNetwork

final class ThreatListTests: XCTestCase {
    private var folder: URL!

    override func setUp() { folder = FileManager.default.temporaryDirectory.appending(path: "guBOX-threats-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private static let many = (0..<60_000).map { "n\($0).example.org" }.joined(separator: "\n")

    private func download(_ domains: String, _ addresses: String? = "# none") async throws -> ThreatList {
        try await ThreatList.download(to: folder, using: { url in
            if url.host() == "raw.githubusercontent.com" { return Data(domains.utf8) }
            guard let addresses else { throw ThreatList.Failure.download }
            return Data(addresses.utf8)
        })
    }

    func testFindsDomainsWhatIsBelowThemAndAddresses() async throws {
        XCTAssertNil(ThreatList(in: folder))
        let list = try await download("# note\nbad.example\r\n" + Self.many, "198.51.100.7\n")
        for host in ["bad.example", "files.bad.example", "a.b.Bad.Example.", "n59999.example.org"] {
            XCTAssertTrue(list.reports(host: host, address: ""), host)
        }
        for host in ["example", "notbad.example", "bad.example.com", "example.org", "note", "", "."] {
            XCTAssertFalse(list.reports(host: host, address: "203.0.113.1"), host)
        }
        XCTAssertTrue(list.reports(host: "", address: "198.51.100.7"))
        // Read again from disk, as after opening guBOX.
        XCTAssertTrue(try XCTUnwrap(ThreatList(in: folder)).reports(host: "bad.example", address: ""))
    }

    func testAFailedDownloadKeepsWhatThereWas() async throws {
        _ = try await download("bad.example\n" + Self.many, "198.51.100.7")
        do {
            _ = try await download("<html>error</html>")
            XCTFail("An incomplete list was taken")
        } catch {}
        // Only the second list fails: no error, and its old entries stay.
        let list = try await download("new.example\n" + Self.many, nil)
        XCTAssertTrue(list.reports(host: "new.example", address: ""))
        XCTAssertFalse(list.reports(host: "bad.example", address: ""))
        XCTAssertTrue(list.reports(host: "", address: "198.51.100.7"))
    }

    func testUpdatesOnceADay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(ThreatList.isDue(updated: nil, lastTry: nil, now: now))
        XCTAssertFalse(ThreatList.isDue(updated: now - 86_000, lastTry: nil, now: now))
        XCTAssertTrue(ThreatList.isDue(updated: now - 86_400, lastTry: nil, now: now))
        // After a try that failed.
        XCTAssertFalse(ThreatList.isDue(updated: nil, lastTry: now - 599, now: now))
        XCTAssertTrue(ThreatList.isDue(updated: nil, lastTry: now - 600, now: now))
    }

    func testSuspiciousFilter() {
        var entry = Entry(id: 0, start: Date(), process: "curl", method: nil, host: "bad.example", path: "", port: 443,
                          address: "", status: nil, duration: nil, size: 0, failure: nil, isNewHost: false)
        var filter = EntryFilter()
        filter.suspiciousOnly = true
        XCTAssertFalse(filter.matches(entry, now: Date()))
        entry.isSuspicious = true
        XCTAssertTrue(filter.matches(entry, now: Date()))
    }

    /// The real lists. Runs only when asked for, as it uses the network.
    func testRealLists() async throws {
        guard ProcessInfo.processInfo.environment["REAL_LISTS"] != nil else { throw XCTSkip("Set REAL_LISTS to run") }
        let list = try await ThreatList.download(to: folder)
        for file in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
            let size = try FileManager.default.attributesOfItem(atPath: folder.appending(path: file).path)[.size] as? Int ?? 0
            print("LIST", file, size / 8, "entries")
        }
        for host in ["github.com", "raw.githubusercontent.com", "api.anthropic.com", "www.apple.com", "web.whatsapp.com", "www.google.com",
                     "tokopedia.com", "www.bca.co.id", "firebaseio.com", "cloudfront.net", "s3.amazonaws.com"] where list.reports(host: host, address: "") {
            XCTFail("\(host) is on the list")
        }
        let start = Date()
        for number in 0..<100_000 { _ = list.reports(host: "a\(number).some.host.example.com", address: "203.0.113.1") }
        print("LIST 100,000 checks in", Date().timeIntervalSince(start), "s")
    }
}
