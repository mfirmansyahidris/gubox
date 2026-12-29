import Foundation
import Security

/// One recording: the proxy, its certificate and the few files the launched program needs.
/// Nothing on the Mac is changed; everything here is gone after `stop()`.
public final class Recording: @unchecked Sendable {
    public let proxy: ProxyServer
    public let folder: URL
    private let authority: CertificateAuthority

    public init() throws {
        authority = try CertificateAuthority()
        proxy = ProxyServer(authority: authority)
        folder = Self.newFolder()
    }

    public func start() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let system = (try? String(contentsOfFile: "/etc/ssl/cert.pem", encoding: .utf8)) ?? ""
        try authority.pem.write(to: certificate, atomically: true, encoding: .utf8)
        try (system + "\n" + authority.pem).write(to: certificates, atomically: true, encoding: .utf8)
        try await proxy.start()
    }

    public func stop() {
        proxy.stop()
        try? FileManager.default.removeItem(at: folder)
    }

    private var certificate: URL { folder.appending(path: "certificate.pem") }
    private var certificates: URL { folder.appending(path: "certificates.pem") }

    /// Tells a program to use the proxy and to trust this recording's certificate.
    /// Only the program started with these, and what it starts itself, is affected.
    public var environment: [String: String] {
        let address = "http://127.0.0.1:\(proxy.port)", local = "localhost,127.0.0.1,::1"
        var values = ["NODE_EXTRA_CA_CERTS": certificate.path, "NODE_USE_ENV_PROXY": "1"]
        for name in ["HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy"] { values[name] = address }
        for name in ["NO_PROXY", "no_proxy"] { values[name] = local }
        for name in ["SSL_CERT_FILE", "CURL_CA_BUNDLE", "GIT_SSL_CAINFO", "REQUESTS_CA_BUNDLE", "AWS_CA_BUNDLE", "CARGO_HTTP_CAINFO"] {
            values[name] = certificates.path
        }
        return values
    }

    /// Writes a script that opens `command` in a terminal window, in `directory`.
    public func terminalScript(command: String, directory: URL) throws -> URL {
        let file = folder.appending(path: "\(command).command")
        let exports = environment.sorted { $0.key < $1.key }.map { "export \($0.key)=\(Self.quoted($0.value))" }
        // The shell reads the user's profile, so the command is found as in any terminal.
        let text = (["#!/bin/zsh", "echo $$ > \(Self.quoted(pidFile.path))", "cd \(Self.quoted(directory.path)) || exit 1"]
            + exports + ["clear", "exec /bin/zsh -lic \(Self.quoted("exec \(command)"))", ""]).joined(separator: "\n")
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }

    private var pidFile: URL { folder.appending(path: "pid") }

    /// The process started by the terminal script, once it runs.
    public var terminalProcess: pid_t? {
        (try? String(contentsOf: pidFile, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    static func newFolder() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "guBOX-Network-\(getpid())-\(UUID().uuidString)")
    }

    static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Removes what a crashed run left behind.
    public static func removeLeftovers() {
        let folder = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let parts = name.split(separator: "-")
            guard parts.count > 3, parts[0] == "guBOX", parts[1] == "Network", let pid = pid_t(parts[2]), kill(pid, 0) != 0 else { continue }
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}
