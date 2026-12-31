import UIKit
import AccountContext
import TelegramCore

@available(iOS 13.0, *)
private final class VoiceDial: UIControl {
    private let valueLabel = UILabel()
    var depth: Float = 1 {
        didSet {
            let value = String(Int((depth * 100).rounded())) + "%"
            valueLabel.text = value + "\nСила"
            accessibilityValue = value
            setNeedsDisplay()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isAccessibilityElement = true
        accessibilityLabel = "Сила эффекта"
        accessibilityTraits = .adjustable
        valueLabel.textAlignment = .center
        valueLabel.numberOfLines = 2
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 16, weight: .bold)
        valueLabel.textColor = .white
        addSubview(valueLabel)
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        valueLabel.frame = bounds
    }

    override func draw(_ rect: CGRect) {
        let radius = min(bounds.width, bounds.height) / 2 - 2
        UIColor(red: 0.17, green: 0.14, blue: 0.31, alpha: 0.96).setFill()
        UIBezierPath(ovalIn: bounds.insetBy(dx: 12, dy: 12)).fill()
        for i in 0...40 {
            let angle = (130 + CGFloat(i) * 7) * .pi / 180
            func point(_ r: CGFloat) -> CGPoint {
                return CGPoint(x: bounds.midX + r * cos(angle), y: bounds.midY + r * sin(angle))
            }
            let path = UIBezierPath()
            path.move(to: point(radius - (i % 5 == 0 ? 11 : 7)))
            path.addLine(to: point(radius))
            path.lineWidth = 2.5
            path.lineCapStyle = .round
            UIColor.white.withAlphaComponent(depth > 0 && Float(i) <= depth * 40 ? 1 : 0.28).setStroke()
            path.stroke()
        }
    }

    private func adjust(_ next: Float) {
        depth = min(1, max(0, next))
        sendActions(for: .valueChanged)
    }

    override func accessibilityIncrement() { adjust(depth + 0.05) }
    override func accessibilityDecrement() { adjust(depth - 0.05) }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        return continueTracking(touch, with: event)
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let p = touch.location(in: self)
        let x = p.x - bounds.midX
        let y = p.y - bounds.midY
        if hypot(x, y) >= 16 {
            let degrees = atan2(x, -y) * 180 / CGFloat.pi
            if abs(degrees) <= 155 { adjust(Float(degrees + 140) / 280) }
        }
        return true
    }
}

@available(iOS 13.0, *)
private final class HolySky: UIView {
    private let landscape = UIImage(named: "HolyModSky")
    override func draw(_ rect: CGRect) {
        let base = UIColor(red: 0.10, green: 0.08, blue: 0.20, alpha: 1)
        base.setFill()
        UIRectFill(bounds)
        landscape?.draw(in: CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height * 0.82))
        let colors = [base.withAlphaComponent(0.38).cgColor, base.withAlphaComponent(0).cgColor,
                      base.withAlphaComponent(0.16).cgColor, base.cgColor]
        guard let context = UIGraphicsGetCurrentContext(), let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.32, 0.49, 0.81]
        ) else { return }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: bounds.height), options: [.drawsAfterEndLocation])
    }
}

@available(iOS 13.0, *)
private final class HolyLevel: UIView {
    var amount: Float = 0 { didSet { setNeedsDisplay() } }
    override func draw(_ rect: CGRect) {
        let step = min(4.5, bounds.width / 39)
        UIColor.white.withAlphaComponent(amount > 0 ? 0.8 : 0.4).setFill()
        for index in 0..<39 {
            let x = CGFloat(index)
            let wave = abs(sin(x * 0.42) * cos(x * 0.12))
            let height = 2 + CGFloat(amount) * wave * (bounds.height - 2)
            let bar = CGRect(x: x * step, y: bounds.midY - height / 2, width: step * 0.62, height: height)
            UIBezierPath(roundedRect: bar, cornerRadius: 1).fill()
        }
    }
}

// Only presented from Settings. The chat recorder keeps its own compact studio.
@available(iOS 13.0, *)
final class HolyModPanel: UIViewController, UIGestureRecognizerDelegate {
    private let account: Int64
    private let studio: (Bool) -> UIViewController
    private let visual: (() -> Void)?
    private let privacy: () -> Void
    private let preset = UIButton(type: .system)
    private let level = HolyLevel()
    private let quickControls = UIStackView()
    private let listKey = "HolyMod.Panel.List"
    private var useList: Bool { return UserDefaults.standard.bool(forKey: listKey) }
    private let dial = VoiceDial(frame: .zero)
    private let flags: [HolyGhostSettings] = [.hideReads, .hideOnline, .hideTyping, .keepMessages]
    private let accents: [UIColor] = [.systemIndigo, .systemGreen, .systemBlue, .systemOrange]
    private var switches: [UISwitch] = []
    private var details: [UILabel] = []
    private var tiles: [UIView] = []
    private let themeKey = "HolyMod.Panel.Style"

