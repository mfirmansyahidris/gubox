import Foundation
import Security

/// Unpacks zipped apps and checks them before they are put in place.
enum AppArchive {
    static func unpack(_ zip: URL, into folder: URL) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, folder.path]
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

    /// The app is the expected one and its code signature is intact.
    static func verify(_ app: URL, bundleID: String, version: AppVersion?) throws {
        guard let found = InstalledApp(url: app), found.bundleID == bundleID, found.version == version else {
            throw UpdateError.notAuthentic
        }
        try verifySignature(of: app)
    }

    /// Nothing in the app, or in the features inside it, changed since it was signed.
    static func verifySignature(of app: URL) throws {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
        else { throw UpdateError.notAuthentic }
    }
}
