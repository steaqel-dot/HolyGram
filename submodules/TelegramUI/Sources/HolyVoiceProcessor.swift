import Foundation
import AccountContext
import OpusBinding

// Only the recorder queue owns the filter. Dictation taps read unmodified samples.
final class HolyVoiceProcessor {
    private let handle: UnsafeMutableRawPointer

    init?(settings: HolyStudio) {
        guard let mix = settings.recordingMix() else { return nil }
        var params = HGVoiceParams()
        params.pitch = mix.pitch
        params.speed = mix.speed
        params.bass = mix.bass
        params.echo = mix.echo
        params.room = mix.room
        params.drive = mix.drive
        params.robot = mix.robot
        params.flutter = mix.flutter
        params.chorus = mix.chorus
        params.cutoff = mix.cutoff
        params.highpass = mix.highpass
        params.crush = mix.crush
        params.glitch = mix.glitch
        params.tune = mix.tune
        params.breath = mix.breath
        params.depth = settings.depth
        guard let handle = HGVoiceCreate(params) else { return nil }
        self.handle = handle
    }

    deinit { HGVoiceDestroy(self.handle) }

    func apply(_ source: UnsafeMutableRawPointer, count: Int, into result: UnsafeMutableRawPointer) -> Int {
        return HGVoiceProcess(self.handle, source.assumingMemoryBound(to: Int16.self), count, result.assumingMemoryBound(to: Int16.self))
    }
}