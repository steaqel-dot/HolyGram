import Foundation
import Security

/// Resolves the private Keychain of a standalone main app *after* signing.
/// A signing service can use a different App ID prefix than the build template.
/// Never use a shared default group for passcodes or wallet data.
public enum HolygramStandaloneKeychain {
    public struct Failure: Error, Equatable {
        public let stage: String
        public let status: OSStatus?
    }

    typealias Query = [String: Any]

    struct Operations {
        let add: (Query) -> (OSStatus, String?)
        let read: (Query) -> (OSStatus, Data?)
        let remove: (Query) -> OSStatus

        static var system: Operations {
            return Operations(add: { attributes in
                var result: CFTypeRef?
                let status = SecItemAdd(attributes as CFDictionary, &result)
                let fields = result as? [String: Any]
                return (status, fields?[kSecAttrAccessGroup as String] as? String)
            }, read: { query in
                var result: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &result)
                return (status, result as? Data)
            }, remove: { query in
                return SecItemDelete(query as CFDictionary)
            })
        }
    }

    private static func prefix(_ group: String) -> String? {
        guard let dot = group.firstIndex(of: ".") else { return nil }
        let value = String(group[..<dot])
        guard !value.isEmpty, value.lowercased() != "group",
              value.utf8.allSatisfy({ (48 ... 57).contains($0) || (65 ... 90).contains($0) || (97 ... 122).contains($0) }) else {
            return nil
        }
        return value
    }

    static func isPrivate(_ group: String, bundleId: String) -> Bool {
        guard !bundleId.isEmpty, !bundleId.contains("*"), let seed = self.prefix(group) else { return false }
        // Use the spelling iOS actually returned. Some signers normalize the App ID.
        return group == seed + "." + bundleId || group == seed + "." + bundleId.lowercased()
    }

    // A personal signer may assign a dedicated Bundle ID. Never infer it from
    // Team ID, a profile wildcard, or the first (possibly shared) group.
    static let distributionBundle = "org.steaqel.HolyGram.Standalone"

    static func validPersonalID(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        let lower = id.lowercased()
        guard id.utf8.count <= 255, parts.count >= 2,
              !lower.hasPrefix("group."), !lower.hasPrefix("com.apple."),
              lower != "ph.telegra.telegraph", !lower.hasPrefix("ph.telegra.telegraph."),
              lower != "org.steaqel.holygram.signcheck", lower != "org.steaqel.holygram.groupcheck"
        else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.utf8.allSatisfy {
                (48 ... 57).contains($0) || (65 ... 90).contains($0) || (97 ... 122).contains($0) || $0 == 45
            }
        }
    }

    public static func resolveForLaunch(bundleId: String, legacyGroup: () -> String?) -> Result<String, Failure> {
        if bundleId == distributionBundle {
            return resolve(bundleId: bundleId, legacyGroup: legacyGroup)
        }
        guard validPersonalID(bundleId), let executable = Bundle.main.executableURL,
              let image = try? Data(contentsOf: executable, options: .alwaysMapped),
              let appID = signedApplicationID(image) else {
            return .failure(Failure(stage: "IDENTITY", status: nil))
        }
        return resolvePersonal(bundleId: bundleId, appID: appID, operations: .system)
    }

    static func resolvePersonal(bundleId: String, appID: String, operations: Operations) -> Result<String, Failure> {
        guard validPersonalID(bundleId), let seed = prefix(appID),
              seed.utf8.count == 10, appID == seed + "." + bundleId else {
            return .failure(Failure(stage: "IDENTITY", status: nil))
        }
        // An XML declaration is only a candidate. Security must allow an
        // explicit add, read and cleanup for precisely that group.
        return resolve(bundleId: bundleId, legacyGroup: { nil }, operations: operations, exactGroup: appID)
    }

    // Read the optional XML slot of our own thin arm64 executable. This is
    // not signature verification. Unsupported formats fail closed for changed
    // identifiers. The original distribution ID does not depend on this.
    static func signedApplicationID(_ data: Data) -> String? {
        func word(_ offset: Int, little: Bool = false) -> Int {
            guard offset >= 0, offset <= data.count - 4 else { return -1 }
            let raw = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
            return Int(little ? UInt32(littleEndian: raw) : UInt32(bigEndian: raw))
        }
        guard data.count >= 32, word(0, little: true) == 0xfeedfacf,
              word(4, little: true) == 0x0100000c else { return nil }
        let count = word(16, little: true)
        let end = 32 + word(20, little: true)
        guard count > 0, count <= 4096, end <= data.count else { return nil }
        var cursor = 32
        var signature: (Int, Int)?
        for _ in 0..<count {
            guard cursor + 8 <= end else { return nil }
            let length = word(cursor + 4, little: true)
            guard length >= 8, cursor + length <= end else { return nil }
            if word(cursor, little: true) == 0x1d {
                guard length >= 16, signature == nil else { return nil }
                signature = (word(cursor + 8, little: true), word(cursor + 12, little: true))
            }
            cursor += length
        }
        guard cursor == end, let (start, size) = signature,
              start >= end, size >= 12, start + size <= data.count,
              word(start) == 0xfade0cc0 else { return nil }
        let total = word(start + 4)
        let slots = word(start + 8)
        guard total <= size, slots > 0, slots <= 128, 12 + 8 * slots <= total else { return nil }
        var xml: Data?
        for i in 0..<slots {
            let entry = start + 12 + 8 * i
            guard word(entry) == 5 else { continue }
            let offset = word(entry + 4)
            guard xml == nil, offset >= 12 + 8 * slots, offset + 8 <= total else { return nil }
            let item = start + offset
            let bytes = word(item + 4)
            guard word(item) == 0xfade7171, bytes > 8, bytes <= 262144, offset + bytes <= total else { return nil }
            xml = data.subdata(in: (item + 8)..<(item + bytes))
        }
        guard let xml, let fields = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil) as? [String: Any] else { return nil }
        return fields["application-identifier"] as? String
    }

    /// Only a new, device-local, non-secret probe may be added without an explicit group.
    /// Every subsequent read and all passcode operations use the validated group.
    public static func resolve(bundleId: String, legacyGroup: () -> String?) -> Result<String, Failure> {
        return self.resolve(bundleId: bundleId, legacyGroup: legacyGroup, operations: .system)
    }

    static func resolve(bundleId: String, legacyGroup: () -> String?, operations: Operations, exactGroup: String? = nil) -> Result<String, Failure> {
        var defaultGroup: String?
        func probe(_ requested: String?) -> Result<String, Failure> {
            var query: Query = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "org.steaqel.holygram.launch-check",
                kSecAttrAccount as String: UUID().uuidString,
                kSecAttrSynchronizable as String: false
            ]
            if let requested {
                query[kSecAttrAccessGroup as String] = requested
            }
            let marker = Data([1])
            var insert = query
            insert[kSecValueData as String] = marker
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            insert[kSecReturnAttributes as String] = true
            let (status, returned) = operations.add(insert)
            guard status == errSecSuccess else {
                return .failure(Failure(stage: requested == nil ? "ADD" : "PRIVATE", status: status))
            }

            // Match only our random account. Do not delete anything on a failed add.
            if requested == nil { defaultGroup = returned }
            let group = returned ?? requested
            if let group, !group.isEmpty {
                query[kSecAttrAccessGroup as String] = group
            }
            let result: Result<String, Failure>
            if let group, self.isPrivate(group, bundleId: bundleId), requested == nil || requested == group {
                var read = query
                read[kSecReturnData as String] = true
                read[kSecMatchLimit as String] = kSecMatchLimitOne
                let (readStatus, data) = operations.read(read)
                if readStatus != errSecSuccess {
                    result = .failure(Failure(stage: "READ", status: readStatus))
                } else if data != marker {
                    result = .failure(Failure(stage: "DATA", status: nil))
                } else {
                    result = .success(group)
                }
            } else {
                result = .failure(Failure(stage: "GROUP", status: nil))
            }

            let cleanup = operations.remove(query)
            guard cleanup == errSecSuccess || cleanup == errSecItemNotFound else {
                return .failure(Failure(stage: "DELETE", status: cleanup))
            }
            return result
        }

        if let exactGroup { return probe(exactGroup) }
        let initial = probe(nil)
        guard case let .failure(failure) = initial,
              failure.stage == "GROUP" ||
                (failure.stage == "ADD" && (failure.status == errSecMissingEntitlement || failure.status == errSecParam)) else {
            return initial
        }

        // A shared default is only a prefix hint. Never put credentials in it.
        // Only retry a denied add. A read, cleanup, or unexpected group failure
        // must not silently open a different store.
        var attempted = Set<String>()
        var last = initial
        func tryPrivateGroup(_ name: String) -> Result<String, Failure>? {
            guard self.isPrivate(name, bundleId: bundleId), attempted.insert(name).inserted else { return nil }
            let value = probe(name)
            if case let .failure(error) = value, error.stage == "PRIVATE", error.status == errSecMissingEntitlement {
                last = value
                return nil
            }
            return value
        }

        if let group = defaultGroup, let seed = self.prefix(group) {
            if let result = tryPrivateGroup(seed + "." + bundleId) { return result }
            if let result = tryPrivateGroup(seed + "." + bundleId.lowercased()) { return result }
        }
        // BuildConfig may know a different App ID prefix. Check its candidate
        // independently, with the same write/read/delete proof as above.
        if let legacy = legacyGroup(), self.isPrivate(legacy, bundleId: bundleId),
           let seed = self.prefix(legacy) {
            if let result = tryPrivateGroup(legacy) { return result }
            for suffix in [bundleId, bundleId.lowercased()] {
                if let result = tryPrivateGroup(seed + "." + suffix) { return result }
            }
        }
        return last
    }
}
