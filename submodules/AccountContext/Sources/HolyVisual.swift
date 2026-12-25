import Foundation

// Local decorations only. No Telegram wallet, payment or profile mutations.
public struct HolyVisual: Codable {
    public struct Card: Codable {
        public let id: UUID
        public let gift: Int64
        public let number: Int
        public let symbol: String
        public let created: Date

        public init(gift: Int64, number: Int, symbol: String, id: UUID = UUID()) {
            self.id = id
            self.gift = gift
            self.number = number
            self.symbol = String(symbol.prefix(1))
            self.created = Date()
        }

        public var text: String {
            return "🎁 HolyVisual · #" + String(number) + "\nHV1:" + id.uuidString + ":" + String(gift)
        }

        public static func decode(_ text: String) -> Card? {
            guard text.utf8.count < 150, text.hasPrefix("🎁 HolyVisual · #") else { return nil }
            let parts = text.components(separatedBy: "\nHV1:")
            guard parts.count == 2, let number = Int(parts[0].dropFirst("🎁 HolyVisual · #".count)), (1...9999999).contains(number) else { return nil }
            let fields = parts[1].components(separatedBy: ":")
            guard fields.count == 2, let id = UUID(uuidString: fields[0]), let gift = Int64(fields[1]), gift > 0 else { return nil }
            let result = Card(gift: gift, number: number, symbol: "🎁", id: id)
            return result.text == text ? result : nil
        }
    }

    private var agreement = 0
    private var switchedOn = false
    public static let termsVersion = 1
    public var enabled: Bool { return switchedOn && agreement == Self.termsVersion }
    public var stars: Int64 = 0
    public var gram: Int64 = 0
    public var rating = 0
    public var number = ""
    public var badge = false
    public var nextNumber = 1
    public private(set) var gifts: [Card] = []
    public private(set) var drafts: [Card] = []

    public init() {}
    public mutating func accept() { agreement = Self.termsVersion; switchedOn = true }
    public mutating func disable() { switchedOn = false }

    private static func key(_ id: Int64) -> String { return "HolyVisual.account." + String(id) }
    public static func load(_ id: Int64) -> HolyVisual {
        guard let bytes = UserDefaults.standard.data(forKey: key(id)),
              let result = try? JSONDecoder().decode(Self.self, from: bytes) else { return Self() }
        return result
    }
    public func save(_ id: Int64) {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key(id)) }
    }
    public mutating func collect(_ card: Card) -> Bool {
        guard enabled, !gifts.contains(where: { $0.id == card.id }) else { return false }
        gifts.insert(card, at: 0)
        return true
    }
    public mutating func create(_ gift: Int64, symbol: String, price: Int64, personal: Bool) -> Card? {
        guard enabled, gift > 0, price >= 0, price <= stars, (1...9999999).contains(nextNumber) else { return nil }
        let card = Card(gift: gift, number: nextNumber, symbol: symbol)
        stars -= price
        nextNumber = nextNumber == 9999999 ? 1 : nextNumber + 1
        if personal { gifts.insert(card, at: 0) } else { drafts.insert(card, at: 0) }
        return card
    }
}
