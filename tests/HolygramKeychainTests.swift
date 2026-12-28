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
                    precondition((adds == 2 && requested == own) || (adds == 3 && requested == normalized))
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
        // Same denial as PRIVATE-34018-WOW, plus the cases that may recover.
        func probeSequence(first: String, legacy: String?, allowed: String?,
                           expected: [String], status: OSStatus = errSecMissingEntitlement,
                           expectedFailure: String = "PRIVATE", returnedGroup: String? = nil) {
            var attempts = [String]()
            var live = [String: String]()
            var reads = 0
            let operations = Keychain.Operations(add: { query in
                let account = query[kSecAttrAccount as String] as! String
                let requested = query[kSecAttrAccessGroup as String] as? String
                if let requested {
                    precondition(Keychain.isPrivate(requested, bundleId: bundle))
                    attempts.append(requested)
                    guard requested == allowed else { return (status, nil) }
                }
                let actual = requested == nil ? first : (returnedGroup ?? requested!)
                live[account] = actual
                return (errSecSuccess, actual)
            }, read: { query in
                let account = query[kSecAttrAccount as String] as! String
                let group = query[kSecAttrAccessGroup as String] as! String
                precondition(live[account] == group && group == allowed)
                reads += 1
                return (errSecSuccess, Data([1]))
            }, remove: { query in
                let account = query[kSecAttrAccount as String] as! String
                let group = query[kSecAttrAccessGroup as String] as! String
                precondition(live.removeValue(forKey: account) == group)
                return errSecSuccess
            })
            let value = Keychain.resolve(bundleId: bundle, legacyGroup: { legacy }, operations: operations)
            precondition(live.isEmpty && attempts == expected)
            if let allowed, returnedGroup == nil {
                precondition(value == .success(allowed) && reads == 1)
            } else {
                let code: OSStatus? = expectedFailure == "GROUP" ? nil : status
                precondition(value == .failure(.init(stage: expectedFailure, status: code)) && reads == 0)
            }
        }
        let wildcard = "NEWTEAM123.*"
        probeSequence(first: wildcard, legacy: own, allowed: nil, expected: [own, normalized])
        probeSequence(first: wildcard, legacy: own, allowed: normalized, expected: [own, normalized])
        let alternate = "OLDTEAM321." + bundle
        probeSequence(first: wildcard, legacy: alternate, allowed: alternate, expected: [own, normalized, alternate])
        probeSequence(first: wildcard, legacy: "OTHER.shared", allowed: nil, expected: [own, normalized])
        probeSequence(first: wildcard, legacy: alternate, allowed: nil, expected: [own], status: errSecInteractionNotAllowed)
        probeSequence(first: wildcard, legacy: alternate, allowed: own, expected: [own],
                      expectedFailure: "GROUP", returnedGroup: "NEWTEAM123.shared")
        precondition(!Keychain.isPrivate(wildcard, bundleId: "*"))
        for invalid in ["", "TEAM.*", "group." + bundle, "TEAM.shared." + bundle, "TEAM." + bundle + ".other", "*." + bundle] {
            precondition(!Keychain.isPrivate(invalid, bundleId: bundle))
        }
        testPersonalIdentity()
        print("Standalone Keychain probes and scope checks passed.")
    }

    static func testPersonalIdentity() {
        let id = "dev.example.owned.Holygram"
        let signed = "NEWTEAM123." + id
        let rejected: Result<String, Keychain.Failure> = .failure(.init(stage: "IDENTITY", status: nil))
        var calls = [String]()
        var deny = false
        var wrongReturn = false
        let ops = Keychain.Operations(add: { query in
            precondition(query[kSecAttrAccessGroup as String] as? String == signed)
            calls.append("add")
            if deny { return (errSecMissingEntitlement, nil) }
            return (errSecSuccess, wrongReturn ? "NEWTEAM123.other" : signed)
        }, read: { query in
            precondition(query[kSecAttrAccessGroup as String] as? String == signed)
            calls.append("read")
            return (errSecSuccess, Data([1]))
        }, remove: { _ in
            calls.append("remove")
            return errSecSuccess
        })
        for invalid in ["", "com.apple.Test", "group.example", "a..b", "com.x.*", "com.x_t", "one", "ph.telegra.Telegraph", "org.steaqel.HolyGram.SignCheck"] {
            precondition(Keychain.resolvePersonal(bundleId: invalid, appID: "NEWTEAM123." + invalid, operations: ops) == rejected)
        }
        for other in ["NEWTEAM123.*", "NEWTEAM123.some.other.app", "TEAM." + id, signed.lowercased(), signed + ".x"] {
            precondition(Keychain.resolvePersonal(bundleId: id, appID: other, operations: ops) == rejected)
        }
        precondition(calls.isEmpty)
        precondition(Keychain.resolvePersonal(bundleId: id, appID: signed, operations: ops) == .success(signed))
        precondition(calls == ["add", "read", "remove"])
        calls.removeAll()
        deny = true
        precondition(Keychain.resolvePersonal(bundleId: id, appID: signed, operations: ops) == .failure(.init(stage: "PRIVATE", status: errSecMissingEntitlement)))
        precondition(calls == ["add"])
        calls.removeAll()
        deny = false
        wrongReturn = true
        precondition(Keychain.resolvePersonal(bundleId: id, appID: signed, operations: ops) == .failure(.init(stage: "GROUP", status: nil)))
        precondition(calls == ["add", "remove"])

        // Only the entitlement slot of a well-formed thin arm64 image is read.
        let xml = try! PropertyListSerialization.data(fromPropertyList: ["application-identifier": signed], format: .xml, options: 0)
        let length = UInt32(28 + xml.count)
        var image = Data()
        func add(_ word: UInt32) { withUnsafeBytes(of: word) { image.append(contentsOf: $0) } }
        for word: UInt32 in [0xfeedfacf, 0x0100000c, 0, 2, 1, 16, 0, 0, 0x1d, 16, 48, length] { add(word.littleEndian) }
        for word: UInt32 in [0xfade0cc0, length, 1, 5, 20, 0xfade7171, UInt32(xml.count + 8)] { add(word.bigEndian) }
        image.append(xml)
        precondition(Keychain.signedApplicationID(image) == signed)
        for i in 0..<image.count {
            precondition(Keychain.signedApplicationID(Data(image.prefix(i))) == nil)
        }
        for i in [0, 4, 16, 20, 32, 36, 40, 44, 48, 52, 56, 60, 64, 68, 72] {
            var broken = image
            broken.replaceSubrange(i..<(i + 4), with: [255, 255, 255, 255])
            precondition(Keychain.signedApplicationID(broken) == nil)
        }
        print("Personal Bundle ID, malformed declarations, scope mismatch and denied Keychain checks passed.")
    }
}
