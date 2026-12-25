// swiftc submodules/AccountContext/Sources/HolyVisual.swift tests/HolyVisualTests.swift -o /tmp/hv-test && /tmp/hv-test
import Foundation

@main
struct HolyVisualTests {
    static func main() throws {
        var sender = HolyVisual()
        sender.stars = 50
        precondition(!sender.enabled)
        precondition(sender.create(7, symbol: "🎁", price: 1, personal: true) == nil)
        sender.accept()
        precondition(sender.create(7, symbol: "🎁", price: 51, personal: true) == nil)
        precondition(sender.create(7, symbol: "🎁", price: -1, personal: true) == nil)
        let card = sender.create(7, symbol: "🎁", price: 25, personal: false)!
        precondition(sender.stars == 25 && sender.gifts.isEmpty && sender.drafts.count == 1)
        let copy = HolyVisual.Card.decode(card.text)!
        precondition(copy.gift == 7 && copy.id == card.id && copy.number == 1)
        precondition(HolyVisual.Card.decode(card.text + "extra") == nil)
        precondition(HolyVisual.Card.decode(String(repeating: "0", count: 200)) == nil)
        var receiver = HolyVisual()
        precondition(!receiver.collect(copy))
        receiver.accept()
        precondition(receiver.collect(copy))
        precondition(!receiver.collect(copy))
        precondition(receiver.stars == 0 && receiver.gifts.count == 1)
        receiver.disable()
        let restored = try JSONDecoder().decode(HolyVisual.self, from: JSONEncoder().encode(receiver))
        precondition(!restored.enabled && restored.gifts.count == 1)
        sender.nextNumber = 9999999
        precondition(sender.create(9, symbol: "⭐", price: 25, personal: true) != nil)
        precondition(sender.gifts.count == 1 && sender.nextNumber == 1 && sender.stars == 0)
    }
}