    init(account: Int64, privacy: @escaping () -> Void, visual: (() -> Void)?, studio: @escaping (Bool) -> UIViewController) {
        self.account = account
        self.privacy = privacy
        self.visual = visual
        self.studio = studio
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { return nil }

    private func label(_ title: String, _ size: CGFloat, _ weight: UIFont.Weight = .bold) -> UILabel {
        let result = UILabel()
        result.text = title
        result.font = .systemFont(ofSize: size, weight: weight)
        result.adjustsFontSizeToFitWidth = true
        result.minimumScaleFactor = 0.75
        return result
    }

    private func stack(_ views: [UIView], vertical: Bool = false, gap: CGFloat = 10) -> UIStackView {
        let result = UIStackView(arrangedSubviews: views)
        result.axis = vertical ? .vertical : .horizontal
        result.spacing = gap
        return result
    }

    private func button(_ text: String, icon: String? = nil, action: Selector) -> UIButton {
        let result = UIButton(type: .system)
        result.setTitle(text, for: .normal)
        result.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        result.titleLabel?.adjustsFontSizeToFitWidth = true
        if let icon { result.setImage(UIImage(systemName: icon), for: .normal) }
        result.tintColor = .systemIndigo
        result.layer.cornerRadius = 16
        result.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        result.addTarget(self, action: action, for: .touchUpInside)
        return result
    }

    private func embed(_ content: UIView, in box: UIView, margin: CGFloat) {
        box.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: box.topAnchor, constant: margin),
            content.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -margin),
            content.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: margin),
            content.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -margin)
        ])
    }

    private func voiceCard() -> UIView {
        let box = HolySky()
        box.contentMode = .redraw
        box.clipsToBounds = true
        let brand = label("HolyMod", 29)
        brand.textColor = .white
        let style = button("", icon: "paintbrush.fill", action: #selector(appearanceMenu))
        style.accessibilityLabel = "Оформление"
        let all = button("Все", action: #selector(showAll))
        let done = button("", icon: "xmark", action: #selector(close))
        done.accessibilityLabel = "Закрыть"
        for control in [style, all, done] {
            control.backgroundColor = UIColor(red: 0.12, green: 0.08, blue: 0.33, alpha: 0.54)
            control.tintColor = .white
            control.layer.cornerRadius = 22
            control.widthAnchor.constraint(equalToConstant: control === all ? 60 : 44).isActive = true
        }
        let header = stack([brand, style, all, done], gap: 6)
        let heading = label("HolyVoice", 16)
        heading.textColor = .white
        let icon = UIImageView(image: UIImage(systemName: "waveform"))
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        preset.tintColor = .white
        preset.contentHorizontalAlignment = .left
        preset.titleLabel?.font = .systemFont(ofSize: 31, weight: .bold)
        preset.titleLabel?.numberOfLines = 2
        preset.titleLabel?.adjustsFontSizeToFitWidth = true
        preset.titleLabel?.minimumScaleFactor = 0.55
        preset.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        preset.addTarget(self, action: #selector(editVoice), for: .touchUpInside)
        preset.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        dial.addTarget(self, action: #selector(changeDepth), for: .valueChanged)
        dial.widthAnchor.constraint(equalToConstant: 102).isActive = true
        dial.heightAnchor.constraint(equalToConstant: 102).isActive = true
        level.backgroundColor = .clear
        level.contentMode = .redraw
        level.heightAnchor.constraint(equalToConstant: 18).isActive = true
        let title = stack([stack([icon, heading]), preset, level], vertical: true, gap: 3)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swipeVoice(_:)))
            swipe.direction = direction
            title.addGestureRecognizer(swipe)
        }
        let top = stack([title, dial])
        top.alignment = .center
        let back = button("", icon: "chevron.left", action: #selector(cycle(_:)))
        let next = button("", icon: "chevron.right", action: #selector(cycle(_:)))
        back.tag = -1
        next.tag = 1
        back.accessibilityLabel = "Предыдущий голос"
        next.accessibilityLabel = "Следующий голос"
        for b in [back, next] {
            b.backgroundColor = UIColor.white.withAlphaComponent(0.2)
            b.tintColor = .white
            b.widthAnchor.constraint(equalToConstant: 46).isActive = true
        }
        let edit = button("  Студия", icon: "mic.fill", action: #selector(editVoice))
        edit.backgroundColor = .white
        edit.tintColor = UIColor(red: 0.33, green: 0.21, blue: 0.77, alpha: 1)
        let spacer = UIView()
        let preferred = spacer.heightAnchor.constraint(equalTo: box.widthAnchor, multiplier: 0.28)
        preferred.priority = .defaultHigh
        NSLayoutConstraint.activate([preferred, spacer.heightAnchor.constraint(greaterThanOrEqualToConstant: 84),
                                     spacer.heightAnchor.constraint(lessThanOrEqualToConstant: 138)])
        let buttons = stack([back, next, edit])
        buttons.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let contents = stack([header, spacer, top, buttons], vertical: true, gap: 0)
        contents.setCustomSpacing(10, after: top)
        embed(contents, in: box, margin: 17)
        return box
    }

    private func tile(_ index: Int, _ name: String, _ symbol: String) -> UIView {
        let toggle = UISwitch()
        toggle.tag = index
        toggle.accessibilityLabel = name
        toggle.onTintColor = accents[index]
        toggle.addTarget(self, action: #selector(toggleFlag(_:)), for: .valueChanged)
        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)))
        icon.contentMode = .left
        icon.tintColor = accents[index]
        let status = label("", 13, .medium)
        status.textColor = .secondaryLabel
        let box = UIView()
        box.layer.cornerRadius = 21
        let title = label(name, 17, .semibold)
        box.layer.cornerCurve = .continuous
        if useList {
            icon.widthAnchor.constraint(equalToConstant: 32).isActive = true
            let row = stack([icon, title, toggle])
            row.alignment = .center
            embed(row, in: box, margin: 11)
            box.layer.cornerRadius = 0
        } else {
            let top = stack([icon, toggle])
            top.alignment = .center
            embed(stack([top, title, status], vertical: true, gap: 5), in: box, margin: 13)
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapTile(_:)))
        tap.delegate = self
        box.tag = index
        box.addGestureRecognizer(tap)
        switches.append(toggle)
        details.append(status)
        tiles.append(box)
        return box
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let box = gestureRecognizer.view, switches.indices.contains(box.tag) else { return false }
        let toggle = switches[box.tag]
        return !toggle.bounds.contains(touch.location(in: toggle))
    }

    @objc private func tapTile(_ recognizer: UITapGestureRecognizer) {
        guard let index = recognizer.view?.tag, switches.indices.contains(index) else { return }
        let toggle = switches[index]
        toggle.setOn(!toggle.isOn, animated: !UIAccessibility.isReduceMotionEnabled)
        toggleFlag(toggle)
    }

    private func arrangeTiles() {
        for row in quickControls.arrangedSubviews { row.removeFromSuperview() }
        switches.removeAll()
        tiles.removeAll()
        details.removeAll()
        let read = tile(0, "Прочтение", "eye.slash.fill")
        let online = tile(1, "Онлайн", "antenna.radiowaves.left.and.right")
        let typing = tile(2, "Набор текста", "bubble.left.fill")
        let messages = tile(3, "Удалённые", "archivebox.fill")
        quickControls.spacing = useList ? 1 : 10
        if useList {
            for box in tiles { quickControls.addArrangedSubview(box) }
        } else {
            for pair in [[read, online], [typing, messages]] {
                let row = stack(pair)
                row.distribution = .fillEqually
                quickControls.addArrangedSubview(row)
            }
        }
    }

    private func giftBanner() -> UIView {
        let banner = button("", action: #selector(openVisual))
        banner.accessibilityLabel = "HolyVisual, подарки и профиль"
        banner.backgroundColor = UIColor { traits in
            if traits.userInterfaceStyle == .dark { return UIColor(red: 0.31, green: 0.17, blue: 0.33, alpha: 1) }
            return UIColor(red: 1, green: 0.86, blue: 0.89, alpha: 1)
        }
        banner.heightAnchor.constraint(equalToConstant: 88).isActive = true
        banner.layer.cornerRadius = 20
        banner.clipsToBounds = true
        let titles = stack([label("HolyVisual", 21), label("Подарки и профиль", 14, .medium)], vertical: true, gap: 3)
        titles.isUserInteractionEnabled = false
        titles.translatesAutoresizingMaskIntoConstraints = false
        banner.addSubview(titles)
        NSLayoutConstraint.activate([
            titles.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 16),
            titles.centerYAnchor.constraint(equalTo: banner.centerYAnchor),
            titles.trailingAnchor.constraint(equalTo: banner.centerXAnchor, constant: -3)
        ])
        for (asset, shift, size, angle) in [("HolyModPop", 0.65, 66.0, -0.25), ("HolyModPepe", 0.83, 82.0, 0.13)] {
            let image = UIImageView(image: UIImage(named: asset))
            image.contentMode = .scaleAspectFit
            image.translatesAutoresizingMaskIntoConstraints = false
            banner.addSubview(image)
            NSLayoutConstraint.activate([
                image.widthAnchor.constraint(equalToConstant: CGFloat(size)),
                image.heightAnchor.constraint(equalTo: image.widthAnchor),
                image.centerYAnchor.constraint(equalTo: banner.centerYAnchor),
                NSLayoutConstraint(item: image, attribute: .centerX, relatedBy: .equal, toItem: banner,
                                   attribute: .centerX, multiplier: CGFloat(shift * 2), constant: 0)
            ])
            image.transform = CGAffineTransform(rotationAngle: CGFloat(angle))
        }
        return banner
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let saved = UserDefaults.standard.integer(forKey: themeKey)
        navigationController?.overrideUserInterfaceStyle = UIUserInterfaceStyle(rawValue: saved) ?? .unspecified
        navigationItem.backBarButtonItem = UIBarButtonItem(title: "HolyMod", style: .plain, target: nil, action: nil)
        view.backgroundColor = .systemGroupedBackground
        let scroll = UIScrollView()
        scroll.delaysContentTouches = false
        embed(scroll, in: view, margin: 0)
        let quick = stack([label("HolyGhost", 22), button("Настроить ›", action: #selector(ghost))])
        quickControls.axis = .vertical
        quickControls.layer.cornerRadius = 20
        quickControls.clipsToBounds = true
        arrangeTiles()
        let body = stack([quick, quickControls], vertical: true, gap: 12)
        if visual != nil { body.addArrangedSubview(giftBanner()) }
        let protection = button("  Lock и Privacy", icon: "lock.shield", action: #selector(openPrivacy))
        let stats = button("  Stats", icon: "chart.bar.fill", action: #selector(showStats))
        let tools = button("  Tools", icon: "slider.horizontal.3", action: #selector(appearanceMenu))
        for control in [protection, stats, tools] {
            control.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            control.titleLabel?.minimumScaleFactor = 0.75
            control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let dock = stack([protection, stats, tools], gap: 0)
        let foot = UIView()
        foot.layer.cornerRadius = 19
        foot.backgroundColor = .secondarySystemGroupedBackground
        embed(dock, in: foot, margin: 6)
        body.addArrangedSubview(foot)
        let sheet = UIView()
        sheet.backgroundColor = .systemGroupedBackground
        sheet.layer.cornerRadius = 26
        sheet.layer.cornerCurve = .continuous
        sheet.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        embed(body, in: sheet, margin: 15)
        let sky = voiceCard()
        sky.translatesAutoresizingMaskIntoConstraints = false
        sheet.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(sky)
        scroll.addSubview(sheet)
        let guide = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            sky.topAnchor.constraint(equalTo: guide.topAnchor),
            sky.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            sky.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            sky.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            sheet.leadingAnchor.constraint(equalTo: sky.leadingAnchor),
            sheet.trailingAnchor.constraint(equalTo: sky.trailingAnchor),
            sheet.topAnchor.constraint(equalTo: sky.bottomAnchor, constant: -5),
            sheet.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        ])
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        refresh()
    }

    private func refresh() {
        let model = HolyStudio.load()
        preset.setTitle(model.all.first(where: { $0.id == model.selected })?.title ?? (model.selected == "custom" ? "Мой микс" : "Без эффекта"), for: .normal)
        dial.depth = model.depth
        level.amount = model.isActive ? model.depth : 0
        let settings = HolyGhostSettings.load(account)
        for (index, flag) in flags.enumerated() {
            let active = settings.contains(flag)
            switches[index].isOn = active
            tiles[index].backgroundColor = active ? accents[index].withAlphaComponent(0.16) : .secondarySystemGroupedBackground
            details[index].text = index == 3 ? (active ? "Сохранять" : "Не сохранять") : (active ? "Скрыто" : "Видно")
        }
    }

    @objc private func toggleFlag(_ sender: UISwitch) {
        var settings = HolyGhostSettings.load(account)
        let flag = flags[sender.tag]
        if sender.isOn { settings.insert(flag) } else { settings.remove(flag) }
        settings.save(account)
        refresh()
    }

    @objc private func changeDepth() {
        var model = HolyStudio.load()
        model.depth = dial.depth
        level.amount = model.isActive ? model.depth : 0
        model.save()
    }

    @objc private func swipeVoice(_ recognizer: UISwipeGestureRecognizer) {
        stepVoice(recognizer.direction == .left ? 1 : -1)
    }

    @objc private func cycle(_ sender: UIButton) { stepVoice(sender.tag) }

    private func stepVoice(_ direction: Int) {
        var model = HolyStudio.load()
        let options = ["original"] + model.all.map { $0.id } + ["custom"]
        let index = options.firstIndex(of: model.selected) ?? 0
        model.selected = options[(index + direction + options.count) % options.count]
        model.save()
        refresh()
    }

    @objc private func showStats() {
        let model = HolyStudio.load()
        let ghost = HolyGhostSettings.load(account)
        let enabled = flags.filter { ghost.contains($0) }.count
        let message = [
            "Быстрые настройки: " + String(enabled) + " из " + String(flags.count),
            "Избранные голоса: " + String(model.favorites.count),
            "Свои голоса: " + String(model.saved.count)
        ].joined(separator: "\n")
        let alert = UIAlertController(title: "HolyStats", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Готово", style: .default))
        present(alert, animated: true)
    }

    @objc private func appearanceMenu() {
        let dialog = UIAlertController(title: "Оформление HolyMod", message: nil, preferredStyle: .actionSheet)
        let dark = traitCollection.userInterfaceStyle == .dark
        dialog.addAction(UIAlertAction(title: dark ? "Светлая тема" : "Тёмная тема", style: .default) { [weak self] _ in
            self?.switchTheme()
        })
        dialog.addAction(UIAlertAction(title: useList ? "Показать карточки" : "Показать списком", style: .default) { [weak self] _ in
            guard let self else { return }
            UserDefaults.standard.set(!self.useList, forKey: self.listKey)
            self.arrangeTiles()
            self.refresh()
        })
        let preview = HolyStudio.load().preview
        dialog.addAction(UIAlertAction(title: preview ? "Отключить предпрослушивание" : "Включить предпрослушивание", style: .default) { _ in
            var model = HolyStudio.load()
            model.preview = !preview
            model.save()
        })
        dialog.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        dialog.popoverPresentationController?.sourceView = view
        dialog.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.safeAreaInsets.top, width: 1, height: 1)
        present(dialog, animated: true)
    }

    private func switchTheme() {
        let style: UIUserInterfaceStyle = traitCollection.userInterfaceStyle == .dark ? .light : .dark
        navigationController?.overrideUserInterfaceStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: themeKey)
    }

    @objc private func showAll() { navigationController?.pushViewController(studio(true), animated: true) }
    @objc private func editVoice() { navigationController?.pushViewController(studio(false), animated: true) }
    @objc private func ghost() { navigationController?.pushViewController(HolyGhostController(account: account), animated: true) }
    @objc private func openVisual() { dismiss(animated: true, completion: visual) }
    @objc private func openPrivacy() { dismiss(animated: true, completion: privacy) }
    @objc private func close() { dismiss(animated: true) }
}


@available(iOS 13.0, *)
final class HolySettingsHome: UIViewController {
    private struct Item {
        let key: String
        let title: String
        let symbol: String
        let tint: UIColor
        init(_ key: String, _ title: String, _ symbol: String, _ tint: UIColor) {
            self.key = key
            self.title = title
            self.symbol = symbol
            self.tint = tint
        }
    }

    private let account: Int64
    private let privacy: () -> Void
    private let visual: (() -> Void)?
    private let studio: (Bool) -> UIViewController
    private let items = [
        Item("ghost", "HolyGhost", "eye.slash.fill", .systemIndigo),
        Item("voice", "HolyVoice", "waveform", .systemRed),
        Item("visual", "HolyVisual", "gift.fill", .systemPink),
        Item("archive", "Удалённые", "archivebox.fill", .systemOrange),
        Item("lock", "HolyLock", "lock.fill", .systemBlue),
        Item("privacy", "HolyPrivacy", "shield.fill", .systemGreen),
        Item("stats", "HolyStats", "chart.bar.fill", .systemTeal),
        Item("tools", "HolyTools", "slider.horizontal.3", .systemGray)
    ]
    private let flags: [HolyGhostSettings] = [.hideReads, .hideOnline, .hideTyping, .keepMessages, .keepChats]
    private let scroll = UIScrollView()
    private let rows = UIStackView()
    private let hint = UILabel()
    private let edit = UIButton(type: .system)
    private var arranging = false
    private var order: [Int] = []
    private var pins: [String] = []
    private let pinsKey = "HolyMod.Home.Pinned.v1"
    private let themeKey = "HolyMod.Panel.Style"

    init(account: Int64, privacy: @escaping () -> Void, visual: (() -> Void)?, studio: @escaping (Bool) -> UIViewController) {
        self.account = account
        self.privacy = privacy
        self.visual = visual
        self.studio = studio
        super.init(nibName: nil, bundle: nil)
        for key in UserDefaults.standard.stringArray(forKey: pinsKey) ?? [] {
            if items.contains(where: { $0.key == key }) && !pins.contains(key) { pins.append(key) }
        }
        sortCards()
    }

    required init?(coder: NSCoder) { return nil }

    private func sortCards() {
        let available = items.indices.filter { items[$0].key != "visual" || visual != nil }
        order = pins.compactMap { key in available.first { items[$0].key == key } }
        order += available.filter { !pins.contains(items[$0].key) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "HolyMod"
        view.backgroundColor = .systemGroupedBackground
        let heading = UILabel()
        heading.font = .systemFont(ofSize: 34, weight: .bold)
        heading.text = title
        heading.accessibilityTraits = .header
        edit.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        edit.addTarget(self, action: #selector(editCards), for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [heading, edit])
        header.alignment = .center
        hint.font = .preferredFont(forTextStyle: .footnote)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0
        hint.text = "Отметь карточки в нужном порядке. Они встанут первыми."
        rows.axis = .vertical
        rows.distribution = .fillEqually
        rows.spacing = 12
        let content = UIStackView(arrangedSubviews: [header, hint, rows])
        content.axis = .vertical
        content.spacing = 14
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(content)
        let safe = view.safeAreaLayoutGuide
        let layout = scroll.contentLayoutGuide
        let fit = content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, constant: -28)
        fit.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            content.topAnchor.constraint(equalTo: layout.topAnchor, constant: 12),
            content.leadingAnchor.constraint(equalTo: layout.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: layout.trailingAnchor, constant: -16),
            content.bottomAnchor.constraint(equalTo: layout.bottomAnchor, constant: -16),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
            header.heightAnchor.constraint(equalToConstant: 48),
            edit.heightAnchor.constraint(equalToConstant: 44), fit
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        navigationController?.overrideUserInterfaceStyle = UIUserInterfaceStyle(rawValue: UserDefaults.standard.integer(forKey: themeKey)) ?? .unspecified
        rebuild()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    private func details(_ key: String, state: HolyGhostSettings) -> String {
        let count = flags.prefix(3).filter { state.contains($0) }.count
        switch key {
        case "ghost": return count == 3 ? "Все статусы скрыты" : (count == 0 ? "Статусы видны" : "Скрыто \(count) из 3")
        case "voice":
            let model = HolyStudio.load()
            if model.selected == "original" && HolyCallVoice.selected != "original" { return "Звонки · " + HolyCallVoice.title }
            return model.all.first(where: { $0.id == model.selected })?.title ?? (model.selected == "custom" ? "Мой микс" : "Без эффекта")
        case "visual": return "Подарки и профиль"
        case "archive":
            if state.contains(.keepMessages) { return state.contains(.keepChats) ? "Чаты и сообщения" : "Сообщения" }
            return state.contains(.keepChats) ? "Чаты" : "Не сохранять"
        case "lock": return "Защита входа"
        case "privacy": return "Личные данные"
        case "stats": return "Избранных голосов: \(HolyStudio.load().favorites.count)"
        default: return "Тема и настройки"
        }
    }

    private func card(_ index: Int, state: HolyGhostSettings) -> UIView {
        let item = items[index]
        let box = UIView()
        box.backgroundColor = .secondarySystemGroupedBackground
        box.layer.cornerRadius = 20
        box.layer.cornerCurve = .continuous
        let button = UIButton(type: .custom)
        button.tag = index
        button.addTarget(self, action: #selector(selectCard(_:)), for: .touchUpInside)
        button.accessibilityLabel = item.title
        let icon = UIImageView(image: UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .medium)))
        icon.contentMode = .center
        icon.tintColor = .white
        icon.backgroundColor = item.tint
        icon.layer.cornerRadius = 12
        icon.layer.cornerCurve = .continuous
        icon.clipsToBounds = true
        let name = UILabel()
        name.font = .systemFont(ofSize: 19, weight: .semibold)
        name.text = item.title
        let detail = UILabel()
        detail.font = .systemFont(ofSize: 14)
        detail.text = details(item.key, state: state)
        detail.textColor = .secondaryLabel
        button.accessibilityValue = detail.text
        for label in [name, detail] {
            label.minimumScaleFactor = 0.82
            label.adjustsFontSizeToFitWidth = true
            label.isAccessibilityElement = false
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let parts: [UIView] = [icon, name, detail, button]
        for part in parts {
            part.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(part)
        }
        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(greaterThanOrEqualToConstant: 130),
            button.topAnchor.constraint(equalTo: box.topAnchor), button.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            button.leadingAnchor.constraint(equalTo: box.leadingAnchor), button.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            icon.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14), icon.topAnchor.constraint(equalTo: box.topAnchor, constant: 14),
            icon.widthAnchor.constraint(equalToConstant: 42), icon.heightAnchor.constraint(equalToConstant: 42),
            name.topAnchor.constraint(greaterThanOrEqualTo: icon.bottomAnchor, constant: 8),
            name.leadingAnchor.constraint(equalTo: icon.leadingAnchor), name.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12),
            detail.leadingAnchor.constraint(equalTo: name.leadingAnchor), detail.trailingAnchor.constraint(equalTo: name.trailingAnchor),
            detail.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 3), detail.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -14)
        ])
        if arranging {
            let badge = UILabel()
            badge.textAlignment = .center
            badge.font = .systemFont(ofSize: 15, weight: .semibold)
            badge.textColor = .white
            badge.layer.cornerRadius = 13
            badge.clipsToBounds = true
            badge.layer.borderWidth = 1
            badge.layer.borderColor = UIColor.systemGray3.cgColor
            if let rank = pins.firstIndex(of: item.key) {
                badge.text = String(rank + 1)
                badge.layer.borderWidth = 0
                badge.backgroundColor = .systemBlue
                box.layer.borderWidth = 2
                box.layer.borderColor = UIColor.systemBlue.cgColor
                button.accessibilityTraits.insert(.selected)
                button.accessibilityValue = "Место \(rank + 1)"
            }
            badge.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(badge)
            NSLayoutConstraint.activate([
                badge.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
                badge.topAnchor.constraint(equalTo: box.topAnchor, constant: 14),
                badge.widthAnchor.constraint(equalToConstant: 26), badge.heightAnchor.constraint(equalToConstant: 26)
            ])
        } else if item.key == "ghost" || item.key == "archive" {
            let toggle = UISwitch()
            toggle.tag = index
            let ghost = item.key == "ghost"
            toggle.isOn = ghost ? flags.prefix(3).allSatisfy { state.contains($0) } : state.contains(.keepMessages)
            toggle.accessibilityLabel = ghost ? "Скрывать все статусы" : "Сохранять удалённые сообщения"
            toggle.addTarget(self, action: #selector(quick(_:)), for: .valueChanged)
            toggle.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(toggle)
            NSLayoutConstraint.activate([
                toggle.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12),
                toggle.centerYAnchor.constraint(equalTo: icon.centerYAnchor)
            ])
        }
        return box
    }

    private func rebuild() {
        edit.setTitle(arranging ? "Готово" : "Изменить", for: .normal)
        hint.isHidden = !arranging
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let settings = HolyGhostSettings.load(account)
        for i in stride(from: 0, to: order.count, by: 2) {
            let second = i+1 < order.count ? card(order[i+1], state: settings) : UIView()
            let row = UIStackView(arrangedSubviews: [card(order[i], state: settings), second])
            row.distribution = .fillEqually
            row.spacing = 12
            rows.addArrangedSubview(row)
        }
    }

    @objc private func editCards() {
        arranging.toggle()
        if !arranging {
            UserDefaults.standard.set(pins, forKey: pinsKey)
            sortCards()
        }
        rebuild()
        scroll.setContentOffset(.zero, animated: false)
    }

    @objc private func quick(_ sender: UISwitch) {
        var state = HolyGhostSettings.load(account)
        let selected = items[sender.tag].key == "ghost" ? Array(flags.prefix(3)) : [HolyGhostSettings.keepMessages]
        for flag in selected {
            if sender.isOn { state.insert(flag) } else { state.remove(flag) }
        }
        state.save(account)
        rebuild()
    }

    @objc private func selectCard(_ sender: UIButton) {
        let key = items[sender.tag].key
        if arranging {
            if let i = pins.firstIndex(of: key) { pins.remove(at: i) } else { pins.append(key) }
            rebuild()
        } else { open(key) }
    }
    private func open(_ key: String) {
        switch key {
        case "voice": navigationController?.pushViewController(studio(false), animated: true)
        case "ghost": navigationController?.pushViewController(HolyGhostController(account: account), animated: true)
        case "archive": navigationController?.pushViewController(HolyGhostController(account: account, archiveOnly: true), animated: true)
        case "lock", "privacy": navigationController?.dismiss(animated: true, completion: privacy)
        case "visual": navigationController?.dismiss(animated: true, completion: visual)
        case "stats", "tools":
            let screen = HolySettingsList(title: key == "stats" ? "HolyStats" : "HolyTools") { [weak self] in
                guard let self else { return [] }
                return self.detailRows(key)
            }
            navigationController?.pushViewController(screen, animated: true)
        default: break
        }
    }

    private func detailRows(_ key: String) -> [(String, [HolySettingsList.Row])] {
        typealias Row = HolySettingsList.Row
        if key == "stats" {
            let state = HolyGhostSettings.load(account)
            let model = HolyStudio.load()
            let privacyCount = flags.prefix(3).filter { state.contains($0) }.count
            let archiveCount = flags.suffix(2).filter { state.contains($0) }.count
            return [
                ("Текущий аккаунт", [
                    Row("HolyGhost", "\(privacyCount) из 3") { [weak self] in self?.open("ghost") },
                    Row("Удалённые", "\(archiveCount) из 2") { [weak self] in self?.open("archive") }
                ]),
                ("HolyVoice", [
                    Row("Избранное", String(model.favorites.count)) { [weak self] in self?.open("voice") },
                    Row("Свои голоса", String(model.saved.count)) { [weak self] in self?.open("voice") },
                    Row("Звонки", HolyCallVoice.title) { [weak self] in self?.open("voice") }
                ])
            ]
        }
        let modes: [(String, UIUserInterfaceStyle)] = [("Как в системе", .unspecified), ("Светлая", .light), ("Тёмная", .dark)]
        let theme = modes.map { name, style in
            Row(name, "", selected: navigationController?.overrideUserInterfaceStyle == style) { [weak self] in
                guard let self else { return }
                self.navigationController?.overrideUserInterfaceStyle = style
                UserDefaults.standard.set(style.rawValue, forKey: self.themeKey)
            }
        }
        return [
            ("Оформление", theme),
            ("Карточки", [
                Row("Изменить порядок", "") { [weak self] in
                    guard let self else { return }
                    self.editCards()
                    self.navigationController?.popToViewController(self, animated: true)
                },
                Row("Сбросить порядок", "") { [weak self] in
                    guard let self else { return }
                    self.pins.removeAll()
                    UserDefaults.standard.removeObject(forKey: self.pinsKey)
                    self.sortCards()
                    self.rebuild()
                    self.navigationController?.popToViewController(self, animated: true)
                }
            ]),
            ("Дополнительно", [
                Row("Все настройки", "") { [weak self] in
                    guard let self else { return }
                    self.navigationController?.pushViewController(self.studio(true), animated: true)
                },
                Row("Прежняя панель", "") { [weak self] in
                    guard let self else { return }
                    let panel = HolyModPanel(account: self.account, privacy: self.privacy, visual: self.visual, studio: self.studio)
                    self.navigationController?.present(UINavigationController(rootViewController: panel), animated: true)
                }
            ])
        ]
    }
}

@available(iOS 13.0, *)
private final class HolySettingsList: UITableViewController {
    struct Row {
        let title: String
        let detail: String
        let selected: Bool?
        let action: () -> Void
        init(_ title: String, _ detail: String, selected: Bool? = nil, action: @escaping () -> Void) {
            self.title = title
            self.detail = detail
            self.selected = selected
            self.action = action
        }
    }
    private let loadRows: () -> [(String, [Row])]
    private var sections = [(String, [Row])]()

    init(title: String, rows: @escaping () -> [(String, [Row])]) {
        loadRows = rows
        super.init(style: .insetGrouped)
        self.title = title
    }
    required init?(coder: NSCoder) { return nil }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sections = loadRows()
        tableView.reloadData()
    }
    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].1.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].0 }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let item = sections[path.section].1[path.row]
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.text = item.title
        cell.detailTextLabel?.text = item.detail
        cell.accessoryType = item.selected.map { $0 ? UITableViewCell.AccessoryType.checkmark : .none } ?? .disclosureIndicator
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        sections[path.section].1[path.row].action()
        sections = loadRows()
        tableView.reloadData()
    }
}
