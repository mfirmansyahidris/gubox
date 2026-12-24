import Foundation
import Testing
@testable import GuBoxClean

@Suite struct UserFilesTests {
    private func names(_ library: Library, projects: Bool = false, atLeast: Int64 = 1_000) -> [String] {
        UserFiles(home: library.url).scan(atLeast: atLeast, skipsProjects: projects).files.map { String($0.id.dropFirst(library.url.path.count + 1)) }.sorted()
    }

    @Test func staysOutOfWhatIsNotTheUsers() throws {
        let home = try Library(
            "Downloads/a.dmg", "Documents/Work/b.pdf", "Documents/.hidden/c", "Documents/.d", "Library/Caches/e", "code/f",
            "Pictures/Photos Library.photoslibrary/g", "Documents/App.app/Contents/h", "Documents/web/node_modules/i",
            "Documents/web/package.json", "Documents/web/dist/j", "Documents/dist/k"
        )
        try FileManager.default.createSymbolicLink(at: home.url.appendingPathComponent("Documents/link"), withDestinationURL: home.url.appendingPathComponent("code"))
        #expect(names(home) == ["Documents/Work/b.pdf", "Documents/dist/k", "Documents/web/package.json", "Downloads/a.dmg"])
        #expect(names(home, projects: true) == ["Documents/Work/b.pdf", "Documents/dist/k", "Downloads/a.dmg"])
        #expect(names(home, atLeast: 6_000).isEmpty)
    }

    @Test func countsAFileWithTwoNamesOnce() throws {
        let home = try Library("Documents/a")
        try FileManager.default.linkItem(at: home.url.appendingPathComponent("Documents/a"), to: home.url.appendingPathComponent("Documents/b"))
        #expect(names(home).count == 1)
    }

    @Test func seesThatAFileChanged() throws {
        let home = try Library("Documents/a")
        let file = try #require(UserFiles(home: home.url).scan(atLeast: 1).files.first)
        #expect(file.isUnchanged)
        try Data(repeating: 2, count: 5_000).write(to: file.url)
        #expect(!file.isUnchanged)
        try FileManager.default.removeItem(at: file.url)
        #expect(!file.isUnchanged)
    }

    @Test func saysWhichFolderItCouldNotRead() throws {
        let home = try Library("Documents/a", "Desktop/b")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: home.url.path + "/Desktop")
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.url.path + "/Desktop") }
        let found = UserFiles(home: home.url).scan(atLeast: 1)
        #expect(found.unread == ["Desktop"] && found.files.map(\.name) == ["a"])
    }
}
