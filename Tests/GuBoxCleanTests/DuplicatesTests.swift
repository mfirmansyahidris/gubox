import Foundation
import Testing
@testable import GuBoxClean

@Suite struct DuplicatesTests {
    private let home: Library

    init() throws { home = try Library() }

    /// `middle` is far from both ends.
    private func add(_ path: String, _ byte: UInt8, middle: UInt8? = nil, count: Int = 300_000, age: Double = 0) throws {
        var data = Data(repeating: byte, count: count)
        if let middle { data[count / 2] = middle }
        try home.add(path)
        let url = home.url.appendingPathComponent(path)
        try data.write(to: url)
        try FileManager.default.setAttributes([.creationDate: Date().addingTimeInterval(-age)], ofItemAtPath: url.path)
    }

    private func find() -> [DuplicateGroup] { Duplicates.find(in: UserFiles(home: home.url).scan(atLeast: 1, skipsProjects: true).files) }

    @Test func findsOnlyWhatIsExactlyTheSame() throws {
        try add("Downloads/Contract (1).pdf", 1, age: 900)
        try add("Documents/Work/Contract.pdf", 1)
        try add("Downloads/Contract copy.pdf", 1)
        try add("Documents/Same size.pdf", 2)
        try add("Documents/Differs inside.pdf", 1, middle: 9)
        try add("Documents/Shorter.pdf", 1, count: 299_999)
        let groups = find()
        #expect(groups.count == 1)
        #expect(groups.first?.kept.name == "Contract.pdf")
        #expect(groups.first?.copies.map(\.name) == ["Contract (1).pdf", "Contract copy.pdf"])
    }

    @Test func keepsTheOldestOfEqualPlaces() throws {
        try add("Documents/a", 1, age: 10)
        try add("Documents/b", 1, age: 500)
        #expect(find().first?.kept.name == "b")
    }

    @Test func removesNothingOnceTheKeptFileIsGone() throws {
        try add("Documents/a", 1, age: 500)
        try add("Downloads/b", 1)
        let group = try #require(find().first), all = Set(group.copies.map(\.id) + [group.kept.id])
        #expect(group.removable([]).isEmpty)
        #expect(group.removable(all).map(\.name) == ["b"])
        try add("Documents/a", 3)
        #expect(group.removable(all).isEmpty)
    }

    @Test func leavesOutWhatItCannotRead() throws {
        try add("Documents/a", 1)
        try add("Downloads/b", 1)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: home.url.path + "/Downloads/b")
        #expect(find().isEmpty)
    }
}
