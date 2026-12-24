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
        HolyPreset(id: "bass", title: "Бас", group: 0, mix: HolyMix(pitch: -3, speed: 1, bass: 0.65, echo: 0, room: 0, drive: 0, robot: 0)),
        HolyPreset(id: "helium", title: "Гелий", group: 0, mix: HolyMix(pitch: 9, speed: 1.08, bass: -0.5, echo: 0, room: 0, drive: 0, robot: 0)),
        HolyPreset(id: "anon", title: "Аноним", group: 0, mix: HolyMix(pitch: -5, speed: 1, bass: 0, echo: 0, room: 0, drive: 0.08, robot: 0.36, flutter: 0.045, cutoff: 3400)),
        HolyPreset(id: "radioHost", title: "Диктор", group: 0, mix: HolyMix(pitch: -1, speed: 1, bass: 0.38, echo: 0, room: 0.07, drive: 0.08, robot: 0, highpass: 65)),
        HolyPreset(id: "whisper", title: "Шёпот", group: 0, mix: HolyMix(pitch: 0, speed: 1, bass: 0, echo: 0, room: 0.16, drive: 0, robot: 0, highpass: 450, breath: 0.8)),
        HolyPreset(id: "chipmunk", title: "Бурундук", group: 1, mix: HolyMix(pitch: 7, speed: 1.2, bass: -0.25, echo: 0, room: 0, drive: 0, robot: 0)),
        HolyPreset(id: "chad", title: "Гигачад", group: 1, mix: HolyMix(pitch: -6, speed: 0.93, bass: 1, echo: 0, room: 0.27, drive: 0.18, robot: 0)),
        HolyPreset(id: "skuf", title: "Скуф", group: 1, mix: HolyMix(pitch: -3, speed: 0.84, bass: 0.4, echo: 0, room: 0, drive: 0.2, robot: 0, flutter: 0.012, cutoff: 2200)),
        HolyPreset(id: "gnome", title: "Гном", group: 1, mix: HolyMix(pitch: 5, speed: 1.07, bass: 0.2, echo: 0, room: 0, drive: 0.06, robot: 0, flutter: 0.04)),
        HolyPreset(id: "npc", title: "NPC", group: 1, mix: HolyMix(pitch: 1, speed: 1.03, bass: 0, echo: 0, room: 0, drive: 0, robot: 0.21, tune: 1)),
        HolyPreset(id: "cheap", title: "Микрофон за 50 тенге", group: 1, mix: HolyMix(pitch: 0, speed: 1, bass: 0, echo: 0, room: 0, drive: 0.98, robot: 0, cutoff: 2300, highpass: 480, crush: 1)),
        HolyPreset(id: "tank", title: "Мам, я в танке", group: 1, mix: HolyMix(pitch: -2, speed: 1, bass: 0.8, echo: 0, room: 0.32, drive: 0, robot: 0, cutoff: 580)),
        HolyPreset(id: "demon", title: "Демон", group: 2, mix: HolyMix(pitch: -5, speed: 0.96, bass: 0.45, echo: 0, room: 0.42, drive: 0.18, robot: 0, chorus: 0.46)),
        HolyPreset(id: "ghost", title: "Призрак", group: 2, mix: HolyMix(pitch: 3, speed: 1, bass: 0, echo: 0.55, room: 0.85, drive: 0, robot: 0, flutter: 0.025, breath: 0.35)),
        HolyPreset(id: "villain", title: "Злодей", group: 2, mix: HolyMix(pitch: -4, speed: 0.88, bass: 0.75, echo: 0, room: 0.33, drive: 0.09, robot: 0)),
        HolyPreset(id: "horror", title: "Хоррор", group: 2, mix: HolyMix(pitch: -2, speed: 1, bass: 0, echo: 0.24, room: 0.6, drive: 0, robot: 0, flutter: 0.18, chorus: 0.24)),
        HolyPreset(id: "robot", title: "Робот", group: 3, mix: HolyMix(pitch: 0, speed: 1, bass: 0, echo: 0, room: 0, drive: 0, robot: 0.84)),
        HolyPreset(id: "walkie", title: "Рация", group: 3, mix: HolyMix(pitch: 0, speed: 1, bass: 0, echo: 0, room: 0, drive: 0.32, robot: 0, cutoff: 2450, highpass: 540)),
        HolyPreset(id: "tune", title: "Автотюн", group: 3, mix: HolyMix(pitch: 0, speed: 1, bass: 0, echo: 0, room: 0, drive: 0, robot: 0, tune: 1)),
        HolyPreset(id: "cyborg", title: "Киборг", group: 3, mix: HolyMix(pitch: -2, speed: 1, bass: 0, echo: 0.18, room: 0, drive: 0.15, robot: 0.54, chorus: 0.33)),
        HolyPreset(id: "phone", title: "Старый телефон", group: 3, mix: HolyMix(pitch: 0, speed: 1, bass: 0, echo: 0, room: 0, drive: 0.09, robot: 0, cutoff: 3200, highpass: 380)),
        HolyPreset(id: "bits", title: "8-bit", group: 3, mix: HolyMix(pitch: 0, speed: 1, bass: 0, echo: 0, room: 0, drive: 0, robot: 0, crush: 1)),
        HolyPreset(id: "space", title: "Космонавт", group: 3, mix: HolyMix(pitch: -1, speed: 1, bass: 0, echo: 0.73, room: 0, drive: 0.12, robot: 0.13, cutoff: 3600, highpass: 330)),
        HolyPreset(id: "holyGhost", title: "HolyGhost", group: 4, mix: HolyMix(pitch: -3, speed: 1, bass: 0, echo: 0.38, room: 0.83, drive: 0, robot: 0.13, flutter: 0.034, chorus: 0.38)),
        HolyPreset(id: "holyBass", title: "HolyBass", group: 4, mix: HolyMix(pitch: -7, speed: 1, bass: 1, echo: 0, room: 0.35, drive: 0.1, robot: 0, chorus: 0.25)),
        HolyPreset(id: "holyGlitch", title: "HolyGlitch", group: 4, mix: HolyMix(pitch: 2, speed: 1, bass: 0, echo: 0, room: 0, drive: 0.15, robot: 0.19, glitch: 1)),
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