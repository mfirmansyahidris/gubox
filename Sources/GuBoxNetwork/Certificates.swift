import CryptoKit
import Foundation
import Security

// Exported by Security.framework but not in its headers. The public ways to pair a
// certificate with its key go through a keychain, and these keys must stay in memory.
@_silgen_name("SecIdentityCreate")
private func SecIdentityCreate(_ allocator: CFAllocator?, _ certificate: SecCertificate, _ key: SecKey) -> SecIdentity?

/// The certificate authority of one recording. Its private key exists only in memory and
/// is gone when the recording stops, so nothing signed with it can be made afterwards.
public final class CertificateAuthority {
    public enum Failure: Error { case key, signature, certificate }

    private let key: SecKey
    private let leafKey: SecKey
    private let leafPublicKey: Data
    private let name: Data
    private let keyID: Data
    private let der: Data
    private var identities: [String: SecIdentity] = [:]

    public init() throws {
        key = try Self.makeKey()
        leafKey = try Self.makeKey()
        leafPublicKey = try Self.publicKey(of: leafKey)
        let publicKey = try Self.publicKey(of: key)
        name = DER.name("guBOX Network Analyzer (this recording only)")
        keyID = Data(Insecure.SHA1.hash(data: publicKey))
        der = try Self.certificate(
            subject: name, publicKey: publicKey, issuer: name, signer: key,
            extensions: [
                DER.ext([2, 5, 29, 19], critical: true, DER.seq(DER.tlv(0x01, Data([0xff])))),
                DER.ext([2, 5, 29, 15], critical: true, DER.tlv(0x03, Data([1, 0x06]))),
                DER.ext([2, 5, 29, 14], DER.tlv(0x04, keyID))
            ])
    }

    public var pem: String {
        "-----BEGIN CERTIFICATE-----\n"
            + der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
            + "\n-----END CERTIFICATE-----\n"
    }

    /// Certificate and key for one host, made on first use.
    func identity(for host: String) throws -> SecIdentity {
        if let known = identities[host] { return known }
        let leafID = Data(Insecure.SHA1.hash(data: leafPublicKey))
        let der = try Self.certificate(
            subject: DER.name("guBOX Network Analyzer"), publicKey: leafPublicKey, issuer: name, signer: key,
            extensions: [
                DER.ext([2, 5, 29, 19], critical: true, DER.seq()),
                DER.ext([2, 5, 29, 15], critical: true, DER.tlv(0x03, Data([7, 0x80]))),
                DER.ext([2, 5, 29, 37], DER.seq(DER.oid([1, 3, 6, 1, 5, 5, 7, 3, 1]))),
                DER.ext([2, 5, 29, 17], critical: true, DER.seq(Self.alternativeName(host))),
                DER.ext([2, 5, 29, 14], DER.tlv(0x04, leafID)),
                DER.ext([2, 5, 29, 35], DER.seq(DER.tlv(0x80, keyID)))
            ])
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData),
              let identity = SecIdentityCreate(nil, certificate, leafKey) else { throw Failure.certificate }
        identities[host] = identity
        return identity
    }

    private static func alternativeName(_ host: String) -> Data {
        var v4 = in_addr(), v6 = in6_addr()
        if inet_pton(AF_INET, host, &v4) == 1 { return DER.tlv(0x87, withUnsafeBytes(of: &v4) { Data($0) }) }
        if inet_pton(AF_INET6, host, &v6) == 1 { return DER.tlv(0x87, withUnsafeBytes(of: &v6) { Data($0) }) }
        return DER.tlv(0x82, Data(host.utf8))
    }

    private static func makeKey() throws -> SecKey {
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 256] as [CFString: Any]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, nil) else { throw Failure.key }
        return key
    }

    private static func publicKey(of key: SecKey) throws -> Data {
        guard let publicKey = SecKeyCopyPublicKey(key),
              let data = SecKeyCopyExternalRepresentation(publicKey, nil) else { throw Failure.key }
        return data as Data
    }

    private static func certificate(subject: Data, publicKey: Data, issuer: Data, signer: SecKey, extensions: [Data]) throws -> Data {
        let algorithm = DER.seq(DER.oid([1, 2, 840, 10045, 4, 3, 2]))
        var serial = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        serial[0] = serial[0] & 0x7f | 0x40
        let now = Date()
        let body = DER.seq(
            DER.tlv(0xa0, DER.tlv(0x02, Data([2]))),
            DER.tlv(0x02, serial),
            algorithm,
            issuer,
            DER.seq(DER.time(now.addingTimeInterval(-86_400)), DER.time(now.addingTimeInterval(30 * 86_400))),
            subject,
            DER.seq(
                DER.seq(DER.oid([1, 2, 840, 10045, 2, 1]), DER.oid([1, 2, 840, 10045, 3, 1, 7])),
                DER.tlv(0x03, Data([0]) + publicKey)),
            DER.tlv(0xa3, DER.tlv(0x30, extensions.reduce(Data(), +))))
        guard let signature = SecKeyCreateSignature(signer, .ecdsaSignatureMessageX962SHA256, body as CFData, nil) else {
            throw Failure.signature
        }
        return DER.seq(body, algorithm, DER.tlv(0x03, Data([0]) + (signature as Data)))
    }
}

/// The few DER building blocks a certificate needs.
private enum DER {
    static func tlv(_ tag: UInt8, _ value: Data) -> Data {
        var out = Data([tag])
        if value.count < 128 {
            out.append(UInt8(value.count))
        } else {
            let length = withUnsafeBytes(of: UInt32(value.count).bigEndian) { Data($0.drop { $0 == 0 }) }
            out.append(0x80 | UInt8(length.count))
            out.append(length)
        }
        return out + value
    }

    static func seq(_ parts: Data...) -> Data { tlv(0x30, parts.reduce(Data(), +)) }

    static func oid(_ numbers: [Int]) -> Data {
        var bytes = [UInt8(numbers[0] * 40 + numbers[1])]
        for number in numbers.dropFirst(2) {
            var group = [UInt8(number & 0x7f)], rest = number >> 7
            while rest > 0 { group.insert(UInt8(rest & 0x7f) | 0x80, at: 0); rest >>= 7 }
            bytes += group
        }
        return tlv(0x06, Data(bytes))
    }

    static func name(_ text: String) -> Data {
        seq(tlv(0x31, seq(oid([2, 5, 4, 3]), tlv(0x0c, Data(text.utf8)))))
    }

    static func time(_ date: Date) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyMMddHHmmss'Z'"
        return tlv(0x17, Data(formatter.string(from: date).utf8))
    }

    static func ext(_ id: [Int], critical: Bool = false, _ value: Data) -> Data {
        critical ? seq(oid(id), tlv(0x01, Data([0xff])), tlv(0x04, value)) : seq(oid(id), tlv(0x04, value))
    }
}
