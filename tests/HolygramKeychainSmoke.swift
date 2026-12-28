// Runs only on a new CI simulator. No real account, profile or network is required.
import Foundation
import Security
import UIKit

@objc(HolygramSmokeScene)
final class HolygramSmokeScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        self.window = window
        window.makeKeyAndVisible()
        DispatchQueue.main.async { HolygramKeychainSmoke.runChecks() }
    }
}

@main
final class HolygramKeychainSmoke: UIResponder, UIApplicationDelegate {
    // simctl can miss console output when a process finishes before it attaches.
    static func mark(_ stage: String) {
        let path = NSHomeDirectory() + "/Documents/result"
        try! stage.write(toFile: path, atomically: true, encoding: .utf8)
    }

    static func runChecks() {
        mark("started")
        do {
            try verify()
            mark(CommandLine.arguments.contains("--reopen") ? "reopened" : "created")
        } catch let failure as HolygramStandaloneKeychain.Failure {
            mark("failure: probe \(failure.stage) \(failure.status ?? 0)")
        } catch let PasscodeError.keychain(status) {
            mark("failure: passcode \(status)")
        } catch {
            mark("failure: \((error as NSError).domain) \((error as NSError).code)")
        }
    }

    static func verify() throws {
        let id = CommandLine.arguments.contains("--personal") ? "dev.example.owned.Holygram" : "org.steaqel.HolyGram.Standalone"
        precondition(Bundle.main.bundleIdentifier == id)
        mark("probe")
        let probe = HolygramStandaloneKeychain.resolveForLaunch(bundleId: id, legacyGroup: {
            BuildConfig.keychainAccessGroup(baseAppBundleId: id)
        })
        let group = try probe.get()
        precondition(group == "SIMTEAM123." + id)
        mark("passcode-environment")
        let environment = PasscodeEnvironment.shared
        try environment.configure(PasscodeConfiguration(appGroupIdentifier: "group." + id, processRole: .mainApp, usesPrivateStorage: true), privateAccessGroup: { group })
        let shared = try environment.sharedAccessGroup()
        let individual = try environment.privateAccessGroup()
        precondition(shared == group && individual == group)

        let fm = FileManager.default
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let root = support.appendingPathComponent("HolygramStandalone/telegram-data")
        let previous = try? Data(contentsOf: root.appendingPathComponent(".tempkey"))
        mark("directory")
        try HolygramLaunchPolicy.preparePrivateRoot(root.path)
        try HolygramLaunchPolicy.requireSameKeychainGroup(in: root.deletingLastPathComponent(), verifiedGroup: group)
        mark("generate-key")
        let params = BuildConfig.deviceSpecificEncryptionParameters(root.path, baseAppBundleId: id)
        precondition(HolygramLaunchPolicy.hasPersistedKey(root.path, key: params.key, salt: params.salt))

        let keychain = PasscodeKeychain()
        let name = "ci.smoke"
        mark("read-keychain")
        let item = try keychain.read(name)
        if CommandLine.arguments.contains("--reopen") {
            mark("reopen")
            precondition(previous == params.key + params.salt)
            precondition(item == Data([7]))
            try keychain.remove(name)
            let removed = try keychain.read(name)
            precondition(removed == nil)
        } else {
            mark("first")
            precondition(previous == nil && item == nil)
            try keychain.write(Data([6]), account: name, biometric: false)
            try keychain.write(Data([7]), account: name, biometric: false)
        }
    }
}
