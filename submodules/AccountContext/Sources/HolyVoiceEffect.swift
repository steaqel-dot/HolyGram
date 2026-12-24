import Foundation

public enum HolyVoiceEffect: String, CaseIterable {
    case original, chipmunk, giant, robot, echo

    private static let key = "HolyGram.voiceEffect.v1"

    public static var selected: HolyVoiceEffect {
        get {
            return HolyVoiceEffect(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .original
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
        }
    }
}
