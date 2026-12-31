import CryptoKit
import Darwin
import Foundation
import Security

/// Generates and persists a per-install self-signed ECDSA certificate used by the
/// local HTTPS WebDAV server.
enum SelfSignedCertificate {
    struct ServerIdentity {
        let identity: SecIdentity
        let fingerprint: String
    }

    enum CertificateError: Error {
        case keyGenerationFailed
        case publicKeyUnavailable
        case signingFailed
        case identityCreationFailed
    }

    private static let service = "com.khzlite.stash.transfer.tls"
    private static let certAccount = "certificate"
    private static let keyTag = Data("com.khzlite.stash.transfer.tls.key".utf8)
    private static let certLabel = "Stash Local Server TLS"

    static func loadOrCreate() throws -> ServerIdentity {
        if let saved = KeychainStore.data(service: service, account: certAccount),
           let identity = makeIdentity(certificateData: saved) {
            return ServerIdentity(identity: identity, fingerprint: fingerprint(for: saved))
        }

        deleteExistingCredentials()
        let key = try createPrivateKey()
        let der = try makeCertificate(privateKey: key)
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw CertificateError.identityCreationFailed
        }
        addCertificateToKeychain(certificate)
        KeychainStore.setData(der, service: service, account: certAccount)
        guard let identity = findIdentity(matching: der, certificate: certificate) else {
            throw CertificateError.identityCreationFailed
        }
        return ServerIdentity(identity: identity, fingerprint: fingerprint(for: der))
    }

    private static func makeIdentity(certificateData: Data) -> SecIdentity? {
        guard let certificate = SecCertificateCreateWithData(nil, certificateData as CFData) else {
            return nil
        }
        addCertificateToKeychain(certificate)
        return findIdentity(matching: certificateData, certificate: certificate)
    }

    private static func findIdentity(matching certificateData: Data, certificate: SecCertificate) -> SecIdentity? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return nil
        }
        if let identities = result as? [SecIdentity] {
            for identity in identities {
                var candidateCertificate: SecCertificate?
                if SecIdentityCopyCertificate(identity, &candidateCertificate) == errSecSuccess,
                   let candidateCertificate,
                   (SecCertificateCopyData(candidateCertificate) as Data) == certificateData {
                    return identity
                }
            }
        }
        return nil
    }

    private static func addCertificateToKeychain(_ certificate: SecCertificate) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: certLabel,
            kSecValueRef as String: certificate
        ]
        SecItemDelete([
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: certLabel
        ] as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func deleteExistingCredentials() {
        SecItemDelete([
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: keyTag
        ] as CFDictionary)
        SecItemDelete([
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: certLabel
        ] as CFDictionary)
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: certAccount
        ] as CFDictionary)
    }

    private static func createPrivateKey() throws -> SecKey {
        let privateAttributes: [String: Any] = [
            kSecAttrIsPermanent as String: true,
            kSecAttrApplicationTag as String: keyTag
        ]
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: privateAttributes
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw CertificateError.keyGenerationFailed
        }
        return key
    }

    private static func makeCertificate(privateKey: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
            throw CertificateError.publicKeyUnavailable
        }
        guard let pointData = SecKeyCopyExternalRepresentation(publicKey, &error) else {
            throw CertificateError.publicKeyUnavailable
        }
        let point = pointData as Data

        let signatureAlgorithm = derSequence([derOID([1, 2, 840, 10045, 4, 3, 2])])
        let name = derSequence([
            derSet([
                derSequence([
                    derOID([2, 5, 4, 3]),
                    derUTF8String("Stash Local")
                ])
            ])
        ])
        let spkiAlgorithm = derSequence([
            derOID([1, 2, 840, 10045, 2, 1]),
            derOID([1, 2, 840, 10045, 3, 1, 7])
        ])
        let subjectPublicKeyInfo = derSequence([
            spkiAlgorithm,
            derBitString(point)
        ])

        let now = Date()
        let notBefore = now.addingTimeInterval(-86400)
        let notAfter = now.addingTimeInterval(60 * 60 * 24 * 3650)
        let validity = derSequence([derUTCTime(notBefore), derUTCTime(notAfter)])

        var serialBytes = Data()
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<8 {
            serialBytes.append(UInt8.random(in: 0...255, using: &generator))
        }
        if let first = serialBytes.first, first & 0x80 != 0 {
            serialBytes.insert(0, at: 0)
        }
        if serialBytes.allSatisfy({ $0 == 0 }) {
            serialBytes[serialBytes.count - 1] = 1
        }

        let extensions = derTag(0xA3, derSequence([
            x509Extension(oid: [2, 5, 29, 19], critical: true, value: derSequence([derBoolean(true)])),
            x509Extension(oid: [2, 5, 29, 15], critical: true, value: derBitString(Data([0x80]), unusedBits: 7)),
            x509Extension(oid: [2, 5, 29, 37], critical: false, value: derSequence([derOID([1, 3, 6, 1, 5, 5, 7, 3, 1])])),
            x509Extension(oid: [2, 5, 29, 17], critical: false, value: subjectAltName())
        ]))

        let tbsCertificate = derSequence([
            derTag(0xA0, derInteger(2)),
            derTag(0x02, serialBytes),
            signatureAlgorithm,
            name,
            validity,
            name,
            subjectPublicKeyInfo,
            extensions
        ])

        guard let signatureData = SecKeyCreateSignature(
            privateKey,
            .ecdsaSignatureMessageX962SHA256,
            tbsCertificate as CFData,
            &error
        ) else {
            throw CertificateError.signingFailed
        }
        let signature = signatureData as Data

        return derSequence([
            tbsCertificate,
            signatureAlgorithm,
            derBitString(signature)
        ])
    }

    private static func subjectAltName() -> Data {
        var names: [Data] = [
            derTag(0x82, Data("stash.local".utf8)),
            derTag(0x87, Data([127, 0, 0, 1]))
        ]
        for ip in localIPv4Addresses() {
            let bytes = ip.split(separator: ".").compactMap { UInt8($0) }
            if bytes.count == 4 {
                names.append(derTag(0x87, Data(bytes)))
            }
        }
        return derSequence(names)
    }

    private static func localIPv4Addresses() -> [String] {
        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return [] }
        defer { freeifaddrs(pointer) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = current {
            defer { current = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &host,
                socklen_t(host.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ip = String(cString: host)
            if ip != "127.0.0.1", !addresses.contains(ip) {
                addresses.append(ip)
            }
        }
        return addresses
    }

    private static func fingerprint(for data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02X", $0) }
            .joined(separator: ":")
    }

    private static func x509Extension(oid: [Int], critical: Bool, value: Data) -> Data {
        var fields: [Data] = [derOID(oid)]
        if critical {
            fields.append(derBoolean(true))
        }
        fields.append(derOctetString(value))
        return derSequence(fields)
    }

    private static func derTag(_ tag: UInt8, _ content: Data) -> Data {
        var data = Data([tag])
        data.append(derLength(content.count))
        data.append(content)
        return data
    }

    private static func derLength(_ length: Int) -> Data {
        if length < 128 { return Data([UInt8(length)]) }
        var value = length
        var bytes: [UInt8] = []
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }

    private static func derSequence(_ items: [Data]) -> Data {
        derTag(0x30, items.reduce(into: Data()) { $0.append($1) })
    }

    private static func derSet(_ items: [Data]) -> Data {
        derTag(0x31, items.reduce(into: Data()) { $0.append($1) })
    }

    private static func derInteger(_ value: Int) -> Data {
        var bytes: [UInt8] = []
        var number = value
        repeat {
            bytes.insert(UInt8(number & 0xFF), at: 0)
            number >>= 8
        } while number > 0
        if let first = bytes.first, first & 0x80 != 0 {
            bytes.insert(0, at: 0)
        }
        return derTag(0x02, Data(bytes))
    }

    private static func derOID(_ components: [Int]) -> Data {
        guard let first = components.first else { return derTag(0x06, Data()) }
        var bytes: [UInt8] = [UInt8(first * 40 + (components.count > 1 ? components[1] : 0))]
        for component in components.dropFirst(2) {
            var value = component
            var encoded: [UInt8] = [UInt8(value & 0x7F)]
            value >>= 7
            while value > 0 {
                encoded.insert(UInt8((value & 0x7F) | 0x80), at: 0)
                value >>= 7
            }
            bytes.append(contentsOf: encoded)
        }
        return derTag(0x06, Data(bytes))
    }

    private static func derUTF8String(_ string: String) -> Data {
        derTag(0x0C, Data(string.utf8))
    }

    private static func derBoolean(_ value: Bool) -> Data {
        derTag(0x01, Data([value ? 0xFF : 0x00]))
    }

    private static func derOctetString(_ data: Data) -> Data {
        derTag(0x04, data)
    }

    private static func derBitString(_ data: Data, unusedBits: UInt8 = 0) -> Data {
        var content = Data([unusedBits])
        content.append(data)
        return derTag(0x03, content)
    }

    private static func derUTCTime(_ date: Date) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyMMddHHmmss'Z'"
        return derTag(0x17, Data(formatter.string(from: date).utf8))
    }
}
