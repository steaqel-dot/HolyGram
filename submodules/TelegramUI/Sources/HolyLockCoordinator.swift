import Foundation
import UIKit
import LocalAuthentication
import SwiftSignalKit
import TelegramCore
import AccountContext
import Display
import Postbox

extension Notification.Name {
    static let holyReLock = Notification.Name("HolyLock.relock")
}

private final class HolyTable: UITableViewController {
    struct Row {
        let title: String
        let value: String
        let action: () -> Void
        init(_ title: String, _ value: String = "", _ action: @escaping () -> Void) {
            self.title = title
            self.value = value
            self.action = action
        }
    }
    var groups: [(String, [Row])] = [] { didSet { if isViewLoaded { tableView.reloadData() } } }
    override func numberOfSections(in tableView: UITableView) -> Int { return groups.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { return groups[section].1.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { return groups[section].0 }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = groups[indexPath.section].1[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = item.title
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.text = item.value
        cell.detailTextLabel?.numberOfLines = 0
        cell.accessoryType = .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        groups[indexPath.section].1[indexPath.row].action()
    }
}

final class HolyLockCoordinator: NSObject {
    private typealias Row = HolyTable.Row
    private weak var root: TelegramRootController?
    private let context: AccountContext
    private var id: Int64 { return context.account.id.int64 }
    private var settings: HolyPrivacy { return HolyPrivacy.load(id) }
    private weak var panel: HolyTable?
    private weak var alert: UIAlertController?
    private var native: (() -> Void)?
    private var session = 0
    private var background: TimeInterval?
    private var biometric: LAContext?
    private var curtain: UIView?
    private var generation = 0
    private let names = DisposableSet()
    private var titles: [Int64: String] = [:]
    private var presenter: UIViewController? {
        guard let root = root, root.isViewLoaded, let window = root.view.window else { return nil }
        return window.rootViewController
    }

    init(root: TelegramRootController, context: AccountContext) {
        self.root = root
        self.context = context
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(request(_:)), name: HolyPrivacy.request, object: nil)
        center.addObserver(self, selector: #selector(cover), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(suspend), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(capture), name: UIScreen.capturedDidChangeNotification, object: nil)
        DispatchQueue.main.async { [weak self] in self?.capture() }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        names.dispose()
        curtain?.removeFromSuperview()
    }

    @objc private func cover() {
        if settings.coverSwitcher || session != 0 || settings.rules.values.contains(where: { $0.space != 0 }) { shield() }
    }
    private func shield() {
        guard let window = root?.viewIfLoaded?.window else { return }
        let view = curtain ?? UIView(frame: window.bounds)
        view.backgroundColor = .black
        view.accessibilityViewIsModal = true
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(view)
        curtain = view
    }
    @objc private func capture() {
        if settings.coverCapture && UIScreen.main.isCaptured { shield() }
        else if UIApplication.shared.applicationState == .active {
            curtain?.removeFromSuperview()
            curtain = nil
        }
    }
    @objc private func suspend() {
        background = ProcessInfo.processInfo.systemUptime
        generation += 1
        biometric?.invalidate()
        biometric = nil
        alert?.dismiss(animated: false)
        if settings.delay == 0 { expire() }
    }
    @objc private func resume() {
        if let start = background, ProcessInfo.processInfo.systemUptime - start >= Double(settings.delay) { expire() }
        background = nil
        capture()
    }
    private func expire() {
        session = 0
        panel?.groups = []
        panel?.navigationController?.dismiss(animated: false)
        panel = nil
        NotificationCenter.default.post(name: .holyReLock, object: id)
    }

    @objc private func request(_ note: Notification) {
        guard note.object as? Int64 == id else { return }
        let peer = note.userInfo?["peer"] as? Int64
        let callback = note.userInfo?["access"] as? () -> Void
        let systemSettings = note.userInfo?["native"] as? () -> Void
        authenticate { [weak self] space in
            guard let self else { return }
            if let peer, let callback {
                let target = self.settings.rule(peer).space
                if target == space || (space == 1 && target == 3) { callback() }
                return
            }
            self.native = systemSettings
            self.present(space: space, edit: peer, management: systemSettings != nil)
        }
    }
    func open() {
        authenticate { [weak self] space in
            self?.native = nil
            self?.present(space: space, edit: nil, management: false)
        }
    }
    private func show(_ dialog: UIAlertController) {
        guard let host = (panel as UIViewController?) ?? presenter, host.presentedViewController == nil else { return }
        alert = dialog
        host.present(dialog, animated: true)
    }
    private func info(_ text: String) {
        let dialog = UIAlertController(title: "HolyLock", message: text, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "OK", style: .default))
        show(dialog)
    }

    private func authenticate(_ done: @escaping (Int) -> Void) {
        guard let host = presenter, host.presentedViewController == nil, biometric == nil else { return }
        switch HolyLockPIN.read(id) {
        case .unavailable: info("Связка ключей недоступна. Разблокируйте устройство.")
        case .absent:
            guard !settings.rules.values.contains(where: { $0.space != 0 }) else {
                info("Нет доступа к сохранённому PIN. Проверьте подпись приложения и доступ к связке ключей.")
                return
            }
            prompt(create: true, second: false, done: done)
        case let .found(record):
            if record.blocked { info("Слишком много попыток. Попробуйте позже."); return }
            prompt(create: false, second: false, done: done)
        }
    }

    private func prompt(create: Bool, second: Bool, done: @escaping (Int) -> Void) {
        let account = id
        let updating = session == 1 && panel != nil
        let stamp = generation
        let dialog = UIAlertController(title: create ? (second ? "Дополнительный PIN" : "Новый основной PIN") : "HolyLock", message: create ? "Введите 6 цифр дважды. Сохраните PIN в надёжном месте." : "Введите PIN", preferredStyle: .alert)
        for i in 0 ..< (create ? 2 : 1) {
            dialog.addTextField { field in
                field.keyboardType = .numberPad
                field.isSecureTextEntry = true
                field.placeholder = i == 0 ? "PIN" : "Повторите PIN"
            }
        }
        dialog.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        if !create && settings.biometric {
            dialog.addAction(UIAlertAction(title: "Face ID / Touch ID", style: .default) { [weak self] _ in
                let auth = LAContext()
                auth.localizedFallbackTitle = ""
                self?.biometric = auth
                auth.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Открыть HolyLock") { ok, _ in
                    DispatchQueue.main.async {
                        guard let owner = self, owner.generation == stamp else { return }
                        owner.biometric = nil
                        if ok { done(1) } else { owner.info("Не удалось подтвердить личность. Используйте PIN.") }
                    }
                }
            })
        }
        dialog.addAction(UIAlertAction(title: create ? "Сохранить" : "Открыть", style: .default) { [weak self, weak dialog] _ in
            let pin = dialog?.textFields?.first?.text ?? ""
            let valid = pin.count == 6 && pin.utf8.allSatisfy { (48...57).contains($0) } && (!create || dialog?.textFields?.last?.text == pin)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                guard let owner = self, owner.generation == stamp else { return }
                guard valid else { owner.info("Проверьте длину и совпадение PIN."); return }
                Self.pinQueue.async {
                    var result: Int?
                    switch HolyLockPIN.read(account) {
                    case .absent:
                        if create && !updating && !second && HolyLockPIN.create(pin, id: account) { result = 1 }
                    case .found(var record):
                        if create {
                            if updating && record.change(pin, second: second, id: account) { result = 1 }
                        } else { result = record.verify(pin, id: account) }
                    case .unavailable: break
                    }
                    let verified = result
                    DispatchQueue.main.async {
                        guard owner.generation == stamp else { return }
                        if let verified { done(verified) }
                        else { owner.info(create ? "Проверьте доступ к связке ключей. PIN должны отличаться." : "Неверный PIN или временная блокировка.") }
                    }
                }
            }
        })
        show(dialog)
    }
    private static let pinQueue = DispatchQueue(label: "HolyLock.PIN")

    private func present(space: Int, edit: Int64?, management: Bool) {
        guard let host = presenter, host.presentedViewController == nil else { return }
        session = space
        let table = HolyTable(style: .grouped)
        table.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        let nav = UINavigationController(rootViewController: table)
        if #available(iOS 13.0, *) { nav.isModalInPresentation = true }
        panel = table
        host.present(nav, animated: true)
        if let edit, space == 1 { editRule(edit) }
        else if management && space == 1 { options() }
        else { list() }
    }
    @objc private func close() {
        session = 0
        panel?.dismiss(animated: true)
        panel = nil
    }
    private func list() {
        guard let panel, session != 0 else { return }
        panel.title = "HolyLock"
        panel.navigationItem.leftBarButtonItem = nil
        let state = settings
        let space = session
        let ids = state.rules.compactMap { $0.value.space == space ? Int64($0.key) : nil }.sorted()
        var rows: [Row] = []
        for peer in ids {
            let rule = state.rule(peer)
            let label = rule.alias.isEmpty ? (titles[peer] ?? "Чат") : rule.alias
            rows.append(Row(rule.avatar + " " + label) { [weak self] in self?.enter(peer) })
            if titles[peer] == nil {
                titles[peer] = "Чат"
                names.add((context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id(peer)))
                    |> deliverOnMainQueue).startStrict(next: { [weak self, weak panel] result in
                        guard let owner = self else { return }
                        owner.titles[peer] = result?.compactDisplayTitle ?? "Недоступный чат"
                        if owner.session == space && panel?.title == "HolyLock" { owner.list() }
                    }))
            }
        }
        var groups = [(ids.isEmpty ? "Нет скрытых чатов" : "Переписки", rows)]
        if space == 1 {
            groups.append(("Управление", [Row("HolyPrivacy", "Для добавления удерживайте чат в списке") { [weak self] in self?.options() }]))
        }
        panel.groups = groups
    }
    private func enter(_ peer: Int64) {
        guard let root, session != 0, settings.rule(peer).space == session else { return }
        let controller = context.sharedContext.makeChatController(context: context, chatLocation: .peer(id: EnginePeer.Id(peer)), subject: nil, botStart: nil, mode: .standard(.default), params: nil)
        let stamp = generation
        panel?.dismiss(animated: true) { [weak self, weak root] in
            guard let self, stamp == self.generation else { return }
            (controller as? ChatControllerImpl)?.holyPermit = peer
            root?.pushViewController(controller, animated: true)
        }
        panel = nil
        session = 0
    }
    private var noticeNames: [String] { return ["Как в Telegram", "Скрыть имя", "Скрыть текст", "Новое сообщение"] }
    private func option(_ name: String, _ key: WritableKeyPath<HolyPrivacy, Bool>) -> Row {
        return Row(name, settings[keyPath: key] ? "Вкл." : "Выкл.") { [weak self] in
            guard let self, self.session == 1 else { return }
            var state = self.settings
            if key == \HolyPrivacy.biometric && !state.biometric && !LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) {
                self.info("Биометрия недоступна на этом устройстве.")
                return
            }
            state[keyPath: key].toggle()
            state.save(self.id)
            self.capture()
            self.options()
        }
    }
    @objc private func options() {
        guard let panel, session == 1 else { return }
        let state = settings
        panel.title = "HolyPrivacy"
        panel.navigationItem.leftBarButtonItem = UIBarButtonItem(title: "HolyLock", style: .plain, target: self, action: #selector(back))
        let access = [
            option("Face ID / Touch ID", \.biometric),
            Row("Сменить основной PIN") { [weak self] in self?.prompt(create: true, second: false) { _ in } },
            Row("Дополнительный PIN", "Отдельный список переписок") { [weak self] in self?.prompt(create: true, second: true) { _ in } },
            Row("Блокировка после сворачивания", state.delay == 0 ? "Сразу" : String(state.delay) + " сек.") { [weak self] in
                guard let self else { return }
                var next = self.settings
                next.delay = [0: 15, 15: 30, 30: 60][next.delay] ?? 0
                next.save(self.id)
                self.options()
            }
        ]
        let privacy = [
            option("Скрыть номер в настройках", \.hidePhone),
            option("Скрыть баланс Stars в настройках", \.hideStars),
            option("Скрыть список аккаунтов в настройках", \.hideAccounts),
            option("Закрывать экран в переключателе приложений", \.coverSwitcher),
            option("Закрывать экран при записи и трансляции", \.coverCapture),
            option("Скрывать фотографии в чатах до касания", \.coverPhotos),
            Row("Уведомления", noticeNames[state.notices]) { [weak self] in
                guard let self else { return }
                var next = self.settings
                next.notices = (next.notices + 1) % 4
                next.save(self.id)
                self.options()
            }
        ]
        var groups = [("Вход", access), ("На этом устройстве", privacy)]
        if let native = native {
            groups.append(("Telegram", [Row("Конфиденциальность и время посещения") { [weak self] in
                self?.session = 0
                self?.panel?.dismiss(animated: true, completion: native)
                self?.panel = nil
            }]))
        }
        var rules: [Row] = []
        for key in state.rules.keys.sorted() {
            guard let peer = Int64(key) else { continue }
            let rule = state.rule(peer)
            let title = rule.alias.isEmpty ? (titles[peer] ?? "Чат " + key) : rule.alias
            rules.append(Row(title, spaceNames[rule.space]) { [weak self] in self?.editRule(peer) })
            if titles[peer] == nil {
                titles[peer] = "Чат " + key
                names.add((context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id(peer)))
                    |> deliverOnMainQueue).startStrict(next: { [weak self] result in
                        self?.titles[peer] = result?.compactDisplayTitle ?? "Недоступный чат"
                        if self?.panel?.title == "HolyPrivacy" { self?.options() }
                    }))
            }
        }
        groups.append(("Чаты • скрытие отключает общие счётчики", rules))
        panel.groups = groups
    }
    @objc private func back() { list() }
    private var spaceNames: [String] { return ["Обычный чат", "Основное пространство", "Дополнительное пространство", "Блокировка без скрытия"] }
    private func editRule(_ peer: Int64) {
        guard session == 1, let panel else { return }
        let rule = settings.rule(peer)
        panel.title = "Настройки чата"
        panel.navigationItem.leftBarButtonItem = UIBarButtonItem(title: "HolyPrivacy", style: .plain, target: self, action: #selector(options))
        let spaces: [Row] = (0...3).map { index in
            Row((rule.space == index ? "✓  " : "") + spaceNames[index]) { [weak self] in
                guard let self else { return }
                if index == 2 {
                    guard case let .found(record) = HolyLockPIN.read(self.id), record.hasAlternate else {
                        self.info("Сначала задайте дополнительный PIN в HolyPrivacy.")
                        return
                    }
                }
                self.modify(peer) { $0.space = index }
            }
        }
        let notices = ["Общие настройки"] + noticeNames
        let local = [
            Row("Имя в списке чатов", rule.alias) { [weak self] in self?.text(peer, avatar: false) },
            Row("Аватар в списке чатов", rule.avatar.isEmpty ? "Ввести эмодзи" : rule.avatar) { [weak self] in self?.text(peer, avatar: true) },
            Row("Уведомления", rule.space == 0 ? notices[rule.notices] : "Новое сообщение") { [weak self] in
                guard rule.space == 0 else { self?.info("У защищённых чатов уведомления нейтральные."); return }
                self?.modify(peer) { $0.notices = ($0.notices + 1) % 5 }
            }
        ]
        panel.groups = [("Только на этом устройстве", spaces), ("Оформление и уведомления", local)]
    }

    private func modify(_ peer: Int64, _ body: (inout HolyChatRule) -> Void) {
        guard session == 1 else { return }
        var state = settings
        var rule = state.rule(peer)
        body(&rule)
        state.rules[String(peer)] = rule.space == 0 && rule.alias.isEmpty && rule.avatar.isEmpty && rule.notices == 0 ? nil : rule
        state.save(id)
        editRule(peer)
    }

    private func text(_ peer: Int64, avatar: Bool) {
        let dialog = UIAlertController(title: avatar ? "Эмодзи" : "Локальное имя", message: "Пустое значение вернёт оригинал.", preferredStyle: .alert)
        let rule = settings.rule(peer)
        dialog.addTextField { $0.text = avatar ? rule.avatar : rule.alias }
        dialog.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        dialog.addAction(UIAlertAction(title: "Сохранить", style: .default) { [weak self, weak dialog] _ in
            let value = dialog?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self?.modify(peer) {
                if avatar { $0.avatar = String(value.prefix(1)) } else { $0.alias = String(value.prefix(48)) }
            }
        })
        show(dialog)
    }
}
