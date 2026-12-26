import Foundation
import Security

@main
struct ProbeTests {
    static func main() throws {
        typealias KC = HolygramStandaloneKeychain
        let id = SigningProbe.identifier
        let mine = "SIMTEAM123." + id
        let lower = "SIMTEAM123." + id.lowercased()
        let shared = "SIMTEAM123.shared"
        let demo = "DEMOAPP123.shared"
        let wildcard = "SIMTEAM123.*"
        let sample = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let declared = SigningMetadata.xml(sample)
        precondition(declared?["application-identifier"] as? String == mine)
        precondition((declared?["keychain-access-groups"] as? [String])?.first == shared)
        for data in [Data(), Data([0xcf, 0xfa, 0xed, 0xfe]), Data(repeating: 255, count: 300)] {
            precondition(SigningMetadata.xml(data) == nil)
        }
        func check(_ first: String?, _ app: String?, _ allowed: String?, _ expected: String,
                   bundle: String = SigningProbe.identifier, fault: String = "") {
            var live: [String: String] = [:]
            var adds = 0
            var reads = 0
            let ops = KC.Operations(add: { attrs in
                adds += 1
                precondition(adds <= 6)
                let key = attrs[kSecAttrAccount as String] as! String
                precondition(UUID(uuidString: key) != nil && live.isEmpty)
                precondition(attrs[kSecValueData as String] as? Data == Data([1]))
                precondition(attrs[kSecAttrSynchronizable as String] as? Bool == false)
                let requested = attrs[kSecAttrAccessGroup as String] as? String
                if let requested {
                    precondition(KC.isPrivate(requested, bundleId: id))
                    if requested != allowed { return (errSecMissingEntitlement, nil) }
                } else if fault == "locked" {
                    return (errSecInteractionNotAllowed, nil)
                }
                guard let actual = requested ?? first else { return (errSecMissingEntitlement, nil) }
                live[key] = actual
                return (errSecSuccess, actual)
            }, read: { attrs in
                reads += 1
                let key = attrs[kSecAttrAccount as String] as! String
                let group = attrs[kSecAttrAccessGroup as String] as! String
                precondition(group == live[key] && group == allowed && KC.isPrivate(group, bundleId: id))
                return fault == "read" ? (errSecItemNotFound, nil) : (errSecSuccess, Data([1]))
            }, remove: { attrs in
                let key = attrs[kSecAttrAccount as String] as! String
                let group = attrs[kSecAttrAccessGroup as String] as! String
                precondition(live.removeValue(forKey: key) == group)
                return fault == "delete" ? errSecAuthFailed : errSecSuccess
            })
            let metadata: [String: Any]? = app.map {
                ["application-identifier": $0, "keychain-access-groups": [first].compactMap { $0 }]
            }
            let result = SigningProbe.run(id: bundle, declarations: metadata, ops: ops)
            precondition(result == expected && live.isEmpty, result)
            if bundle != id { precondition(adds == 0) }
            if allowed == nil { precondition(reads == 0) }
            if !fault.isEmpty { precondition(adds == 1) }
            print("PASS", result)
        }

        check(mine, mine, mine, "OK-EEE")
        check(lower, lower, lower, "OK-LLL")
        check(shared, mine, mine, "OK-OEO")
        check(shared, mine, nil, "PRIVATE-34018-OEO")
        check(shared, lower, lower, "LOWER-OLO")
        check(demo, mine, mine, "EXACT-OEO")
        check(wildcard, wildcard, nil, "PRIVATE-34018-WWW")
        // Reproduce a wildcard default and an unrelated application-identifier.
        // A private group can work only if the final signature actually grants it.
        check(wildcard, shared, nil, "PRIVATE-34018-WOW")
        check(mine, shared, mine, "OK-EOE")
        check(nil, mine, mine, "EXACT-NEN")
        check(nil, nil, nil, "ADD-34018-NNN")
        check(shared, nil, nil, "PRIVATE-34018-ONN")
        check(mine, mine, nil, "ID-CHANGED", bundle: id + ".copy")
        check(mine, mine, nil, "ADD-25308-NEE", fault: "locked")
        check(mine, mine, mine, "READ-25300-EEE", fault: "read")
        check(shared, mine, nil, "DELETE-25293-OEO", fault: "delete")
        print("All signing diagnostic cases passed.")
    }
}
