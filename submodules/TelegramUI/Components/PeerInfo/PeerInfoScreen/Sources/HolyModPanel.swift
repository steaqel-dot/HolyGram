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
            UIColor.white.withAlphaComponent(Float(i) <= depth * 40 ? 1 : 0.28).setStroke()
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
private final class VoiceBackdrop: UIView {
    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(),
              let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                UIColor(red: 0.28, green: 0.28, blue: 0.86, alpha: 1).cgColor,
                UIColor(red: 0.59, green: 0.27, blue: 0.93, alpha: 1).cgColor
              ] as CFArray, locations: nil) else { return }
        c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: bounds.width, y: bounds.height), options: [])
        for row in 0..<12 {
            let line = UIBezierPath()
            for x in stride(from: CGFloat.zero, through: bounds.width + 2, by: 2) {
                let t = x / bounds.width
                let phase = CGFloat(row) * 0.15
                let y = bounds.height - 81 + 18 * cos(t * 8 + phase) * sin(t * 5 - phase)
                let point = CGPoint(x: x, y: y)
                if x == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            UIColor.white.withAlphaComponent(0.18).setStroke()
            line.lineWidth = 0.8
            line.stroke()
        }
    }
}

// Only presented from Settings. The chat recorder keeps its own compact studio.
@available(iOS 13.0, *)
final class HolyModPanel: UIViewController {
    private let account: Int64
    private let studio: (Bool) -> UIViewController
    private let visual: (() -> Void)?
    private let privacy: () -> Void
    private let preset = UIButton(type: .system)
    private let dial = VoiceDial(frame: .zero)
    private let flags: [HolyGhostSettings] = [.hideReads, .hideOnline, .hideTyping, .keepMessages]
    private let accents: [UIColor] = [.systemPurple, .systemTeal, .systemBlue, .systemPink]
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
        let box = VoiceBackdrop()
        box.contentMode = .redraw
        box.layer.cornerRadius = 26
        box.clipsToBounds = true
        let heading = label("HolyVoice", 17)
        heading.textColor = .white
        let icon = UIImageView(image: UIImage(systemName: "waveform"))
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        preset.tintColor = .white
        preset.contentHorizontalAlignment = .left
        preset.titleLabel?.font = .systemFont(ofSize: 28, weight: .bold)
        preset.titleLabel?.numberOfLines = 2
        preset.titleLabel?.adjustsFontSizeToFitWidth = true
        preset.titleLabel?.minimumScaleFactor = 0.55
        preset.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        preset.addTarget(self, action: #selector(editVoice), for: .touchUpInside)
        preset.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        dial.addTarget(self, action: #selector(changeDepth), for: .valueChanged)
        dial.widthAnchor.constraint(equalToConstant: 102).isActive = true
        dial.heightAnchor.constraint(equalToConstant: 102).isActive = true
        let title = stack([stack([icon, heading]), preset, UIView()], vertical: true, gap: 4)
        let top = stack([title, dial])
        top.alignment = .top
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
        let edit = button("Студия", action: #selector(editVoice))
        edit.backgroundColor = .white
        edit.tintColor = UIColor(red: 0.33, green: 0.21, blue: 0.77, alpha: 1)
        embed(stack([top, stack([back, next, edit])], vertical: true, gap: 24), in: box, margin: 18)
        return box
    }

    private func tile(_ index: Int, _ name: String, _ symbol: String) -> UIView {
        let toggle = UISwitch()
        toggle.tag = index
        toggle.accessibilityLabel = name
        toggle.onTintColor = accents[index]
        toggle.addTarget(self, action: #selector(toggleFlag(_:)), for: .valueChanged)
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.contentMode = .left
        icon.tintColor = accents[index]
        let status = label("", 13, .medium)
        status.textColor = .secondaryLabel
        let box = UIView()
        box.layer.cornerRadius = 21
        let top = stack([icon, toggle])
        top.alignment = .center
        embed(stack([top, label(name, 17), status], vertical: true, gap: 5), in: box, margin: 14)
        switches.append(toggle)
        details.append(status)
        tiles.append(box)
        return box
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationController?.overrideUserInterfaceStyle = UIUserInterfaceStyle(rawValue: UserDefaults.standard.integer(forKey: themeKey)) ?? .unspecified
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Все", style: .plain, target: self, action: #selector(showAll))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        view.backgroundColor = .systemGroupedBackground
        let scroll = UIScrollView()
        embed(scroll, in: view, margin: 0)
        let theme = button("", icon: "moon.circle.fill", action: #selector(switchTheme))
        theme.accessibilityLabel = "Сменить тему HolyMod"
        theme.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let header = stack([label("HolyMod", 31), theme])
        let quick = stack([label("Быстрый доступ", 19), button("HolyGhost ›", action: #selector(ghost))])
        let first = stack([tile(0, "Прочтение", "eye.slash.fill"), tile(1, "Онлайн", "moon.fill")])
        let second = stack([tile(2, "Набор текста", "pencil"), tile(3, "Удалённые", "archivebox.fill")])
        first.distribution = .fillEqually
        second.distribution = .fillEqually
        let body = stack([header, voiceCard(), quick, first, second], vertical: true, gap: 12)
        if visual != nil {
            let gifts = button("  HolyVisual  ·  Подарки и профиль  ›", icon: "gift.fill", action: #selector(openVisual))
            gifts.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.15)
            gifts.tintColor = .label
            gifts.heightAnchor.constraint(equalToConstant: 68).isActive = true
            body.addArrangedSubview(gifts)
        }
        let lock = button("  HolyLock и HolyPrivacy  ›", icon: "lock.shield", action: #selector(openPrivacy))
        lock.backgroundColor = .secondarySystemGroupedBackground
        body.addArrangedSubview(lock)
        embed(body, in: scroll, margin: 16)
        body.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32).isActive = true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    private func refresh() {
        let model = HolyStudio.load()
        preset.setTitle(model.all.first(where: { $0.id == model.selected })?.title ?? (model.selected == "custom" ? "Мой микс" : "Без эффекта"), for: .normal)
        dial.depth = model.depth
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
        model.save()
    }

    @objc private func cycle(_ sender: UIButton) {
        var model = HolyStudio.load()
        let options = ["original"] + model.all.map { $0.id } + ["custom"]
        let index = options.firstIndex(of: model.selected) ?? 0
        model.selected = options[(index + sender.tag + options.count) % options.count]
        model.save()
        refresh()
    }

    @objc private func switchTheme() {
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
