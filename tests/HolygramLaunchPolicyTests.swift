import Foundation

@main
struct HolygramLaunchPolicyTests {
    static func main() throws {
        typealias Policy = HolygramLaunchPolicy
        precondition(!Policy.validTelegramCredentials(apiId: 0, apiHash: String(repeating: "a", count: 32)))
        precondition(!Policy.validTelegramCredentials(apiId: 1, apiHash: String(repeating: "0", count: 32)))
        precondition(!Policy.validTelegramCredentials(apiId: 1, apiHash: String(repeating: "z", count: 32)))
        precondition(Policy.validTelegramCredentials(apiId: 12345, apiHash: String(repeating: "a", count: 32)))
        precondition(Policy.storage(standalone: false, hasExtensions: true, hasAppGroup: false, hasPrivateKeychain: true) == .missingAppGroup)
        precondition(Policy.storage(standalone: false, hasExtensions: true, hasAppGroup: true, hasPrivateKeychain: true) == .sharedContainer)
        precondition(Policy.storage(standalone: true, hasExtensions: false, hasAppGroup: false, hasPrivateKeychain: true) == .privateContainer)
        precondition(Policy.storage(standalone: true, hasExtensions: false, hasAppGroup: true, hasPrivateKeychain: true) == .privateContainer)
        precondition(Policy.storage(standalone: true, hasExtensions: true, hasAppGroup: false, hasPrivateKeychain: true) == .unexpectedExtensions)
        precondition(Policy.storage(standalone: true, hasExtensions: false, hasAppGroup: false, hasPrivateKeychain: false) == .missingPrivateKeychain)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("telegram-data").path
        let file = URL(fileURLWithPath: path).appendingPathComponent(".tempkey")
        try Policy.preparePrivateRoot(path)
        let original = "NEWTEAM123.org.steaqel.HolyGram.Standalone"
        try Policy.requireSameKeychainGroup(in: root, verifiedGroup: original)
        try Policy.requireSameKeychainGroup(in: root, verifiedGroup: original)
        for changed in ["", "NEWTEAM123.*", original.lowercased(), "OLDTEAM321.org.steaqel.HolyGram.Standalone"] {
            do {
                try Policy.requireSameKeychainGroup(in: root, verifiedGroup: changed)
                preconditionFailure("Changed Keychain scope accepted")
            } catch let error as CocoaError where error.code == .fileReadCorruptFile {}
            try Policy.requireSameKeychainGroup(in: root, verifiedGroup: original)
        }
        let scopeFile = root.appendingPathComponent(".holygram-keychain-scope")
        try Data([0]).write(to: scopeFile)
        do {
            try Policy.requireSameKeychainGroup(in: root, verifiedGroup: original)
            preconditionFailure("Invalid scope marker replaced")
        } catch let error as CocoaError where error.code == .fileReadCorruptFile {
            let after = try Data(contentsOf: scopeFile)
            precondition(after == Data([0]))
        }
        let key = Data(repeating: 1, count: 32)
        let salt = Data(repeating: 2, count: 16)
        precondition(!Policy.hasPersistedKey(path, key: key, salt: salt))
        try key.write(to: file)
        try Policy.preparePrivateRoot(path)
        try (key + salt).write(to: file)
        try Policy.preparePrivateRoot(path)
        precondition(Policy.hasPersistedKey(path, key: key, salt: salt))
        precondition(!Policy.hasPersistedKey(path, key: key, salt: Data(repeating: 3, count: 16)))
        let damaged = Data([0])
        try damaged.write(to: file)
        do {
            try Policy.preparePrivateRoot(path)
            preconditionFailure("Damaged key accepted")
        } catch let error as CocoaError where error.code == .fileReadCorruptFile {
            let after = try Data(contentsOf: file)
            precondition(after == damaged)
        }
        print("Holygram launch policy, clean install and reopen checks passed.")
    }
}
