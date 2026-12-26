import UIKit

@main
final class CheckApp: UIResponder, UIApplicationDelegate {}

@objc(CheckScene)
final class CheckScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = CheckScreen()
        self.window = window
        window.makeKeyAndVisible()
    }
}

final class CheckScreen: UIViewController {
    private let symbol = UIImageView()
    private let titleLabel = UILabel()
    private let body = UILabel()
    private let code = UIButton(type: .system)
    private let note = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        let panel = UIStackView(arrangedSubviews: [symbol, titleLabel, body, code, note])
        panel.axis = .vertical
        panel.alignment = .fill
        panel.spacing = 18
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        let guide = view.safeAreaLayoutGuide
        let width = panel.widthAnchor.constraint(equalTo: guide.widthAnchor, constant: -48)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
            width, panel.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            symbol.heightAnchor.constraint(equalToConstant: 50),
            code.heightAnchor.constraint(equalToConstant: 54)
        ])
        symbol.contentMode = .scaleAspectFit
        symbol.preferredSymbolConfiguration = .init(pointSize: 42, weight: .medium)
        symbol.image = UIImage(systemName: "lock.shield")
        titleLabel.textAlignment = .center
        titleLabel.font = .systemFont(ofSize: 28, weight: .bold)
        titleLabel.text = "Holygram Check 2"
        for label in [body, note] {
            label.numberOfLines = 0
            label.textAlignment = .center
        }
        body.font = .systemFont(ofSize: 17)
        body.text = "Проверяю доступ к связке ключей…"
        note.font = .systemFont(ofSize: 15)
        note.textColor = .secondaryLabel
        code.titleLabel?.font = .monospacedSystemFont(ofSize: 19, weight: .semibold)
        code.titleLabel?.adjustsFontSizeToFitWidth = true
        code.titleLabel?.minimumScaleFactor = 0.65
        code.backgroundColor = .secondarySystemGroupedBackground
        code.layer.cornerRadius = 14
        code.addTarget(self, action: #selector(copyCode), for: .touchUpInside)
        code.isHidden = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = SigningProbe.run(id: Bundle.main.bundleIdentifier ?? "", declarations: SigningMetadata.read())
            DispatchQueue.main.async { self.show(result) }
        }
    }

    private func show(_ value: String) {
        let ok = value.hasPrefix("OK-")
        symbol.image = UIImage(systemName: ok ? "checkmark.shield.fill" : "lock.shield.fill")
        symbol.tintColor = ok ? .systemGreen : .systemOrange
        if ok {
            body.text = "Тестовое приложение записало, прочитало и удалило пробное значение."
        } else if value == "ID-CHANGED" {
            body.text = "При подписи изменился идентификатор тестового приложения."
        } else if value.hasPrefix("LOWER-") || value.hasPrefix("EXACT-") {
            body.text = "Доступ сработал при другом написании личной группы ключей."
        } else {
            body.text = "Проверка личной группы ключей не прошла."
        }
        code.setTitle(value, for: .normal)
        code.isHidden = false
        note.text = "Нажми на код, чтобы скопировать его.\nДанные с телефона не отправляются."
        #if targetEnvironment(simulator)
        view.layoutIfNeeded()
        let path = NSHomeDirectory() + "/Documents/result"
        try? value.write(toFile: path, atomically: true, encoding: .utf8)
        #endif
    }

    @objc private func copyCode() {
        guard let value = code.title(for: .normal) else { return }
        UIPasteboard.general.setItems([["public.utf8-plain-text": value]], options: [.localOnly: true])
        note.text = "Код скопирован.\nЕго можно вставить в чат."
    }
}
