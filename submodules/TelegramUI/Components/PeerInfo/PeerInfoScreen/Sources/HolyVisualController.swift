import UIKit
import AccountContext

final class HolyVisualController: UITableViewController {
    private let account: Int64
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
    init(account: Int64, catalog: @escaping () -> Void) {
        self.account = account
        self.catalog = catalog
        super.init(style: .grouped)
    }
    required init?(coder: NSCoder) { fatalError() }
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

        Обычные покупки Telegram используют настоящий баланс. Выбор HolyVisual создаёт только карточку. Звёзды HolyVisual списываются при создании, даже если вы не отправите черновик.

        Карточка передаётся обычным сообщением, видимым и в других клиентах. Получатель добавляет её вручную. Данные сохраняются на этом устройстве. Отключение режима не удаляет сообщения из чата.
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
                Row("Значок 👻", current.badge ? "Вкл." : "Выкл.") { [weak self] in self?.update { $0.badge.toggle() } }
            ]))
            sections.append(("Подарки", [
                field(.serial, "Номер следующего подарка", String(current.nextNumber)),
                Row("Открыть каталог", "Выберите обычный подарок и способ покупки") { [weak self] in
                    guard let self else { return }
                    self.dismiss(animated: true, completion: self.catalog)
                }
            ]))
            for (title, cards) in [("Моя витрина", current.gifts), ("Созданные карточки", current.drafts)] where !cards.isEmpty {
                sections.append((title, cards.map { card in
                    Row(card.symbol + "  #" + String(card.number), "Подарок " + String(card.gift)) { [weak self] in
                        let dialog = UIAlertController(title: card.symbol + "  #" + String(card.number), message: "Карточку можно вставить в личный чат.", preferredStyle: .alert)
                        dialog.addAction(UIAlertAction(title: "Скопировать", style: .default) { _ in UIPasteboard.general.string = card.text })
                        dialog.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
                        self?.present(dialog, animated: true)
                    }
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

func openHolyVisual(_ account: Int64, interaction: PeerInfoInteraction?) {
    guard let host = interaction?.getController()?.view.window?.rootViewController, host.presentedViewController == nil else { return }
    let panel = HolyVisualController(account: account) { [weak interaction] in interaction?.openPremiumGift() }
    host.present(UINavigationController(rootViewController: panel), animated: true)
}
