import Foundation

// Local decorations only. No Telegram wallet, payment or profile mutations.
public struct HolyVisual: Codable {
    // Versioned, decorative metadata only. Never a Telegram or TON capability.
    public struct Look: Codable {
        public let title: String
        public let slug: String?
        public let model: String?
        public let background: String?
        public let pattern: String?

        public init(title: String, slug: String? = nil, model: String? = nil, background: String? = nil, pattern: String? = nil) {
            self.title = title
            self.slug = slug
            self.model = model
            self.background = background
            self.pattern = pattern
        }

        fileprivate func valid(_ number: Int) -> Bool {
            let parts = [model, background, pattern].compactMap { $0 }
            guard ([title] + parts).allSatisfy({ HolyVisual.safe($0, maxBytes: 96) }) else { return false }
            guard let slug else { return parts.isEmpty }
            guard parts.count == 3, slug.utf8.count <= 90 else { return false }
            let components = slug.split(separator: "-", omittingEmptySubsequences: false)
            return components.count == 2 && !components[0].isEmpty && components[1] == Substring(String(number)) && components[0].utf8.allSatisfy {
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
            }
        }
    }

    private static func safe(_ value: String, maxBytes: Int) -> Bool {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, value.utf8.count <= maxBytes else { return false }
        return !value.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ||
            (0x202a...0x202e).contains($0.value) || (0x2066...0x2069).contains($0.value)
        }
    }

    public struct Card: Codable {
        public let id: UUID
        public let gift: Int64
        public let number: Int
        public let symbol: String
        public let created: Date
        public let look: Look?
        public var collectible: Bool { look?.slug != nil }
        public var caption: String {
            if let look {
                return symbol + " " + look.title + (collectible ? " #" + String(number) : "")
            }
            return symbol + " #" + String(number)
        }
        public var detail: String {
            if let look {
                return collectible ? [look.model, look.background, look.pattern].compactMap { $0 }.joined(separator: " · ") : "Обычный подарок"
            }
            return "Подарок " + String(gift)
        }
        fileprivate var valid: Bool {
            return gift > 0 && (1...9999999).contains(number) && symbol.count == 1 &&
                HolyVisual.safe(symbol, maxBytes: 32) && (look?.valid(number) ?? true)
        }

        public init(gift: Int64, number: Int, symbol: String, id: UUID = UUID(), look: Look? = nil) {
            self.id = id
            self.gift = gift
            self.number = number
            self.symbol = String(symbol.prefix(1))
            self.created = Date()
            self.look = look
        }

        public var text: String {
            if look != nil, valid, let data = try? JSONEncoder().encode(self) {
                return "🎁 HolyVisual · копия\nHGC2:" + data.base64EncodedString()
            }
            return "🎁 HolyVisual · #" + String(number) + "\nHV1:" + id.uuidString + ":" + String(gift)
        }

        public static func decode(_ text: String) -> Card? {
            let prefix = "🎁 HolyVisual · копия\nHGC2:"
            if text.hasPrefix(prefix) {
                guard text.utf8.count <= 1900, let data = Data(base64Encoded: String(text.dropFirst(prefix.count))),
                      let card = try? JSONDecoder().decode(Card.self, from: data), card.look != nil, card.valid else { return nil }
                return card
            }
            guard text.utf8.count < 150, text.hasPrefix("🎁 HolyVisual · #") else { return nil }
            let parts = text.components(separatedBy: "\nHV1:")
            guard parts.count == 2, let number = Int(parts[0].dropFirst("🎁 HolyVisual · #".count)), (1...9999999).contains(number) else { return nil }
            let fields = parts[1].components(separatedBy: ":")
            guard fields.count == 2, let id = UUID(uuidString: fields[0]), let gift = Int64(fields[1]), gift > 0 else { return nil }
            let result = Card(gift: gift, number: number, symbol: "🎁", id: id)
            return result.text == text ? result : nil
        }
    }

    // Only ordinary, readable chat text is sent. No clipboard or encoded card payload.
    public static let giftGreeting = "🎁 Подарок HolyVisual"
    public static func transferText(_ card: Card) -> String? {
        guard card.valid else { return nil }
        let title = card.look?.title ?? "Подарок"
        var lines = [giftGreeting, card.symbol + " " + title]
        if let look = card.look, let slug = look.slug, let model = look.model,
           let background = look.background, let pattern = look.pattern {
            lines += ["Модель · " + model, "Фон · " + background, "Узор · " + pattern,
                      "Серия " + String(card.gift) + " · " + slug]
        } else {
            lines.append("Серия " + String(card.gift) + " · №" + String(card.number))
        }
        return lines.joined(separator: "\n")
    }

    public static func readTransfer(_ text: String) -> Card? {
        guard text.hasPrefix(giftGreeting + "\n"), text.utf8.count <= 900 else { return nil }
        let lines = text.components(separatedBy: "\n")
        guard lines.count == 3 || lines.count == 6, let last = lines.last,
              let symbol = lines[1].first, last.hasPrefix("Серия ") else { return nil }
        let title = String(lines[1].dropFirst(2))
        let fields = String(last.dropFirst("Серия ".count)).components(separatedBy: " · ")
        guard fields.count == 2, let gift = Int64(fields[0]) else { return nil }
        let card: Card
        if lines.count == 6 {
            let slug = fields[1]
            guard let n = slug.split(separator: "-").last, let number = Int(n) else { return nil }
            let look = Look(title: title, slug: slug,
                            model: String(lines[2].dropFirst("Модель · ".count)),
                            background: String(lines[3].dropFirst("Фон · ".count)),
                            pattern: String(lines[4].dropFirst("Узор · ".count)))
            card = Card(gift: gift, number: number, symbol: String(symbol), look: look)
        } else {
            guard let number = Int(fields[1].dropFirst()) else { return nil }
            card = Card(gift: gift, number: number, symbol: String(symbol), look: Look(title: title))
        }
        guard transferText(card) == text else { return nil }
        return card
    }

    // Delivery deduplication survives restarts and gifting a received item onward.
    private var receivedMessages: [String: Int32]?
    // Stable local link from one chat event to the exact copy installed in this account.
    private var receivedCardIds: [String: UUID]?
    public func canClaim(peer: Int64, message: Int32, timestamp: Int32) -> Bool {
        let now = Int32(Date().timeIntervalSince1970)
        guard enabled, let since = receivingSince, timestamp >= since, timestamp >= now - Self.transferLifetime,
              timestamp <= now + 120, peer > 0, message > 0 else { return false }
        return receivedMessages?[String(peer) + "/" + String(message)] == nil
    }

    public func ownedGift(peer: Int64, message: Int32) -> Card? {
        guard enabled, let uuid = receivedCardIds?[String(peer) + "/" + String(message)] else { return nil }
        return gifts.first(where: { $0.id == uuid })
    }

    public func visibleTransfer(_ text: String, timestamp: Int32) -> Card? {
        guard enabled, let since = receivingSince, timestamp >= since else { return nil }
        return Self.readTransfer(text)
    }

    private var receivingSince: Int32?
    public var acceptsTransfers: Bool { enabled && receivingSince != nil }
    private static let transferLifetime: Int32 = 30 * 24 * 60 * 60
    @discardableResult public mutating func receiveTransfer(_ text: String, from peer: Int64,
            message: Int32, timestamp: Int32, now: Int32 = Int32(Date().timeIntervalSince1970)) -> Bool {
        guard enabled, let since = receivingSince, peer > 0, message > 0,
              timestamp >= since, timestamp <= now + 120,
              timestamp >= now - Self.transferLifetime else { return false }
        let key = String(peer) + "/" + String(message)
        guard receivedMessages?[key] == nil, let card = Self.readTransfer(text) else { return false }
        var seen = receivedMessages ?? [:]
        if seen.count >= 512 { seen = seen.filter { $0.value >= now - Self.transferLifetime } }
        guard seen.count < 512 else { return false }
        seen[key] = timestamp
        receivedMessages = seen
        // Consume duplicates as well, so a replay cannot re-create a gift after it leaves.
        var links = (receivedCardIds ?? [:]).filter { seen[$0.key] != nil }
        if collect(card) { links[key] = card.id }
        receivedCardIds = links
        return true
    }

    public func hasTransferSource(_ card: Card) -> Bool {
        guard enabled, let expected = Self.transferText(card) else { return false }
        return (gifts + drafts).contains { $0.id == card.id && Self.transferText($0) == expected }
    }

    @discardableResult public mutating func finishTransfer(_ card: Card) -> Bool {
        // A successful send may finish after the user has closed the settings panel.
        guard let expected = Self.transferText(card) else { return false }
        if let i = gifts.firstIndex(where: { $0.id == card.id && Self.transferText($0) == expected }) {
            gifts.remove(at: i)
            return true
        }
        if let i = drafts.firstIndex(where: { $0.id == card.id && Self.transferText($0) == expected }) {
            drafts.remove(at: i)
            return true
        }
        return false
    }

    public struct Shelf: Codable {
        public let major: Bool
        public let cards: [Card]
        private static let prefix = "🎁 HolyVisual · витрина\nHVS2:"

        fileprivate static func encode(major: Bool, cards: [Card]) -> String? {
            guard cards.count <= 6, cards.allSatisfy({ $0.valid }),
                  let data = try? JSONEncoder().encode(Shelf(major: major, cards: cards)) else { return nil }
            let text = prefix + data.base64EncodedString()
            return text.utf8.count <= 3840 ? text : nil
        }

        public static func decode(_ text: String) -> Shelf? {
            guard text.utf8.count <= 3840, text.hasPrefix(prefix),
                  let data = Data(base64Encoded: String(text.dropFirst(prefix.count))),
                  let shelf = try? JSONDecoder().decode(Shelf.self, from: data),
                  shelf.cards.count <= 6, Set(shelf.cards.map { $0.id }).count == shelf.cards.count,
                  shelf.cards.allSatisfy({ $0.valid }) else { return nil }
            return shelf
        }
    }

    // Optional fields preserve existing stores, cards and pending drafts.
    private var savedShelves: [String: String]?
    private var majorDecoration: Bool?
    public var major: Bool { enabled && majorDecoration == true }
    public mutating func toggleMajor() {
        guard enabled else { return }
        majorDecoration = !major
    }
    public func shelfText() -> String? {
        guard enabled else { return nil }
        return Shelf.encode(major: major, cards: Array(gifts.prefix(6)))
    }
    public func shelf(peer: Int64) -> Shelf? {
        guard enabled, let text = savedShelves?[String(peer)] else { return nil }
        return Shelf.decode(text)
    }
    @discardableResult public mutating func rememberShelf(_ text: String, from peer: Int64) -> Bool {
        guard enabled, peer > 0, Shelf.decode(text) != nil else { return false }
        var records = savedShelves ?? [:]
        let key = String(peer)
        guard records[key] != nil || records.count < 64 else { return false }
        records[key] = text
        savedShelves = records
        return true
    }
    public mutating func clearShelves() { savedShelves = nil }
    @discardableResult public mutating func install(_ card: Card, replacing id: UUID? = nil) -> Bool {
        guard enabled, card.valid else { return false }
        if let id {
            guard card.id == id, card.collectible,
                  let index = gifts.firstIndex(where: { $0.id == id && $0.gift == card.gift && !$0.collectible }),
                  !gifts.contains(where: { $0.id != id && $0.look?.slug?.lowercased() == card.look?.slug?.lowercased() }) else { return false }
            gifts[index] = card
            return true
        }
        return collect(card)
    }
    @discardableResult public mutating func pin(_ id: UUID) -> Bool {
        guard enabled, let index = gifts.firstIndex(where: { $0.id == id }) else { return false }
        let first = gifts.remove(at: index)
        gifts.insert(first, at: 0)
        return true
    }
    @discardableResult public mutating func moveToDrafts(_ id: UUID) -> Bool {
        guard enabled, let index = gifts.firstIndex(where: { $0.id == id }), !drafts.contains(where: { $0.id == id }) else { return false }
        let card = gifts.remove(at: index)
        drafts.insert(card, at: 0)
        return true
    }
    public mutating func restoreDraft(_ id: UUID) -> Bool {
        guard enabled, let index = drafts.firstIndex(where: { $0.id == id }) else { return false }
        let card = drafts[index]
        guard collect(card) else { return false }
        drafts.remove(at: index)
        return true
    }
    private var agreement = 0
    private var switchedOn = false
    public static let termsVersion = 3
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
    public mutating func accept() {
        if !enabled { receivingSince = Int32(Date().timeIntervalSince1970) }
        agreement = Self.termsVersion
        switchedOn = true
    }
    public mutating func disable() { switchedOn = false; clearShelves() }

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
        guard enabled, card.valid, !gifts.contains(where: { $0.id == card.id }) else { return false }
        if let slug = card.look?.slug, gifts.contains(where: { $0.look?.slug?.lowercased() == slug.lowercased() }) { return false }
        gifts.insert(card, at: 0)
        return true
    }
    // An isolated, atomic debit of the decorative balance. Never touches a payment API.
    public mutating func reserveListing(_ card: Card, price: Int64, personal: Bool) -> Bool {
        guard enabled, card.collectible, card.valid, price > 0, price <= stars,
              !(gifts + drafts).contains(where: {
                  $0.id == card.id || $0.look?.slug?.lowercased() == card.look?.slug?.lowercased()
              }) else { return false }
        if personal { gifts.insert(card, at: 0) } else { drafts.insert(card, at: 0) }
        stars -= price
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
