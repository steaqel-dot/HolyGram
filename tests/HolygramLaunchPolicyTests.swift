import Foundation

@main
struct HolygramLaunchPolicyTests {
    static func main() {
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
        print("Holygram launch policy passed.")
    }
}
