import Foundation

public struct HolyMix: Codable {
    public var pitch: Float = 0
    public var speed: Float = 1
    public var bass: Float = 0
    public var echo: Float = 0
    public var room: Float = 0
    public var drive: Float = 0
    public var robot: Float = 0
    public var flutter: Float = 0
    public var chorus: Float = 0
    public var cutoff: Float = 0
    public var highpass: Float = 0
    public var crush: Float = 0
    public var glitch: Float = 0
    public var tune: Float = 0
    public var breath: Float = 0
}

public struct HolyPreset: Codable {
    public let id: String
    public let title: String
    public let group: Int
    public let mix: HolyMix
}

public struct HolyStudio: Codable {
    public static let presets: [HolyPreset] = [
        HolyPreset(id: "bass", title: "Бас", group: 0, mix: HolyMix(pitch: -8, speed: 0.97, bass: 1, drive: 0.1, cutoff: 6200)),
        HolyPreset(id: "helium", title: "Гелий", group: 0, mix: HolyMix(pitch: 12, speed: 1.12, bass: -0.75, highpass: 220)),
        HolyPreset(id: "anon", title: "Аноним", group: 0, mix: HolyMix(pitch: -8, speed: 1.04, bass: 0.3, drive: 0.19, robot: 0.65, flutter: 0.065, cutoff: 2800, highpass: 100)),
        HolyPreset(id: "radioHost", title: "Диктор", group: 0, mix: HolyMix(pitch: -4, speed: 0.96, bass: 0.8, room: 0.13, drive: 0.24, cutoff: 4800, highpass: 80)),
        HolyPreset(id: "whisper", title: "Шёпот", group: 0, mix: HolyMix(pitch: 3, speed: 0.93, bass: -0.8, room: 0.4, flutter: 0.022, highpass: 1000, breath: 1)),
        HolyPreset(id: "chipmunk", title: "Бурундук", group: 1, mix: HolyMix(pitch: 15, speed: 1.32, bass: -0.6, flutter: 0.032, highpass: 280)),
        HolyPreset(id: "chad", title: "Гигачад", group: 1, mix: HolyMix(pitch: -9, speed: 0.86, bass: 1, room: 0.46, drive: 0.32, chorus: 0.2)),
        HolyPreset(id: "skuf", title: "Скуф", group: 1, mix: HolyMix(pitch: -6, speed: 0.77, bass: 0.68, drive: 0.42, flutter: 0.038, cutoff: 1680)),
        HolyPreset(id: "gnome", title: "Гном", group: 1, mix: HolyMix(pitch: 10, speed: 1.16, bass: -0.28, echo: 0.14, drive: 0.12, flutter: 0.09)),
        HolyPreset(id: "npc", title: "NPC", group: 1, mix: HolyMix(pitch: 4, speed: 1.09, bass: -0.1, drive: 0.08, robot: 0.57, cutoff: 4200, tune: 1)),
        HolyPreset(id: "cheap", title: "Микрофон за 50 тенге", group: 1, mix: HolyMix(pitch: 2, speed: 1, drive: 1, cutoff: 1870, highpass: 620, crush: 1)),
        HolyPreset(id: "tank", title: "Мам, я в танке", group: 1, mix: HolyMix(pitch: -5, speed: 0.94, bass: 1, echo: 0.23, room: 0.65, drive: 0.15, cutoff: 465)),
        HolyPreset(id: "demon", title: "Демон", group: 2, mix: HolyMix(pitch: -10, speed: 0.92, bass: 0.8, echo: 0.26, room: 0.6, drive: 0.34, robot: 0.16, chorus: 0.46)),
        HolyPreset(id: "ghost", title: "Призрак", group: 2, mix: HolyMix(pitch: 6, speed: 0.96, bass: -0.18, echo: 0.8, room: 0.9, flutter: 0.064, chorus: 0.23, breath: 0.48)),
        HolyPreset(id: "villain", title: "Злодей", group: 2, mix: HolyMix(pitch: -8, speed: 0.83, bass: 0.95, echo: 0.19, room: 0.46, drive: 0.21, cutoff: 4650)),
        HolyPreset(id: "horror", title: "Хоррор", group: 2, mix: HolyMix(pitch: -7, speed: 0.96, bass: 0.25, echo: 0.58, room: 0.78, drive: 0.1, robot: 0.34, flutter: 0.21, chorus: 0.43)),
        HolyPreset(id: "robot", title: "Робот", group: 3, mix: HolyMix(pitch: -2, speed: 1, drive: 0.16, robot: 1, cutoff: 5400)),
        HolyPreset(id: "walkie", title: "Рация", group: 3, mix: HolyMix(pitch: 3, speed: 1.035, drive: 0.64, cutoff: 2050, highpass: 800, crush: 0.48)),
        HolyPreset(id: "tune", title: "Автотюн", group: 3, mix: HolyMix(pitch: 3, speed: 1, echo: 0.21, room: 0.17, chorus: 0.14, tune: 1)),
        HolyPreset(id: "cyborg", title: "Киборг", group: 3, mix: HolyMix(pitch: -5, speed: 1.02, bass: 0.25, echo: 0.32, room: 0.13, drive: 0.26, robot: 0.85, chorus: 0.48)),
        HolyPreset(id: "phone", title: "Старый телефон", group: 3, mix: HolyMix(pitch: 1, speed: 1, bass: -0.7, drive: 0.34, cutoff: 2650, highpass: 610)),
        HolyPreset(id: "bits", title: "8-bit", group: 3, mix: HolyMix(pitch: 5, speed: 1.06, drive: 0.3, robot: 0.3, cutoff: 3750, crush: 1)),
        HolyPreset(id: "space", title: "Космонавт", group: 3, mix: HolyMix(pitch: -3, speed: 0.97, echo: 0.95, room: 0.36, drive: 0.26, robot: 0.29, cutoff: 2300, highpass: 450)),
        HolyPreset(id: "holyGhost", title: "HolyGhost", group: 4, mix: HolyMix(pitch: -6, speed: 0.93, bass: 0.1, echo: 0.76, room: 0.94, robot: 0.32, flutter: 0.079, chorus: 0.51)),
        HolyPreset(id: "holyBass", title: "HolyBass", group: 4, mix: HolyMix(pitch: -12, speed: 0.96, bass: 1, echo: 0.14, room: 0.42, drive: 0.19, chorus: 0.32)),
        HolyPreset(id: "holyGlitch", title: "HolyGlitch", group: 4, mix: HolyMix(pitch: 5, speed: 1.07, echo: 0.21, drive: 0.32, robot: 0.48, cutoff: 4500, glitch: 1)),
        HolyPreset(id: "random", title: "HolyRandom", group: 4, mix: HolyMix())
    ]
    public var selected = "original"
    public var depth: Float = 1
    public var preview = true
    public var custom = HolyMix()
    public var saved: [HolyPreset] = []
    public var favorites: Set<String> = []
    public var all: [HolyPreset] { return Self.presets + self.saved }
    public var isActive: Bool { return self.selected != "original" && self.depth > 0 }

