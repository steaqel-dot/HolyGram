import Foundation
import AccountContext

// One processor per recorder. Runs on the recorder queue, never on the audio unit callback.
// The input is 48 kHz mono Int16. No change to packet length or timestamps.
final class HolyVoiceProcessor {
    private let effect: HolyVoiceEffect
    private var history: [Double]
    private var cursor = 0
    private var phase = 0.0

    init(effect: HolyVoiceEffect) {
        self.effect = effect
        self.history = Array(repeating: 0.0, count: effect == .echo ? 8640 : 2048)
    }

    private func delayed(_ fraction: Double) -> Double {
        let distance = 2.0 + 1920.0 * fraction
        let whole = Int(distance)
        let weight = distance - Double(whole)
        let i = (self.cursor + 2048 - whole) & 2047
        return self.history[i] * (1.0 - weight) + self.history[(i + 2047) & 2047] * weight
    }

    func apply(_ samples: UnsafeMutablePointer<Int16>, count: Int) {
        guard self.effect != .original else { return }
        for i in 0 ..< count {
            let input = Double(samples[i])
            let output: Double
            switch self.effect {
            case .original:
                return
            case .echo:
                let previous = self.history[self.cursor]
                self.history[self.cursor] = input + 0.28 * previous
                output = 0.68 * input + 0.30 * previous
            case .robot:
                output = input * (0.24 + 0.76 * sin(self.phase * 2.0 * Double.pi))
                self.phase += 83.0 / 48000.0
            case .chipmunk, .giant:
                // Crossfade two variable delay taps half a window apart to hide wraparound.
                self.history[self.cursor] = input
                let other = self.phase < 0.5 ? self.phase + 0.5 : self.phase - 0.5
                let mix = 1.0 - abs(self.phase * 2.0 - 1.0)
                output = mix * self.delayed(self.phase) + (1.0 - mix) * self.delayed(other)
                let ratio = self.effect == .chipmunk ? 1.48 : 0.72
                self.phase += (1.0 - ratio) / 1920.0
            }
            if self.phase >= 1.0 { self.phase -= 1.0 }
            if self.phase < 0.0 { self.phase += 1.0 }
            self.cursor += 1
            if self.cursor == self.history.count { self.cursor = 0 }
            samples[i] = Int16(clamping: Int(output.rounded()))
        }
    }
}
