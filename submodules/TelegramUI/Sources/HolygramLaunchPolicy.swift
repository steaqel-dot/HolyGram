import Foundation

// The standalone variant has its own bundle identifier and no app extensions.
// It never changes storage modes based on a temporarily missing entitlement.
enum HolygramLaunchPolicy {
    static func validTelegramCredentials(apiId: Int32, apiHash: String) -> Bool {
        return apiId > 0 && apiHash.utf8.count == 32 &&
            apiHash.utf8.allSatisfy { (48 ... 57).contains($0) || (65 ... 70).contains($0) || (97 ... 102).contains($0) } &&
            apiHash != String(repeating: "0", count: 32)
    }

    // Called only after the standalone app has proved access to this exact
    // group. This is a continuity marker, never an input to Keychain queries.
    // An installation predating the marker records its first verified scope.
    static func requireSameKeychainGroup(in directory: URL, verifiedGroup: String) throws {
        guard !verifiedGroup.isEmpty, !verifiedGroup.contains("*") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let url = directory.appendingPathComponent(".holygram-keychain-scope")
        let expected = Data(verifiedGroup.utf8)
        var stored: Data
        do {
            stored = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // Never replace an existing marker, even if another writer won.
            try expected.write(to: url, options: .withoutOverwriting)
            stored = try Data(contentsOf: url)
        }
        guard expected == stored else { throw CocoaError(.fileReadCorruptFile) }
    }

    // The standalone app does not run the shared-container upgrade that normally
    // creates telegram-data. BuildConfig needs that directory for its lock and key.
    static func preparePrivateRoot(_ rootPath: String) throws {
        try FileManager.default.createDirectory(atPath: rootPath, withIntermediateDirectories: true)
        let file = URL(fileURLWithPath: rootPath).appendingPathComponent(".tempkey")
        do {
            let existing = try Data(contentsOf: file)
            // BuildConfig supports a legacy 32-byte key or a 32-byte key plus 16-byte salt.
            guard existing.count == 32 || existing.count == 48 else {
                throw CocoaError(.fileReadCorruptFile)
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // A clean install has no key until BuildConfig creates it.
        }
    }

    static func hasPersistedKey(_ rootPath: String, key: Data, salt: Data) -> Bool {
        let file = URL(fileURLWithPath: rootPath).appendingPathComponent(".tempkey")
        guard key.count == 32, salt.count == 16, let stored = try? Data(contentsOf: file) else {
            return false
        }
        return stored == key + salt
    }

    enum Storage: Equatable {
        case sharedContainer
        case privateContainer
        case missingAppGroup
        case unexpectedExtensions
        case missingPrivateKeychain
    }

    static func storage(standalone: Bool, hasExtensions: Bool, hasAppGroup: Bool, hasPrivateKeychain: Bool) -> Storage {
        if standalone {
            guard !hasExtensions else { return .unexpectedExtensions }
            guard hasPrivateKeychain else { return .missingPrivateKeychain }
            return .privateContainer
        }
        guard hasAppGroup else { return .missingAppGroup }
        return .sharedContainer
    }
}
