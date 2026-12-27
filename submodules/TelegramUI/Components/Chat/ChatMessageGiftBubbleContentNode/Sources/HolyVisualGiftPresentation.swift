import Foundation
import UIKit
import Display
import ComponentFlow
import TelegramPresentationData
import LocalizedPeerData
import SwiftSignalKit
import TelegramCore
import AccountContext
import ChatControllerInteraction
import ChatMessageBubbleContentNode
import GiftItemComponent

// One lookup per visible node. A later layout only consumes a snapshot from
// the same account and the same message. Never accept an arbitrary media URL.
final class HolyVisualGiftArtwork {
    struct Key: Equatable {
        let account: Int64
        let message: EngineMessage.Id
        let text: String

        init(_ item: ChatMessageBubbleContentItem) {
            self.account = item.context.account.id.int64
            self.message = item.message.id
            self.text = item.message.text
        }
    }

    struct Snapshot {
        let key: Key
        let gift: StarGift
    }

    private let request = MetaDisposable()
    private var key: Key?
    private var attempted = false
    private(set) var snapshot: Snapshot?
    weak var presented: HolyVisualGiftDetails?

    deinit { self.request.dispose() }

    func update(item: ChatMessageBubbleContentItem, card: HolyVisual.Card?, visible: Bool) {
        let nextKey = card == nil ? nil : Key(item)
        if key != nextKey {
            request.set(nil)
            key = nextKey
            attempted = false
            snapshot = nil
            presented = nil
        }
        guard let card, let nextKey, visible, !attempted else { return }
        attempted = true
        let interaction = item.controllerInteraction
        let apply: (StarGift) -> Void = { [weak self] gift in
            guard let self, self.key == nextKey, HolyVisual.load(nextKey.account).enabled else { return }
            self.snapshot = Snapshot(key: nextKey, gift: gift)
            self.presented?.show(gift)
            let _ = interaction.requestMessageUpdate(nextKey.message, false, nil)
        }
        if let look = card.look, let slug = look.slug {
            request.set((item.context.engine.payments.getUniqueStarGift(slug: slug)
            |> take(1) |> deliverOnMainQueue).start(next: { gift in
                guard gift.giftId == card.gift, Int(gift.number) == card.number,
                      gift.slug.lowercased() == slug.lowercased(), gift.title == look.title else { return }
                // Resolve artwork by series/serial and verify all three advertised attributes.
                var model: String?
                var backdrop: String?
                var pattern: String?
                for attribute in gift.attributes {
                    switch attribute {
                    case let .model(name, _, _, _): model = name
                    case let .backdrop(name, _, _, _, _, _, _): backdrop = name
                    case let .pattern(name, _, _): pattern = name
                    case .originalInfo: break
                    }
                }
                guard model == look.model, backdrop == look.background, pattern == look.pattern else { return }
                apply(.unique(gift))
            }))
        } else {
            request.set((item.context.engine.payments.cachedStarGifts()
            |> take(1) |> deliverOnMainQueue).start(next: { gifts in
                for gift in gifts ?? [] {
                    if case let .generic(value) = gift, value.id == card.gift {
                        apply(gift)
                        break
                    }
                }
            }))
        }
    }
}

// The same artwork as the in-chat gift, but no marketplace, owner, wallet,
// refund or withdrawal actions. A chat item is purely a HolyVisual decoration.
final class HolyVisualGiftDetails: UIViewController {
    private let item: ChatMessageBubbleContentItem
    private let card: HolyVisual.Card
    private let artwork = ComponentView<Empty>()
    private let artBox = UIView()
    private let emoji = UILabel()
    private let transferButton = UIButton(type: .system)
    private var gift: StarGift?

