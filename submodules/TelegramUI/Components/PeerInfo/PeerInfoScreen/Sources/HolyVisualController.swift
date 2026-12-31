import UIKit
import Display
import AccountContext
import TelegramCore
import SwiftSignalKit

final class HolyVisualController: UITableViewController {
    private let account: Int64
    private let context: AccountContext
    private let lookup = MetaDisposable()
    private weak var peerNavigation: NavigationController?
    private let catalog: () -> Void
    private var state: HolyVisual { return HolyVisual.load(account) }
    private enum Field: Int {
        case stars, gram, rating, number, serial
    }
    private struct Row {
        let name: String
        let value: String
        let action: () -> Void
        init(_ name: String, _ value: String = "", action: @escaping () -> Void) {
            self.name = name
            self.value = value
            self.action = action
        }
    }
    private var sections: [(String, [Row])] = []
    init(context: AccountContext, peerNavigation: NavigationController?, catalog: @escaping () -> Void) {
        self.context = context
        self.account = context.account.id.int64
        self.peerNavigation = peerNavigation
        self.catalog = catalog
        super.init(style: .grouped)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { self.lookup.dispose() }
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "HolyVisual"
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        self.refresh()
    }
    @objc private func close() { self.dismiss(animated: true) }

    private func terms() {
        let message = """
        Балансы Stars и Gram, номер +888, рейтинг, значок и подарки HolyVisual — оформление внутри Holygram. Они не имеют денежной стоимости, не подтверждают владение, оплату или верификацию и не меняют данные Telegram.

        Панель HolyVisual работает без оплаты. В прежнем разделе подарков сохраняется списание декоративных Stars при создании карточки. Обычные покупки Telegram используют настоящий баланс.

        Значок Major — декоративный стиль без подтверждения от Major. Снимок витрины включает до шести первых подарков и этот стиль. Снимок можно сохранить из личного чата с вашего согласия. Обновление и пересылка выполняются вручную. Ранее отправленные копии остаются у получателя.

        Передача подарка отправляет личное сообщение, видимое и в других клиентах. Подарки от взаимных контактов автоматически появляются в вашей витрине при получении или открытии чата. Подарки остальных пользователей добавляются вручную из карточки. Учитываются сообщения за последние 30 дней после включения. Подлинность оформления не проверяется. Если у получателя режим выключен, он увидит только сообщение. Отключение режима не удаляет сообщения.
        """
        let dialog = UIAlertController(title: "Условия HolyVisual", message: message, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        if !state.enabled {
            dialog.addAction(UIAlertAction(title: "Принимаю и включаю", style: .default) { [weak self] _ in
                self?.update { $0.accept() }
            })
        }
        self.present(dialog, animated: true)
    }

    private func update(_ change: (inout HolyVisual) -> Void) {
        var value = state
        change(&value)
        value.save(account)
        refresh()
    }

    private func edit(_ field: Field, title: String, current: String) {
        let limit: Int64 = field == .serial ? 9999999 : (field == .rating ? 999999 : 999999999999)
        let hint = field == .number ? "Введите 8 цифр после +888 или оставьте пустым." : "От " + (field == .serial ? "1" : "0") + " до " + String(limit)
        let dialog = UIAlertController(title: title, message: hint, preferredStyle: .alert)
        dialog.addTextField { $0.keyboardType = .numberPad; $0.text = current }
        dialog.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        dialog.addAction(UIAlertAction(title: "Сохранить", style: .default) { [weak self, weak dialog] _ in
            guard let self, let text = dialog?.textFields?.first?.text else { return }
            let digits = text.utf8.allSatisfy { (48...57).contains($0) }
            let amount = Int64(text) ?? -1
            let ok = field == .number ? (text.isEmpty || text.count == 8) : (amount >= (field == .serial ? 1 : 0) && amount <= limit)
            guard digits && ok else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.edit(field, title: "Проверьте значение", current: text) }
                return
            }
            self.update { value in
                switch field {
                case .stars: value.stars = amount
                case .gram: value.gram = amount
                case .rating: value.rating = Int(amount)
                case .number: value.number = text
                case .serial: value.nextNumber = Int(amount)
                }
            }
        })
        self.present(dialog, animated: true)
    }

    private func explain(_ text: String) {
        guard self.viewIfLoaded?.window != nil, self.presentedViewController == nil else { return }
        let alert = UIAlertController(title: "HolyVisual", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Готово", style: .cancel))
        self.present(alert, animated: true)
    }

    private func confirm(_ card: HolyVisual.Card, replacing original: HolyVisual.Card?) {
        guard state.enabled, self.viewIfLoaded?.window != nil, self.presentedViewController == nil else { return }
        let message = card.detail + "\n\nТолько оформление HolyVisual. Без покупки и списания Stars."
        let dialog = UIAlertController(title: card.caption, message: message, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        dialog.addAction(UIAlertAction(title: original == nil ? "Добавить в профиль" : "Улучшить", style: .default) { [weak self] _ in
            guard let self else { return }
            var success = false
            self.update { value in success = value.install(card, replacing: original?.id) }
            if !success {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    self?.explain("Эта модель уже добавлена, режим выключен или коллекция изменилась.")
                }
            }
        })
        self.present(dialog, animated: true)
    }

    private func requestNumber(_ hint: String, upgrading original: HolyVisual.Card? = nil) {
        guard state.enabled, self.viewIfLoaded?.window != nil, self.presentedViewController == nil else { return }
        let dialog = UIAlertController(title: "Модель по номеру", message: "Укажите серию без пробелов и номер. Например, PlushPepe и 777 или LolPop и 1.", preferredStyle: .alert)
        dialog.addTextField { field in
            field.text = hint
            field.placeholder = "Серия из ссылки t.me/nft"
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
        }
        dialog.addTextField { field in
            field.keyboardType = .numberPad
            field.placeholder = "Номер"
        }
        dialog.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        dialog.addAction(UIAlertAction(title: "Найти", style: .default) { [weak self, weak dialog] _ in
            guard let self, let fields = dialog?.textFields else { return }
            let title = (fields[0].text ?? "").replacingOccurrences(of: " ", with: "")
            let digits = fields[1].text ?? ""
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self, self.state.enabled else { return }
                guard (1...80).contains(title.utf8.count), title.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) }),
                      (1...7).contains(digits.utf8.count), digits.utf8.allSatisfy({ (48...57).contains($0) }),
                      let number = Int(digits), number > 0 else {
                    self.explain("Проверьте серию и номер от 1 до 9 999 999.")
                    return
                }
                self.loadUnique(title + "-" + String(number), original: original)
            }
        })
        self.present(dialog, animated: true)
    }

    private func loadUnique(_ slug: String, original: HolyVisual.Card?) {
        let request = self.context.engine.payments.getUniqueStarGift(slug: slug)
        self.lookup.set((request |> take(1) |> deliverOnMainQueue).start(next: { [weak self] gift in
            guard let self, self.state.enabled else { return }
            guard gift.slug.lowercased() == slug.lowercased(), original == nil || original?.gift == gift.giftId else {
                self.explain("Выберите номер из серии исходного подарка.")
                return
            }
            var model: String?
            var background: String?
            var pattern: String?
            for attribute in gift.attributes {
                switch attribute {
                case let .model(name, _, _, _): model = name
                case let .pattern(name, _, _): pattern = name
                case .originalInfo: break
                case let .backdrop(name, _, _, _, _, _, _): background = name
                }
            }
            guard let model, let background, let pattern else {
                self.explain("Нет полного описания модели. Витрина не изменилась.")
                return
            }
            let look = HolyVisual.Look(title: gift.title, slug: gift.slug, model: model, background: background, pattern: pattern)
            let symbol = original?.symbol ?? (slug.lowercased().hasPrefix("plushpepe-") ? "🐸" : slug.lowercased().hasPrefix("lolpop-") ? "🍭" : "🎁")
            let card = HolyVisual.Card(gift: gift.giftId, number: Int(gift.number), symbol: symbol, id: original?.id ?? UUID(), look: look)
            self.confirm(card, replacing: original)
        }, error: { [weak self] _ in
            self?.explain("Подарок не найден. Проверьте номер серии и подключение.")
        }))
    }

    private func chooseOrdinary() {
        self.lookup.set((context.engine.payments.cachedStarGifts() |> take(1) |> deliverOnMainQueue).start(next: { [weak self] gifts in
            guard let self, self.state.enabled, self.viewIfLoaded?.window != nil else { return }
            var rows: [(id: Int64, name: String, symbol: String)] = []
            for candidate in gifts ?? [] {
                if case let .generic(gift) = candidate {
                    var symbol = "🎁"
                    for attribute in gift.file.attributes {
                        if case let .Sticker(emoji, _, _) = attribute, !emoji.isEmpty {
                            symbol = String(emoji.prefix(1))
                            break
                        }
                    }
                    rows.append((gift.id, gift.title ?? "Подарок " + String(gift.id), symbol))
                }
            }
            guard !rows.isEmpty else {
                self.explain("Каталог пока пуст. Откройте каталог Telegram для загрузки и вернитесь сюда.")
                return
            }
            let grid = HolyGiftGrid(entries: rows) { [weak self] id, title, symbol in
                guard let self else { return }
                let card = HolyVisual.Card(gift: id, number: self.state.nextNumber, symbol: symbol, look: HolyVisual.Look(title: title))
                self.confirm(card, replacing: nil)
            }
            self.navigationController?.pushViewController(grid, animated: true)
        }))
    }

    private func selectRecipient(_ card: HolyVisual.Card) {
        guard let navigation = peerNavigation, state.hasTransferSource(card) else {
            explain("Вернитесь в профиль и откройте HolyVisual снова.")
            return
        }
        let context = self.context
        self.dismiss(animated: true) {
            HolyVisualDirect.selectRecipient(context: context, navigation: navigation, card: card)
        }
    }

    private func options(_ card: HolyVisual.Card, owned: Bool) {
        guard state.enabled else { return }
        if HolyVisualDirect.busy(account, card) { explain("Отправляем подарок…"); return }
        let dialog = UIAlertController(title: card.caption, message: card.detail + "\n\nТолько оформление HolyVisual", preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "Передать подарок", style: .default) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.selectRecipient(card) }
        })
        if owned {
            if !card.collectible {
                dialog.addAction(UIAlertAction(title: "Улучшить по номеру", style: .default) { [weak self] _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                        self?.requestNumber(card.look?.title ?? "", upgrading: card)
                    }
                })
            }
            dialog.addAction(UIAlertAction(title: "Закрепить первой", style: .default) { [weak self] _ in
                self?.update { _ = $0.pin(card.id) }
            })
            dialog.addAction(UIAlertAction(title: "В черновики", style: .default) { [weak self] _ in
                self?.update { _ = $0.moveToDrafts(card.id) }
            })
        } else {
            dialog.addAction(UIAlertAction(title: "Вернуть в коллекцию", style: .default) { [weak self] _ in
                self?.update { _ = $0.restoreDraft(card.id) }
            })
        }
        dialog.addAction(UIAlertAction(title: "Сохранить копию", style: .default) { [weak self] _ in
            guard self?.state.enabled == true else { return }
            UIPasteboard.general.string = card.text
        })
        dialog.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        self.present(dialog, animated: true)
    }

    private func refresh() {
        let current = state
        var first = [Row(current.enabled ? "Отключить HolyVisual" : "Включить HolyVisual") { [weak self] in
            if self?.state.enabled == true { self?.update { $0.disable() } } else { self?.terms() }
        }]
        first.append(Row("Условия режима") { [weak self] in self?.terms() })
        sections = [("Holygram", first)]
        if current.enabled {
            func field(_ id: Field, _ name: String, _ value: String) -> Row {
                return Row(name, value) { [weak self] in self?.edit(id, title: name, current: value) }
            }
            sections.append(("Баланс", [
                field(.stars, "⭐ Stars", String(current.stars)),
                field(.gram, "Gram", String(current.gram))
            ]))
            sections.append(("Мой профиль", [
                field(.number, "Номер +888", current.number),
                field(.rating, "Рейтинг", String(current.rating)),
                Row("Значок Major", current.major ? "Вкл." : "Выкл.") { [weak self] in
                    self?.update { $0.toggleMajor() }
                },
                Row("Значок 👻", current.badge ? "Вкл." : "Выкл.") { [weak self] in self?.update { $0.badge.toggle() } }
            ]))
            sections.append(("Панель HolyVisual · без оплаты", [
                Row("Обычные подарки", "Добавить себе из каталога Telegram") { [weak self] in self?.chooseOrdinary() },
                Row("🐸  Plush Pepe", "Найти по номеру") { [weak self] in self?.requestNumber("PlushPepe") },
                Row("🍭  Lol Pop", "Найти по номеру") { [weak self] in self?.requestNumber("LolPop") },
                Row("Другая серия", "Серия из ссылки и номер") { [weak self] in self?.requestNumber("") },
                Row("Поделиться витриной", "Скопировать снимок первых шести подарков для личного чата") { [weak self] in
                    guard let self else { return }
                    guard let text = self.state.shelfText() else {
                        self.explain("Снимок слишком большой. Скопируйте одну карточку.")
                        return
                    }
                    UIPasteboard.general.string = text
                    self.explain("Снимок скопирован. Отправьте его лично. Получатель с включённым HolyVisual сможет сохранить его, удерживая сообщение. Это не автоматическая синхронизация.")
                },
                Row("Очистить полученные витрины", "Только локальные снимки других профилей") { [weak self] in
                    let alert = UIAlertController(title: "Убрать полученные витрины?", message: "Ваши подарки и сообщения останутся.", preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
                    alert.addAction(UIAlertAction(title: "Убрать", style: .destructive) { [weak self] _ in self?.update { $0.clearShelves() } })
                    self?.present(alert, animated: true)
                }
            ]))
            sections.append(("Подарки", [
                field(.serial, "Номер следующего подарка", String(current.nextNumber)),
                Row("Открыть каталог", "Выберите обычный подарок и способ покупки") { [weak self] in
                    guard let self else { return }
                    self.dismiss(animated: true, completion: self.catalog)
                }
            ]))
            for (title, cards, owned) in [("Моя витрина", current.gifts, true), ("Созданные карточки", current.drafts, false)] where !cards.isEmpty {
                sections.append((title, cards.map { card in
                    Row(card.caption, card.detail) { [weak self] in self?.options(card, owned: owned) }
                }))
            }
        }
        sections.append(("", [Row("Сбросить всё") { [weak self] in
            let dialog = UIAlertController(title: "Сбросить HolyVisual?", message: "Баланс, настройки и коллекция этого аккаунта на устройстве будут удалены.", preferredStyle: .alert)
            dialog.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            dialog.addAction(UIAlertAction(title: "Сбросить", style: .destructive) { [weak self] _ in self?.update { $0 = HolyVisual() } })
            self?.present(dialog, animated: true)
        }]))
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { return sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { return sections[section].1.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { return sections[section].0 }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let row = sections[path.section].1[path.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = row.name
        if row.name == "Значок Major" { cell.imageView?.image = holyMajorIcon() }
        cell.detailTextLabel?.text = row.value
        cell.detailTextLabel?.numberOfLines = 0
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        sections[path.section].1[path.row].action()
    }
}

func openHolyVisual(_ context: AccountContext, interaction: PeerInfoInteraction?) {
    guard let host = interaction?.getController()?.view.window?.rootViewController, host.presentedViewController == nil else { return }
    let panel = HolyVisualController(context: context, peerNavigation: interaction?.getController()?.navigationController as? NavigationController) { [weak interaction] in interaction?.openPremiumGift() }
    host.present(UINavigationController(rootViewController: panel), animated: true)
}

private final class HolyGiftGrid: UICollectionViewController, UICollectionViewDelegateFlowLayout {
    typealias Entry = (id: Int64, name: String, symbol: String)
    private let entries: [Entry]
    private let choose: (Int64, String, String) -> Void

    init(entries: [Entry], choose: @escaping (Int64, String, String) -> Void) {
        self.entries = entries
        self.choose = choose
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 10
        layout.minimumInteritemSpacing = 10
        layout.sectionInset = UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        super.init(collectionViewLayout: layout)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "Обычные подарки"
        self.collectionView.backgroundColor = UIColor(white: 0.94, alpha: 1)
        self.collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "gift")
    }
    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return entries.count
    }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        return CGSize(width: max(64, floor((collectionView.bounds.width - 48) / 3)), height: 118)
    }
    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "gift", for: indexPath)
        let item = entries[indexPath.item]
        cell.contentView.subviews.forEach { $0.removeFromSuperview() }
        cell.contentView.backgroundColor = .white
        cell.contentView.layer.cornerRadius = 15
        let symbol = UILabel(frame: CGRect(x: 0, y: 6, width: cell.bounds.width, height: 64))
        symbol.font = .systemFont(ofSize: 42)
        symbol.textAlignment = .center
        symbol.text = item.symbol
        cell.contentView.addSubview(symbol)
        let label = UILabel(frame: CGRect(x: 4, y: 68, width: cell.bounds.width - 8, height: 44))
        label.textAlignment = .center
        label.numberOfLines = 2
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .black
        label.text = item.name
        cell.contentView.addSubview(label)
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = item.name
        cell.accessibilityTraits = .button
        return cell
    }
    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let item = entries[indexPath.item]
        let action = choose
        self.navigationController?.popViewController(animated: false)
        DispatchQueue.main.async { action(item.id, item.name, item.symbol) }
    }
}