    public mutating func resetMix() { self.custom = HolyMix() }

    public mutating func saveAs(_ title: String) {
        let preset = HolyPreset(id: UUID().uuidString, title: title, group: 5, mix: self.custom)
        self.saved.append(preset)
        self.selected = preset.id
    }

    public func recordingMix() -> HolyMix? {
        guard self.isActive else { return nil }
        switch self.selected {
        case "custom": return self.custom
        case "random": return Self.presets.filter { $0.id != "random" }.randomElement()?.mix
        default: return self.all.first(where: { $0.id == self.selected })?.mix
        }
    }

    private static let key = "HolyGram.studio.v2"
    public static func load() -> HolyStudio {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let value = try? JSONDecoder().decode(Self.self, from: data) {
            return value
        }
        var value = HolyStudio()
        if let old = UserDefaults.standard.string(forKey: "HolyGram.voiceEffect.v1") {
            if old == "giant" || old == "echo" {
                if old == "giant" { value.custom.pitch = -6 } else { value.custom.echo = 0.8 }
                value.selected = "custom"
            } else if Self.presets.contains(where: { $0.id == old }) {
                value.selected = old
            }
        }
        return value
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

// Independent from outgoing voice notes. Persist only the selected filter and its
// coefficients, so CallKit can start a call without presenting a view controller.
public enum HolyCallVoice {
    private static let key = "HolyGram.callVoice.v1"
    public static let changed = Notification.Name("HolyGram.callVoice.changed")
    public static var options: [(id: String, title: String)] {
        var result: [(id: String, title: String)] = [("original", "Без эффекта")]
        result += HolyStudio.presets.filter { $0.id != "random" }.map { ($0.id, $0.title) }
        return result
    }
    public static var selected: String {
        return UserDefaults.standard.dictionary(forKey: key)?["id"] as? String ?? "original"
    }
    public static var title: String {
        let id = self.selected
        return options.first { $0.id == id }?.title ?? "Без эффекта"
    }
    public static func select(_ id: String) {
        if id == "original" {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            guard let preset = HolyStudio.presets.first(where: { $0.id == id && $0.id != "random" }) else { return }
            let m = preset.mix
            let values: [String: Any] = [
                "id": id, "pitch": m.pitch, "bass": m.bass, "echo": m.echo,
                "room": m.room, "drive": m.drive, "robot": m.robot, "flutter": m.flutter,
                "chorus": m.chorus, "cutoff": m.cutoff, "highpass": m.highpass,
                "crush": m.crush, "glitch": m.glitch, "tune": m.tune, "breath": m.breath
            ]
            UserDefaults.standard.set(values, forKey: key)
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }
}