    init(item: ChatMessageBubbleContentItem, card: HolyVisual.Card, gift: StarGift?) {
        self.item = item
        self.card = card
        self.gift = gift
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .pageSheet
        if #available(iOS 15.0, *) {
            self.sheetPresentationController?.detents = [.large()]
            self.sheetPresentationController?.prefersGrabberVisible = true
            self.sheetPresentationController?.preferredCornerRadius = 24
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor) -> UILabel {
        let result = UILabel()
        result.textAlignment = .center
        result.textColor = color
        result.text = text
        result.numberOfLines = 0
        result.adjustsFontForContentSizeCategory = true
        result.font = UIFontMetrics.default.scaledFont(for: UIFont.systemFont(ofSize: size, weight: weight))
        return result
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = item.presentationData.theme.theme.list
        view.backgroundColor = theme.blocksBackgroundColor
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -18),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -36)
        ])
        let heading = label("HolyVisual", size: 17, weight: .semibold, color: theme.itemPrimaryTextColor)
        let close = UIButton(type: .system)
        close.setTitle("Готово", for: .normal)
        close.setTitleColor(theme.itemAccentColor, for: .normal)
        close.addTarget(self, action: #selector(done), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        let header = UIView()
        header.addSubview(heading)
        header.addSubview(close)
        heading.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heading.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            heading.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            close.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            close.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            close.heightAnchor.constraint(equalToConstant: 44),
            header.heightAnchor.constraint(equalToConstant: 44)
        ])
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(artBox)
        artBox.heightAnchor.constraint(equalToConstant: 174).isActive = true
        emoji.textAlignment = .center
        emoji.font = .systemFont(ofSize: 94)
        emoji.text = card.symbol
        artBox.addSubview(emoji)
        let name = (card.look?.title ?? "Подарок") + (card.collectible ? " #" + String(card.number) : "")
        stack.addArrangedSubview(label(name, size: 24, weight: .bold, color: theme.itemPrimaryTextColor))
        let incoming = item.message.flags.contains(.Incoming)
        let peer = item.message.peers[item.message.id.peerId].map { EnginePeer($0).compactDisplayTitle } ?? ""
        let date = DateFormatter.localizedString(from: Date(timeIntervalSince1970: TimeInterval(item.message.timestamp)), dateStyle: .medium, timeStyle: .short)
        stack.addArrangedSubview(label((incoming ? "От " : "Для ") + peer + " · " + date, size: 14, weight: .regular, color: theme.itemSecondaryTextColor))
        if let look = card.look, let model = look.model, let backdrop = look.background, let pattern = look.pattern {
            let rows = UIStackView()
            rows.axis = .vertical
            rows.spacing = 1
            rows.backgroundColor = theme.itemBlocksBackgroundColor
            rows.layer.cornerRadius = 16
            rows.clipsToBounds = true
            for (name, value) in [("Модель", model), ("Фон", backdrop), ("Символ", pattern)] {
                let keyLabel = label(name, size: 15, weight: .regular, color: theme.itemSecondaryTextColor)
                let valueLabel = label(value, size: 15, weight: .medium, color: theme.itemPrimaryTextColor)
                keyLabel.textAlignment = .left
                valueLabel.textAlignment = .right
                keyLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
                let row = UIStackView(arrangedSubviews: [keyLabel, valueLabel])
                row.spacing = 14
                row.isLayoutMarginsRelativeArrangement = true
                row.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
                rows.addArrangedSubview(row)
            }
            stack.addArrangedSubview(rows)
        }
        stack.addArrangedSubview(label("Оформление HolyVisual. Права на NFT и баланс Telegram не меняются.", size: 14, weight: .regular, color: theme.itemSecondaryTextColor))
        transferButton.setTitle("Передать подарок", for: .normal)
        transferButton.backgroundColor = theme.itemCheckColors.fillColor
        transferButton.setTitleColor(theme.itemCheckColors.foregroundColor, for: .normal)
        transferButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        transferButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
        transferButton.layer.cornerRadius = 14
        transferButton.addTarget(self, action: #selector(transfer), for: .touchUpInside)
        stack.addArrangedSubview(transferButton)
        updateOwnership()
        NotificationCenter.default.addObserver(self, selector: #selector(updateOwnership), name: UserDefaults.didChangeNotification, object: nil)
        if let gift = self.gift { self.show(gift) }
    }

    private func ownedCard() -> HolyVisual.Card? {
        guard item.message.flags.contains(.Incoming),
              let result = HolyVisual.load(item.context.account.id.int64).ownedGift(
                peer: item.message.id.peerId.toInt64(), message: item.message.id.id),
              HolyVisual.transferText(result) == item.message.text else { return nil }
        return result
    }

    @objc private func updateOwnership() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.updateOwnership() }
            return
        }
        let owned = ownedCard() != nil
        let message = item.message
        let claim = message.flags.contains(.Incoming) && HolyVisual.load(item.context.account.id.int64).canClaim(
            peer: message.id.peerId.toInt64(), message: message.id.id, timestamp: message.timestamp)
        transferButton.setTitle(owned ? "Передать подарок" : "Добавить в HolyVisual", for: .normal)
        transferButton.isHidden = owned ? item.controllerInteraction.navigationController() == nil : !claim
    }

    @objc private func done() { dismiss(animated: true) }

    @objc private func transfer() {
        if ownedCard() == nil {
            let message = item.message
            let id = item.context.account.id.int64
            var state = HolyVisual.load(id)
            guard message.flags.contains(.Incoming),
                  HolyVisualDirect.chatCard(account: item.context.account, message: message) != nil,
                  state.receiveTransfer(message.text, from: message.id.peerId.toInt64(), message: message.id.id, timestamp: message.timestamp) else {
                updateOwnership()
                return
            }
            state.save(id)
            updateOwnership()
            return
        }
        guard let card = ownedCard(), let navigation = item.controllerInteraction.navigationController() else { return }
        let context = item.context
        dismiss(animated: true) {
            HolyVisualDirect.selectRecipient(context: context, navigation: navigation, card: card)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        emoji.frame = artBox.bounds
        artwork.view?.center = CGPoint(x: artBox.bounds.midX, y: artBox.bounds.midY)
    }

    func show(_ gift: StarGift) {
        self.gift = gift
        guard isViewLoaded else { return }
        let subject: GiftItemComponent.Subject
        switch gift {
        case let .unique(value): subject = .uniqueGift(gift: value, price: nil)
        case let .generic(value): subject = .starGift(gift: value, price: "")
        }
        let size = CGSize(width: 174, height: 174)
        let _ = artwork.update(transition: .immediate, component: AnyComponent(GiftItemComponent(
            context: item.context, theme: item.presentationData.theme.theme, strings: item.presentationData.strings,
            subject: subject, mode: .thumbnail, allowAnimations: !UIAccessibility.isReduceMotionEnabled
        )), environment: {}, containerSize: size)
        if let icon = artwork.view {
            emoji.isHidden = true
            icon.bounds = CGRect(origin: .zero, size: size)
            if icon.superview == nil { artBox.addSubview(icon) }
            icon.isUserInteractionEnabled = false
            view.setNeedsLayout()
        }
    }
}
