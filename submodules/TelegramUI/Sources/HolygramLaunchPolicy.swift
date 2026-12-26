import Foundation

// The standalone variant has its own bundle identifier and no app extensions.
// It never changes storage modes based on a temporarily missing entitlement.
enum HolygramLaunchPolicy {
    static func validTelegramCredentials(apiId: Int32, apiHash: String) -> Bool {
        return apiId > 0 && apiHash.utf8.count == 32 &&
            apiHash.utf8.allSatisfy { (48 ... 57).contains($0) || (65 ... 70).contains($0) || (97 ... 102).contains($0) } &&
            apiHash != String(repeating: "0", count: 32)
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
