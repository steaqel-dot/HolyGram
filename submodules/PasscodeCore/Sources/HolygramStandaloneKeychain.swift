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

    /// Only a new, device-local, non-secret probe may be added without an explicit group.
    /// Every subsequent read and all passcode operations use the validated group.
    public static func resolve(bundleId: String, legacyGroup: () -> String?) -> Result<String, Failure> {
        return self.resolve(bundleId: bundleId, legacyGroup: legacyGroup, operations: .system)
    }

    static func resolve(bundleId: String, legacyGroup: () -> String?, operations: Operations) -> Result<String, Failure> {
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
