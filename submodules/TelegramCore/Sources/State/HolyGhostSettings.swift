import Foundation

/// Opt-in, per Telegram account on this device. No message bodies in preferences.
public struct HolyGhostSettings: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let hideReads = Self(rawValue: 1 << 0)
    public static let hideOnline = Self(rawValue: 1 << 1)
    public static let hideTyping = Self(rawValue: 1 << 2)
    public static let keepMessages = Self(rawValue: 1 << 3)
    public static let keepChats = Self(rawValue: 1 << 4)

    static func key(_ account: Int64) -> String {
        return "HolyGhost.v1.\(account)"
    }

    public static func load(_ account: Int64) -> Self {
        return Self(rawValue: UserDefaults.standard.integer(forKey: key(account)))
    }

    var keepsHistory: Bool {
        return !self.isDisjoint(with: [.keepMessages, .keepChats])
    }

    func keepCopy(wholeChat: Bool) -> Bool {
        return self.contains(.keepMessages) || (wholeChat && self.contains(.keepChats))
    }

    public func allowsRead(secret: Bool) -> Bool {
        return secret || !self.contains(.hideReads)
    }

    func publishPresence(_ online: Bool) -> Bool {
        return online && !self.contains(.hideOnline)
    }

    static func eligible(cloud: Bool, protected: Bool, temporary: Bool, service: Bool) -> Bool {
        return cloud && !protected && !temporary && !service
    }
}
