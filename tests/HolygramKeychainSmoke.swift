// Runs only on a new CI simulator. No real account, profile or network is required.
import Foundation
import Security

@main
struct HolygramKeychainSmoke {
    static func main() throws {
        let id = "org.steaqel.HolyGram.Standalone"
        precondition(Bundle.main.bundleIdentifier == id)
        let probe = HolygramStandaloneKeychain.resolve(bundleId: id, legacyGroup: {
            BuildConfig.keychainAccessGroup(baseAppBundleId: id)
        })
        let group = try probe.get()
        let environment = PasscodeEnvironment.shared
        try environment.configure(PasscodeConfiguration(appGroupIdentifier: "group." + id, processRole: .mainApp, usesPrivateStorage: true), privateAccessGroup: { group })
        let shared = try environment.sharedAccessGroup()
        let individual = try environment.privateAccessGroup()
        precondition(shared == group && individual == group)

        let fm = FileManager.default
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let root = support.appendingPathComponent("HolygramStandalone/telegram-data")
        let previous = try? Data(contentsOf: root.appendingPathComponent(".tempkey"))
        try HolygramLaunchPolicy.preparePrivateRoot(root.path)
        let params = BuildConfig.deviceSpecificEncryptionParameters(root.path, baseAppBundleId: id)
        precondition(HolygramLaunchPolicy.hasPersistedKey(root.path, key: params.key, salt: params.salt))

        let keychain = PasscodeKeychain()
        let name = "ci.smoke"
        let item = try keychain.read(name)
        if CommandLine.arguments.contains("--reopen") {
            precondition(previous == params.key + params.salt)
            precondition(item == Data([7]))
            try keychain.remove(name)
            let removed = try keychain.read(name)
            precondition(removed == nil)
        } else {
            precondition(previous == nil && item == nil)
            try keychain.write(Data([6]), account: name, biometric: false)
            try keychain.write(Data([7]), account: name, biometric: false)
        }
        print("HG_SMOKE_OK")
    }
}
