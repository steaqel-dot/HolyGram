import Foundation
import Security

@main
struct HolygramKeychainTests {
    typealias Keychain = HolygramStandaloneKeychain
    static let bundle = "org.steaqel.HolyGram.Standalone"
    static let own = "NEWTEAM123." + bundle
    static let normalized = "NEWTEAM123." + bundle.lowercased()

    static func main() {
        // Simulate the Security framework, including a shared default and denied explicit groups.
        func check(_ name: String, first: String?, explicit: String? = nil,
                   legacy: String? = nil, add: OSStatus = errSecSuccess,
                   read: OSStatus = errSecSuccess, delete: OSStatus = errSecSuccess,
                   marker: Data = Data([1]), expected: Result<String, Keychain.Failure>) {
            var active = Set<String>()
            var adds = 0
            var lookups = 0
            var reads = 0
            let operations = Keychain.Operations(add: { attributes in
                let id = attributes[kSecAttrAccount as String] as! String
                precondition(UUID(uuidString: id) != nil)
                precondition(attributes[kSecReturnAttributes as String] as? Bool == true)
                precondition(attributes[kSecAttrSynchronizable as String] as? Bool == false)
                precondition(attributes[kSecValueData as String] as? Data == Data([1]))
                precondition(attributes[kSecAttrAccessible as String] as? String == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String))
                let requested = attributes[kSecAttrAccessGroup as String] as? String
                adds += 1
                if adds == 1 {
                    precondition(requested == nil)
                    if add != errSecSuccess { return (add, nil) }
                } else {
                    precondition(adds == 2 && requested == own)
                    if explicit == nil { return (errSecMissingEntitlement, nil) }
                }
                precondition(active.insert(id).inserted)
                return (errSecSuccess, adds == 1 ? first : explicit)
            }, read: { query in
                let id = query[kSecAttrAccount as String] as! String
                precondition(active.contains(id))
                precondition(query[kSecReturnData as String] as? Bool == true)
                let group = query[kSecAttrAccessGroup as String] as? String
                precondition(group == own || group == normalized)
                reads += 1
                return (read, marker)
            }, remove: { query in
                let id = query[kSecAttrAccount as String] as! String
                precondition(active.remove(id) != nil)
                precondition(query[kSecValueData as String] == nil && query[kSecReturnData as String] == nil)
                return delete
            })
            let result = Keychain.resolve(bundleId: bundle, legacyGroup: {
                lookups += 1
                return legacy
            }, operations: operations)
            precondition(result == expected, name)
            precondition(active.isEmpty, name)
            if case .success = result {
                precondition(reads == 1)
                if first == own || first == normalized { precondition(lookups == 0) }
            }
        }

        check("signed app", first: own, expected: .success(own))
        check("lowercase entitlement", first: normalized, expected: .success(normalized))
        check("shared default", first: "NEWTEAM123.shared", explicit: own, expected: .success(own))
        check("explicit denied", first: "NEWTEAM123.shared", expected: .failure(.init(stage: "PRIVATE", status: errSecMissingEntitlement)))
        check("no group attribute", first: nil, explicit: own, legacy: own, expected: .success(own))
        check("no default", first: nil, explicit: own, legacy: own, add: errSecMissingEntitlement, expected: .success(own))
        check("app group", first: "group." + bundle, expected: .failure(.init(stage: "GROUP", status: nil)))
        check("blocked", first: own, legacy: own, add: errSecInteractionNotAllowed, expected: .failure(.init(stage: "ADD", status: errSecInteractionNotAllowed)))
        check("collision", first: own, add: errSecDuplicateItem, expected: .failure(.init(stage: "ADD", status: errSecDuplicateItem)))
        check("read error", first: own, read: errSecItemNotFound, expected: .failure(.init(stage: "READ", status: errSecItemNotFound)))
        check("wrong marker", first: own, marker: Data([2]), expected: .failure(.init(stage: "DATA", status: nil)))
        check("delete error", first: own, delete: errSecAuthFailed, expected: .failure(.init(stage: "DELETE", status: errSecAuthFailed)))
        for invalid in ["", "TEAM.*", "group." + bundle, "TEAM.shared." + bundle, "TEAM." + bundle + ".other", "*." + bundle] {
            precondition(!Keychain.isPrivate(invalid, bundleId: bundle))
        }
        print("Standalone Keychain probes and scope checks passed.")
    }
}
