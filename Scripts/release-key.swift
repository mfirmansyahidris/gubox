// The key that signs releases. The dashboard only installs what was signed with it.
//
//   swift Scripts/release-key.swift create <key file>
//       Makes a new private key (readable by you only) and prints its public key, which
//       goes in Support/update-key.pub. Keep a backup: without the private key, installed
//       copies can no longer be updated.
//   swift Scripts/release-key.swift sign <key file> <file>
//       Writes <file>.sig, checked against Support/update-key.pub's key by the dashboard.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "create" where arguments.count == 2:
    let path = arguments[1]
    guard !FileManager.default.fileExists(atPath: path) else { fail("\(path) already exists") }
    let key = Curve25519.Signing.PrivateKey()
    let created = FileManager.default.createFile(
        atPath: path, contents: Data(key.rawRepresentation.base64EncodedString().utf8),
        attributes: [.posixPermissions: 0o600]
    )
    guard created else { fail("Could not write \(path)") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "sign" where arguments.count == 3:
    guard let text = try? String(contentsOfFile: arguments[1], encoding: .utf8),
          let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    else { fail("No private key in \(arguments[1])") }
    do {
        let data = try Data(contentsOf: URL(fileURLWithPath: arguments[2]))
        let signature = try key.signature(for: data).base64EncodedString()
        try Data(signature.utf8).write(to: URL(fileURLWithPath: arguments[2] + ".sig"))
        print(key.publicKey.rawRepresentation.base64EncodedString())
    } catch {
        fail("\(error)")
    }
default:
    fail("Usage: release-key.swift create <key file> | sign <key file> <file>")
}
