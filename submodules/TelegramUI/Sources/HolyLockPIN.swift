import Foundation
import Security
import CommonCrypto

// Keep both verifiers in a single device-local keychain record. No PIN in defaults or logs.
struct HolyLockPIN: Codable {
    private var salt: Data
    private var primary: Data
    private var alternate: Data?
    private var failures = 0
    private var nextAttempt: TimeInterval = 0
    var hasAlternate: Bool { return alternate != nil }
    var blocked: Bool { return Date().timeIntervalSince1970 < nextAttempt }

    private static func query(_ id: Int64) -> [String: Any] {
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "HolyLock.PIN.v1",
                kSecAttrAccount as String: String(id)]
    }
    enum Record { case absent, unavailable, found(HolyLockPIN) }
    static func read(_ id: Int64) -> Record {
        var query = Self.query(id)
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return .absent }
        guard status == errSecSuccess, let bytes = item as? Data,
              let value = try? JSONDecoder().decode(Self.self, from: bytes) else { return .unavailable }
        return .found(value)
    }

    private func write(_ id: Int64, create: Bool = false) -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        var query = Self.query(id)
        let update: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        if create {
            query.merge(update) { _, new in new }
            return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
        }
        return SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecSuccess
    }

    private static func derive(_ pin: String, salt: Data) -> Data? {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = pin.withCString { input in
            salt.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int32 in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), input, pin.utf8.count, raw.bindMemory(to: UInt8.self).baseAddress, raw.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600000, &bytes, 32)
            }
        }
        return status == kCCSuccess ? Data(bytes) : nil
    }

    static func create(_ pin: String, id: Int64) -> Bool {
        var bytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &bytes) == errSecSuccess else { return false }
        let salt = Data(bytes)
        guard let digest = derive(pin, salt: salt) else { return false }
        return Self(salt: salt, primary: digest, alternate: nil).write(id, create: true)
    }

    mutating func change(_ pin: String, second: Bool, id: Int64) -> Bool {
        guard let digest = Self.derive(pin, salt: salt), digest != (second ? Optional(primary) : alternate) else { return false }
        if second { alternate = digest } else { primary = digest }
        return write(id)
    }

    mutating func verify(_ pin: String, id: Int64) -> Int? {
        guard !blocked, let digest = Self.derive(pin, salt: salt) else { return nil }
        let space = digest == primary ? 1 : (digest == alternate ? 2 : 0)
        failures = space == 0 ? min(10, failures + 1) : 0
        nextAttempt = failures >= 5 ? Date().timeIntervalSince1970 + min(900, 30 * pow(2.0, Double(failures - 5))) : 0
        guard write(id), space != 0 else { return nil }
        return space
    }
}
