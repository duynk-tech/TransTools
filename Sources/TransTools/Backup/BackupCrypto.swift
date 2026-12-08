import CommonCrypto
import CryptoKit
import Foundation
import Security

/// What a backup holds, readable without the password so the list can show it.
/// It carries counts only, never titles or content.
struct BackupSummary: Codable, Equatable {
    var createdAt: Date
    var machine: String
    var appVersion: String
    var notes: Int
    var meetings: Int
    var screenshots: Int
    var includesScreenshots: Bool
    var includesVideoProjects: Bool
    var payloadBytes: Int
}

enum BackupCryptoError: LocalizedError {
    case notABackup, wrongPassword, unsupportedVersion

    var errorDescription: String? {
        switch self {
        case .notABackup: return "File này không phải bản sao lưu TransTools."
        case .wrongPassword: return "Sai mật khẩu sao lưu, hoặc file đã bị hỏng."
        case .unsupportedVersion: return "Bản sao lưu được tạo bởi phiên bản TransTools mới hơn."
        }
    }
}

/// `.transtools-backup` layout:
/// "TTBK" | version (1 byte) | summary length (UInt32 BE) | summary JSON |
/// salt (16 bytes) | PBKDF2 rounds (UInt32 BE) | AES-GCM sealed payload.
enum BackupCrypto {
    static let magic = Data("TTBK".utf8)
    static let version: UInt8 = 1
    static let rounds: UInt32 = 210_000

    static func seal(_ payload: Data, summary: BackupSummary, password: String) throws -> Data {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        let key = try deriveKey(password, salt: salt, rounds: rounds)
        guard let sealed = try AES.GCM.seal(payload, using: key).combined else { throw BackupCryptoError.notABackup }
        let summaryData = try JSONEncoder.notes.encode(summary)
        var out = magic
        out.append(version)
        out.append(contentsOf: withUnsafeBytes(of: UInt32(summaryData.count).bigEndian, Array.init))
        out.append(summaryData)
        out.append(salt)
        out.append(contentsOf: withUnsafeBytes(of: rounds.bigEndian, Array.init))
        out.append(sealed)
        return out
    }

    static func summary(of data: Data) throws -> BackupSummary {
        try parse(data).summary
    }

    static func open(_ data: Data, password: String) throws -> (summary: BackupSummary, payload: Data) {
        let parts = try parse(data)
        let key = try deriveKey(password, salt: parts.salt, rounds: parts.rounds)
        do {
            let payload = try AES.GCM.open(AES.GCM.SealedBox(combined: parts.sealed), using: key)
            return (parts.summary, payload)
        } catch {
            throw BackupCryptoError.wrongPassword
        }
    }

    private static func parse(_ data: Data) throws -> (summary: BackupSummary, salt: Data, rounds: UInt32, sealed: Data) {
        let bytes = [UInt8](data)
        guard bytes.count > 9, Data(bytes[0..<4]) == magic else { throw BackupCryptoError.notABackup }
        guard bytes[4] <= version else { throw BackupCryptoError.unsupportedVersion }
        func uint32(_ at: Int) -> UInt32 { bytes[at..<at + 4].reduce(0) { $0 << 8 | UInt32($1) } }
        let summaryLength = Int(uint32(5))
        let summaryEnd = 9 + summaryLength
        guard bytes.count > summaryEnd + 20 else { throw BackupCryptoError.notABackup }
        let summary = try JSONDecoder.notes.decode(BackupSummary.self, from: Data(bytes[9..<summaryEnd]))
        let salt = Data(bytes[summaryEnd..<summaryEnd + 16])
        let rounds = uint32(summaryEnd + 16)
        return (summary, salt, rounds, Data(bytes[(summaryEnd + 20)...]))
    }

    static func deriveKey(_ password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        var derived = [UInt8](repeating: 0, count: 32)
        let passwordData = Array(password.utf8)
        let status = salt.withUnsafeBytes { saltBytes in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                 passwordData.map { Int8(bitPattern: $0) }, passwordData.count,
                                 saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &derived, derived.count)
        }
        guard status == kCCSuccess else { throw BackupCryptoError.notABackup }
        return SymmetricKey(data: derived)
    }
}

/// The backup password in this Mac's login Keychain.
enum BackupKeychain {
    private static let service = "TransTools.BackupPassword"
    private static let account = "backup"

    static var password: String? {
        var item: CFTypeRef?
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
                                      kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ password: String) -> Bool {
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData] = Data(password.utf8)
        add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
