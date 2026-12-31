import UIKit
import AccountContext

public func presentHolyStudio(from source: UIViewController, ghostAccount: Int64? = nil, privacy: (() -> Void)? = nil, visual: (() -> Void)? = nil) {
    guard let root = source.view.window?.rootViewController, root.presentedViewController == nil else { return }
    let studio: UIViewController
    if #available(iOS 13.0, *), let account = ghostAccount, let privacy {
        studio = HolySettingsHome(account: account, privacy: privacy, visual: visual) { all in
            HolyStudioController(ghostAccount: all ? account : nil, privacy: all ? privacy : nil, visual: all ? visual : nil)
        }
    } else {
        studio = HolyStudioController(ghostAccount: ghostAccount, privacy: privacy, visual: visual)
    }
    root.present(UINavigationController(rootViewController: studio), animated: true)
}

private final class HolySliderCell: UITableViewCell {
    private let caption = UILabel()
    private let slider = UISlider()
    private var name = ""
    var update: ((Float) -> Void)?

    init(_ name: String, value: Float, range: ClosedRange<Float>, unit: String) {
        super.init(style: .default, reuseIdentifier: nil)
        self.name = name
        self.unit = unit
        self.selectionStyle = .none
        self.caption.font = .preferredFont(forTextStyle: .body)
        self.caption.numberOfLines = 0
        self.slider.minimumValue = range.lowerBound
        self.slider.maximumValue = range.upperBound
        self.slider.value = value
        self.slider.accessibilityLabel = name
        self.slider.addTarget(self, action: #selector(self.changed), for: .valueChanged)
        let stack = UIStackView(arrangedSubviews: [self.caption, self.slider])
        stack.axis = .vertical
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.contentView.addSubview(stack)
        let guide = self.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: guide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        ])
        self.changed()
    }

    private var unit = ""
    required init?(coder: NSCoder) { fatalError() }

    @objc private func changed() {
        let scale: Float = self.unit == "×" ? 100 : 1
        let value = (self.slider.value * scale).rounded() / scale
        let label = self.unit == "×" ? String(format: "%.2f", value) : String(Int(value))
        self.caption.text = self.name + "   " + label + self.unit
        self.slider.accessibilityValue = label + self.unit
        self.update?(value)
    }
}

private final class HolyStudioController: UITableViewController {
    private enum Row {
        case option(String, String)
        case ghost(Int64)
        case calls, preview, intensity, privacy, visual, save, reset
        case knob(String, WritableKeyPath<HolyMix, Float>, ClosedRange<Float>, String)
    }

    private var model = HolyStudio.load()
    private var sections: [(String, [Row])] = []
    private let ghostAccount: Int64?
    private let visual: (() -> Void)?
    private let privacy: (() -> Void)?
    private let clip = HolyVoiceClip()
    private lazy var audition = HolyVoicePreview(clip: clip, call: false)
    private let tabs = UISegmentedControl(items: ["Голоса", "Избранное", "Конструктор"])

    init(ghostAccount: Int64?, privacy: (() -> Void)?, visual: (() -> Void)?) {
        self.ghostAccount = ghostAccount
        self.visual = visual
        self.privacy = privacy
        if #available(iOS 13.0, *) { super.init(style: .insetGrouped) }
        else { super.init(style: .grouped) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.privacy == nil ? "HolyVoice" : "HolyMod"
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.close))
        self.tabs.selectedSegmentIndex = 0
        self.tabs.addTarget(self, action: #selector(self.switchTab), for: .valueChanged)
        let header = UIView(frame: CGRect(x: 0, y: 0, width: self.view.bounds.width, height: 198))
        audition.frame = CGRect(x: 16, y: 8, width: header.bounds.width - 32, height: 136)
        audition.autoresizingMask = [.flexibleWidth]
        header.addSubview(audition)
        self.tabs.frame = CGRect(x: 16, y: 154, width: header.bounds.width - 32, height: 34)
        self.tabs.autoresizingMask = [.flexibleWidth]
        header.addSubview(self.tabs)
        self.tableView.tableHeaderView = header
        self.tableView.rowHeight = UITableView.automaticDimension
        self.tableView.estimatedRowHeight = 52
        self.refreshRows()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        audition.refresh()
        self.refreshRows()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        audition.stop()
    }

    @objc private func close() { self.dismiss(animated: true) }
    @objc private func switchTab() {
        self.refreshRows()
        self.tableView.setContentOffset(CGPoint(x: 0, y: -self.tableView.adjustedContentInset.top), animated: false)
    }

