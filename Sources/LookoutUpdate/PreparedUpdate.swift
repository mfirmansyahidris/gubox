import AppKit
import CryptoKit
import Foundation
import Security

/// Downloaded, verified and unpacked, ready to swap in. Nothing installed has changed yet.
public struct PreparedUpdate: Sendable {
    struct Item: Sendable {
        let installed: InstalledApp
        let replacement: URL
        let backup: URL
    }

    let items: [Item]
    /// A temporary folder on the same volume as the apps, so swapping is a rename.
    let staging: URL

    /// Removes the downloads and the replaced apps. Kept when an app is missing from its
    /// place, because its only copy would be in there.
    public func cleanUp() {
        guard items.allSatisfy({ FileManager.default.fileExists(atPath: $0.installed.url.path) }) else { return }
        try? FileManager.default.removeItem(at: staging)
    }
}

extension AvailableUpdate {
    /// Downloads every zip, checks it against the signed manifest and unpacks it.
    /// `progress` goes from 0 to 1 over all downloads.
    public func prepare(progress: @escaping @Sendable (Double) -> Void) async throws -> PreparedUpdate {
        let files = FileManager.default
        guard let first = targets.first,
              targets.allSatisfy({ files.isWritableFile(atPath: $0.installed.url.path) }),
              files.isWritableFile(atPath: first.installed.url.deletingLastPathComponent().path),
              let staging = try? files.url(
                  for: .itemReplacementDirectory, in: .userDomainMask,
                  appropriateFor: first.installed.url, create: true
              )
        else { throw UpdateError.notWritable }

        let session = UpdateSource.makeSession()
        defer { session.finishTasksAndInvalidate() }
        do {
            let total = Double(max(targets.reduce(0) { $0 + $1.app.size }, 1))
            var received: Int64 = 0
            var items: [PreparedUpdate.Item] = []
            for (index, target) in targets.enumerated() {
                let done = received
                let watcher = DownloadWatcher { progress(min(Double(done + $0) / total, 1)) }
                let (download, response) = try await session.download(
                    from: base.appendingPathComponent(target.app.file), delegate: watcher
                )
                defer { try? files.removeItem(at: download) }
                try UpdateSource.checkStatus(response)
                received += target.app.size
                progress(min(Double(received) / total, 1))

                let folder = staging.appendingPathComponent("\(index)", isDirectory: true)
                let unpacked = folder.appendingPathComponent("new", isDirectory: true)
                try files.createDirectory(at: unpacked, withIntermediateDirectories: true)
                try Self.verify(download, against: target.app)
                try await Self.unzip(download, into: unpacked)
                let replacement = unpacked.appendingPathComponent(target.app.name, isDirectory: true)
                try verifyApp(at: replacement, for: target.app)
                items.append(.init(
                    installed: target.installed,
                    replacement: replacement,
                    backup: folder.appendingPathComponent("old.app", isDirectory: true)
                ))
            }
            return PreparedUpdate(items: items, staging: staging)
        } catch {
            try? files.removeItem(at: staging)
            throw error
        }
    }

    private static func verify(_ file: URL, against app: UpdateManifest.App) throws {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard Int64(data.count) == app.size, digest == app.sha256.lowercased() else {
            throw UpdateError.notAuthentic
        }
    }

    private static func unzip(_ file: URL, into folder: URL) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", file.path, folder.path]
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
        guard status == 0 else { throw UpdateError.notAuthentic }
    }

    /// The unpacked app is the one the manifest names, and its code signature is intact.
    private func verifyApp(at url: URL, for app: UpdateManifest.App) throws {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        guard let found = InstalledApp(url: url),
              found.bundleID == app.bundleID,
              found.version == AppVersion(manifest.version),
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
        else { throw UpdateError.notAuthentic }
    }
}

extension PreparedUpdate {
    /// Quits the running helpers and puts the new apps in place. If anything fails, every
    /// app goes back to the version it had. The app calling this keeps running from its
    /// old files; it has to be opened again.
    @MainActor
    public func install() async throws {
        for item in items {
            try await Self.quit(item.installed)
        }
        try swap()
    }

    func swap() throws {
        let files = FileManager.default
        var undo: [() -> Void] = []
        do {
            for item in items {
                try files.moveItem(at: item.installed.url, to: item.backup)
                undo.append { try? files.moveItem(at: item.backup, to: item.installed.url) }
                try files.moveItem(at: item.replacement, to: item.installed.url)
                undo.append { try? files.moveItem(at: item.installed.url, to: item.replacement) }
            }
        } catch {
            undo.reversed().forEach { $0() }
            throw error
        }
    }

    /// Only the copy at this path: another build of the same app may be running too.
    @MainActor
    private static func quit(_ app: InstalledApp) async throws {
        let path = app.url.resolvingSymlinksInPath().path
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).filter {
            $0.bundleURL?.resolvingSymlinksInPath().path == path && $0 != .current
        }
        guard !running.isEmpty else { return }
        running.forEach { $0.terminate() }
        for attempt in 0..<80 {
            if running.allSatisfy(\.isTerminated) { return }
            // It had 5 seconds to quit by itself.
            if attempt == 50 { running.forEach { $0.forceTerminate() } }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw UpdateError.stillRunning(app.url.deletingPathExtension().lastPathComponent)
    }
}

/// Reports the bytes received by one download. `URLSession`'s async download does not
/// call the usual progress delegate method, so this observes the task itself.
private final class DownloadWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onReceive: @Sendable (Int64) -> Void
    private var observation: NSKeyValueObservation?

    init(onReceive: @escaping @Sendable (Int64) -> Void) {
        self.onReceive = onReceive
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.observe(\.countOfBytesReceived) { [onReceive] task, _ in
            onReceive(task.countOfBytesReceived)
        }
    }
}
