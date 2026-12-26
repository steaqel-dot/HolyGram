import Foundation

@main
enum HolyGhostTests {
    static func main() {
        let first: Int64 = 12345
        let second: Int64 = 54321
        let defaults = UserDefaults.standard
        defer {
            defaults.removeObject(forKey: HolyGhostSettings.key(first))
            defaults.removeObject(forKey: HolyGhostSettings.key(second))
        }
        precondition(HolyGhostSettings.load(second).isEmpty)
        for mask in 0 ..< 32 {
            defaults.set(mask, forKey: HolyGhostSettings.key(first))
            let value = HolyGhostSettings.load(first)
            precondition(value.rawValue == mask && HolyGhostSettings.load(second).isEmpty)
            precondition(value.allowsRead(secret: true))
            precondition(value.allowsRead(secret: false) == (mask & 1 == 0))
            precondition(!value.publishPresence(false))
            precondition(value.publishPresence(true) == (mask & 2 == 0))
            precondition(value.contains(.hideTyping) == (mask & 4 != 0))
            precondition(value.keepCopy(wholeChat: false) == (mask & 8 != 0))
            precondition(value.keepCopy(wholeChat: true) == (mask & 24 != 0))
            precondition(value.keepsHistory == (mask & 24 != 0))
        }
        for m in 0 ..< 16 {
            let allowed = HolyGhostSettings.eligible(cloud: m & 1 != 0, protected: m & 2 != 0, temporary: m & 4 != 0, service: m & 8 != 0)
            precondition(allowed == (m == 1))
        }
        print("HolyGhost: 32 combinations, two accounts and 16 archive filters passed")
    }
}
