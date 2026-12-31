import TelegramCore
import UIKit

final class HolyGhostController: UITableViewController {
    private let account: Int64
    private let archiveOnly: Bool
    private var groups: [[(flag: HolyGhostSettings, title: String, detail: String)]] = [
        [
            (.hideReads, "Скрывать прочтение", "При открытии обычного чата сообщения останутся непрочитанными. После выключения открытый чат может стать прочитанным."),
            (.hideOnline, "Скрывать «в сети»", "Не сообщать о присутствии с этого устройства. Отправка сообщений и другие сеансы могут показать активность."),
            (.hideTyping, "Скрывать «печатает…»", "Также скрывает запись голоса, видеосообщений и загрузку файлов.")
        ],
        [
            (.keepMessages, "Сохранять удалённые сообщения", "При получении удаления оставлять в переписке локальную копию с пометкой «Удалено»."),
            (.keepChats, "Сохранять удалённые чаты", "Оставлять загруженную историю при удалении всей переписки собеседником. Для удаления по частям включите обе настройки.")
        ]
    ]

    init(account: Int64, archiveOnly: Bool = false) {
        self.archiveOnly = archiveOnly
        self.account = account
        if #available(iOS 13.0, *) { super.init(style: .insetGrouped) }
        else { super.init(style: .grouped) }
    }

    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        if archiveOnly { self.groups = Array(self.groups.suffix(1)) }
        self.title = archiveOnly ? "Удалённые" : "HolyGhost"
        self.tableView.rowHeight = UITableView.automaticDimension
        self.tableView.estimatedRowHeight = 92
        self.tableView.allowsSelection = false
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return self.groups.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.groups[section].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 && !archiveOnly ? "Режим призрака" : "На этом устройстве"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 && !archiveOnly {
            return "Действует для текущего аккаунта. Telegram запрещает изменение статусов и может ограничить доступ приложения. Прослушивание медиа и явные команды прочтения учитываются отдельно."
        }
        return "Только уже загруженные сообщения. Без секретных чатов, исчезающих и защищённых материалов. Медиа зависят от кэша. Выключение не стирает копии. Удалить их можно вручную в чате."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = self.groups[indexPath.section][indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = row.title
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.text = row.detail
        cell.detailTextLabel?.numberOfLines = 0
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .footnote)
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        if #available(iOS 13.0, *) { cell.detailTextLabel?.textColor = .secondaryLabel }
        let control = UISwitch()
        control.accessibilityLabel = row.title
        control.accessibilityHint = row.detail
        control.tag = row.flag.rawValue
        control.isOn = HolyGhostSettings.load(self.account).contains(row.flag)
        control.addTarget(self, action: #selector(self.changed(_:)), for: .valueChanged)
        cell.accessoryView = control
        return cell
    }

    @objc private func changed(_ sender: UISwitch) {
        var settings = HolyGhostSettings.load(self.account)
        let flag = HolyGhostSettings(rawValue: sender.tag)
        if sender.isOn { settings.insert(flag) } else { settings.remove(flag) }
        settings.save(self.account)
    }
}
