import Foundation
import SwiftSignalKit

public struct HolyChatRule: Codable {
    public init() {}
    public var space = 0 // 1 and 2 are hidden, 3 is visible but locked.
    public var alias = ""
    public var avatar = ""
    public var notices = 0
    public var hidden: Bool { return space == 1 || space == 2 }
}

public struct HolyPrivacy: Codable {
    public static let supportsSettingsV2 = false
    public private(set) var revision: Int = 0
    public var rules: [String: HolyChatRule] = [:]
    public var hidePhone = false
    public var hideStars = false
    public var hideAccounts = false
    public var coverSwitcher = false
    public var coverCapture = false
    public var coverPhotos = false
    public var biometric = false
    public var delay = 0
    public var notices = 0
    public var hidesCounts: Bool { return rules.values.contains { $0.hidden } }
    public func rule(_ peer: Int64) -> HolyChatRule { return rules[String(peer)] ?? HolyChatRule() }
    public func notice(_ peer: Int64) -> Int {
        let value = rule(peer)
        if value.space != 0 { return 3 }
        return value.notices == 0 ? notices : value.notices - 1
    }

    private static let lock = NSLock()
    private static var cache: [Int64: HolyPrivacy] = [:]
    public static let changes = ValuePromise<Int>(0)
    public static let request = Notification.Name("HolyPrivacy.request")
    public static let changed = Notification.Name("HolyPrivacy.changed")
    public static func load(_ account: Int64) -> HolyPrivacy {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[account] { return cached }
        let data = UserDefaults.standard.data(forKey: "HolyPrivacy.1." + String(account))
        let result = data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
        cache[account] = result
        return result
    }

    public mutating func save(_ account: Int64) {
        self.revision &+= 1
        guard let bytes = try? JSONEncoder().encode(self) else { return }
        Self.lock.lock()
        Self.cache[account] = self
        Self.lock.unlock()
        UserDefaults.standard.set(bytes, forKey: "HolyPrivacy.1." + String(account))
        // The notification extension only gets redaction flags, never PINs, names or avatars.
        if let id = Bundle.main.bundleIdentifier, let group = UserDefaults(suiteName: "group." + id) {
            var flags = ["default": notices, "counts": hidesCounts ? 1 : 0]
            for key in rules.keys {
                if let peer = Int64(key) { flags[key] = notice(peer) }
            }
            group.set(flags, forKey: "HolyNotice." + String(account))
        }
        Self.changes.set(self.revision)
        NotificationCenter.default.post(name: Self.changed, object: account)
    }
}
