import Foundation
import Testing
@testable import GuBoxClean

@Suite struct DiskMapTests {
    private func map(_ home: Library, others: [String] = [], protected: Bool = false) -> DiskMap {
        DiskMap(home: home.url, others: others.map { home.url.path + "/" + $0 }, readsProtected: protected)
    }

    @Test func putsHiddenFoldersTogether() throws {
        let home = try Library("Documents/a", ".gradle/a", ".npm/a", ".npm/b", "file")
        let map = map(home), entries = map.entries(in: .mac).map(map.measured)
        #expect(entries.map(\.name) == ["Documents", "file", ""])
        #expect(entries.map(\.kind) == [.folder, .file, .hidden])
        #expect(map.entries(in: .hidden).map(\.name) == [".gradle", ".npm"])
        let hidden = map.entries(in: .hidden).map(map.measured).reduce(0) { $0 + ($1.bytes ?? 0) }
        #expect(hidden > 15_000 && entries.last?.bytes == hidden)
    }

    @Test func staysOutOfProtectedFoldersWithoutAccess() throws {
        let home = try Library("Library/Containers/com.a/a", "Library/Caches/a", "Pictures/Photos Library.photoslibrary/a", "Pictures/b")
        func names(_ map: DiskMap, _ folder: String) -> [String] { map.entries(in: .folder(home.url.appendingPathComponent(folder))).map(\.name) }
        #expect(names(map(home), "Library") == ["Caches"] && names(map(home), "Pictures") == ["b"])
        #expect(names(map(home, protected: true), "Library") == ["Caches", "Containers"])
        let closed = map(home), open = map(home, protected: true)
        let library = try #require(closed.entries(in: .mac).first { $0.name == "Library" })
        #expect(try #require(closed.measured(library).bytes) < #require(open.measured(library).bytes))
    }

    @Test func knowsWhatIsInsideAMeasuredFolder() throws {
        let home = try Library("Documents/One/a", "Documents/One/b", "Documents/Two/c", "Documents/file", ".npm/a", ".npm/b")
        let map = map(home), folder = DiskMap.Place.folder(home.url.appendingPathComponent("Documents"))
        for (place, index) in [(folder, 0), (.hidden, 1)] {
            let opened = map.measured(map.entries(in: .mac)[index])
            let known = map.entries(in: place, inside: opened.inside)
            #expect(!known.isEmpty && known.map(\.bytes) == map.entries(in: place).map { map.measured($0).bytes })
        }
    }

    @Test func followsNoLinks() throws {
        let home = try Library("Documents/a", "Elsewhere/b")
        try FileManager.default.createSymbolicLink(at: home.url.appendingPathComponent("Documents/link"), withDestinationURL: home.url.appendingPathComponent("Elsewhere"))
        #expect(map(home).entries(in: .folder(home.url.appendingPathComponent("Documents"))).map(\.name) == ["a"])
    }

    @Test func addsUpTheSmallOnes() {
        let entries = (1...40).map { MapEntry(kind: .folder, name: "\($0)", url: URL(fileURLWithPath: "/\($0)"), bytes: UInt64($0)) }
        let sorted = DiskMap.sorted(entries)
        #expect(sorted.count == DiskMap.lines + 1 && sorted.first?.name == "40")
        #expect(sorted.last?.kind == .smaller(10) && sorted.last?.bytes == 55)
        #expect(DiskMap.sorted(Array(entries.prefix(DiskMap.lines + 1))).count == DiskMap.lines + 1)
    }
}