    private func refreshRows() {
        let current = self.model.all.first { $0.id == self.model.selected }?.title ?? (self.model.selected == "custom" ? "Мой микс" : "Без эффекта")
        self.sections = [(current, [.option("original", "Без эффекта"), .preview, .intensity, .calls])]
        if self.visual != nil && self.tabs.selectedSegmentIndex == 0 { self.sections.insert(("HolyVisual", [.visual]), at: 1) }
        if let account = self.ghostAccount, self.tabs.selectedSegmentIndex == 0 {
            self.sections.insert(("HolyGhost", [.ghost(account)]), at: 1)
        }
        let voices = self.model.all
        if self.tabs.selectedSegmentIndex == 2 {
            self.sections.append(("Настройка голоса", [
                .option("custom", "Мой микс"),
                .knob("Высота", \.pitch, -10...10, " полут."),
                .knob("Скорость", \.speed, 0.7...1.4, "×"),
                .knob("Бас", \.bass, -100...100, "%"),
                .knob("Эхо", \.echo, 0...100, "%"),
                .knob("Реверберация", \.room, 0...100, "%"),
                .knob("Искажение", \.drive, 0...100, "%"),
                .knob("Роботизация", \.robot, 0...100, "%"),
                .save, .reset
            ]))
        } else if self.tabs.selectedSegmentIndex == 1 {
            self.sections.append(("Избранное", voices.filter { self.model.favorites.contains($0.id) }.map { .option($0.id, $0.title) }))
        } else {
            let names = ["Реалистичные", "Мемные", "Мрачные", "Технологические", "Holygram", "Мои голоса"]
            for (group, title) in names.enumerated() {
                let matches = voices.filter { $0.group == group }
                if !matches.isEmpty {
                    self.sections.append((title, matches.map { .option($0.id, $0.title) }))
                }
            }
            if self.privacy != nil { self.sections.append(("HolyPrivacy", [.privacy])) }
        }
        self.tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { return self.sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.sections[section].1.count
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return self.sections[section].0
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "Для новых голосовых во всех аккаунтах. Предпрослушивание включается с эффектом. При 0% звучит исходный голос. Предпрослушивание оставляет обычную запись в чате до нажатия «Отправить». Для платных и одноразовых сообщений действуют правила Telegram."
        }
        if self.tabs.selectedSegmentIndex == 1 && self.sections[section].1.isEmpty {
            return "В разделе «Голоса» смахните голос влево и нажмите «В избранное»."
        }
        if self.tabs.selectedSegmentIndex == 2 {
            return "Выберите «Мой микс», чтобы применять настройки. Сохранённые копии появятся в разделе «Голоса»."
        }
        let firstVoiceGroup = self.tabs.selectedSegmentIndex == 0 ? 1 + (self.visual == nil ? 0 : 1) + (self.ghostAccount == nil ? 0 : 1) : 1
        return section == firstVoiceGroup ? "Смахните голос влево, чтобы изменить избранное. Эффекты не гарантируют анонимность." : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        switch self.sections[path.section].1[path.row] {
        case let .option(id, title):
            cell.textLabel?.text = (self.model.favorites.contains(id) ? "★  " : "") + title
            cell.accessoryType = self.model.selected == id ? .checkmark : .none
        case .calls:
            let row = UITableViewCell(style: .value1, reuseIdentifier: nil)
            row.textLabel?.text = "Голос в звонках"
            row.detailTextLabel?.text = HolyCallVoice.title
            row.accessoryType = .disclosureIndicator
            return row
        case .preview:
            cell.textLabel?.text = "Прослушать перед отправкой"
            let toggle = UISwitch()
            toggle.isOn = self.model.preview
            toggle.addTarget(self, action: #selector(self.togglePreview(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none
        case .intensity:
            let control = HolySliderCell("Интенсивность", value: 100 * self.model.depth, range: 0...100, unit: "%")
            control.update = { [weak self] value in
                self?.model.depth = value / 100
                self?.model.save()
            }
            return control
        case let .knob(title, key, range, unit):
            let factor: Float = unit == "%" ? 100 : 1
            let control = HolySliderCell(title, value: self.model.custom[keyPath: key] * factor, range: range, unit: unit)
            control.update = { [weak self] value in
                self?.model.custom[keyPath: key] = value / factor
                self?.model.save()
            }
            return control
        case .save:
            cell.textLabel?.text = "Сохранить как новый голос"
            cell.textLabel?.textColor = self.view.tintColor
        case .reset:
            cell.textLabel?.text = "Сбросить настройки микса"
            cell.textLabel?.textColor = .systemRed
        case .ghost:
            cell.textLabel?.text = "Режим призрака и удалённые сообщения"
            cell.accessoryType = .disclosureIndicator
        case .visual:
            cell.textLabel?.text = "Профиль, баланс и подарки"
            cell.accessoryType = .disclosureIndicator
        case .privacy:
            cell.textLabel?.text = "HolyLock и конфиденциальность"
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }

    @objc private func togglePreview(_ sender: UISwitch) {
        self.model.preview = sender.isOn
        self.model.save()
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        switch self.sections[path.section].1[path.row] {
        case let .option(id, _):
            self.model.selected = id
            self.model.save()
            self.refreshRows()
            audition.audition()
        case .calls:
            self.navigationController?.pushViewController(HolyCallVoiceList(clip: clip), animated: true)
        case .reset:
            self.model.resetMix()
            self.model.save()
            self.refreshRows()
        case let .ghost(account):
            self.navigationController?.pushViewController(HolyGhostController(account: account), animated: true)
        case .visual:
            self.dismiss(animated: true, completion: self.visual)
        case .privacy:
            self.dismiss(animated: true, completion: self.privacy)
        case .save:
            let alert = UIAlertController(title: "Новый голос", message: nil, preferredStyle: .alert)
            alert.addTextField { $0.placeholder = "Название" }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            alert.addAction(UIAlertAction(title: "Сохранить", style: .default) { [weak self, weak alert] _ in
                guard let owner = self else { return }
                let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                owner.model.saveAs(name.isEmpty ? "Голос №" + String(owner.model.saved.count + 1) : String(name.prefix(40)))
                owner.model.save()
                owner.tabs.selectedSegmentIndex = 0
                owner.switchTab()
            })
            self.present(alert, animated: true)
        default: break
        }
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
        guard case let .option(id, _) = self.sections[path.section].1[path.row], id != "original", id != "custom" else { return nil }
        let favorite = self.model.favorites.contains(id)
        let star = UIContextualAction(style: .normal, title: favorite ? "Убрать" : "В избранное") { [weak self] _, _, done in
            guard let owner = self else { done(false); return }
            if favorite { owner.model.favorites.remove(id) } else { owner.model.favorites.insert(id) }
            owner.model.save()
            done(true)
            owner.refreshRows()
        }
        star.backgroundColor = .systemOrange
        var actions = [star]
        if self.model.saved.contains(where: { $0.id == id }) {
            actions.append(UIContextualAction(style: .destructive, title: "Удалить") { [weak self] _, _, done in
                guard let owner = self else { done(false); return }
                owner.model.saved.removeAll { $0.id == id }
                owner.model.favorites.remove(id)
                if owner.model.selected == id { owner.model.selected = "original" }
                owner.model.save()
                done(true)
                owner.refreshRows()
            })
        }
        let result = UISwipeActionsConfiguration(actions: actions)
        result.performsFirstActionWithFullSwipe = false
        return result
    }
}

private final class HolyCallVoiceList: UITableViewController {
    private let voices = HolyCallVoice.options
    private let audition: HolyVoicePreview
    init(clip: HolyVoiceClip) {
        self.audition = HolyVoicePreview(clip: clip, call: true)
        if #available(iOS 13.0, *) { super.init(style: .insetGrouped) }
        else { super.init(style: .grouped) }
        self.title = "Голос в звонках"
    }
    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 150))
        audition.frame = header.bounds.insetBy(dx: 16, dy: 7)
        audition.autoresizingMask = [.flexibleWidth]
        header.addSubview(audition)
        tableView.tableHeaderView = header
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        audition.stop()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { return voices.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return "Личные звонки во всех аккаунтах"
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return "Эффект меняет только твой голос. Скорость речи сохраняется. Выбор действует и для следующих звонков. Эффекты не гарантируют анонимность."
    }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        let voice = voices[path.row]
        cell.textLabel?.text = voice.title
        cell.accessoryType = voice.id == HolyCallVoice.selected ? .checkmark : .none
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        HolyCallVoice.select(voices[path.row].id)
        tableView.reloadData()
        audition.audition()
    }
}
