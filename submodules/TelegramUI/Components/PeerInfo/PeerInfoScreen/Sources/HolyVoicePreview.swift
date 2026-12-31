import UIKit
import AVFoundation
import AccountContext
import OpusBinding

// The two screens share this clip only for the lifetime of the editor.
final class HolyVoiceClip {
    var samples = [Int16]()
}

private final class HolyInputBuffer {
    private let lock = NSLock()
    private var data = [Float]()
    private let rate: Double
    private let limit: Int

    init(rate: Double) {
        self.rate = rate
        self.limit = Int(rate * 30)
        data.reserveCapacity(limit)
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let input = buffer.floatChannelData?[0] else { return }
        lock.lock()
        defer { lock.unlock() }
        let count = min(limit - data.count, Int(buffer.frameLength))
        guard count > 0 else { return }
        data.append(contentsOf: UnsafeBufferPointer(start: input, count: count))
    }

    func mono48k() -> [Int16] {
        lock.lock()
        let source = data
        lock.unlock()
        guard source.count > Int(rate / 10) else { return [] }
        let step = rate / 48000
        return (0..<Int(Double(source.count - 1) / step)).map { i in
            let pos = Double(i) * step
            let j = min(source.count - 2, Int(pos))
            let value = source[j] + (source[j + 1] - source[j]) * Float(pos - Double(j))
            return Int16(max(-32768, min(32767, value * 32767)))
        }
    }
}

private func holyVoiceRender(_ pcm: [Int16], mix: HolyMix?, depth: Float, call: Bool) -> [Int16] {
    guard let m = mix, depth > 0 else { return pcm }
    var p = HGVoiceParams()
    p.pitch = m.pitch
    p.speed = call ? 1 : m.speed
    p.depth = depth
    p.bass = m.bass
    p.echo = m.echo
    p.room = m.room
    p.drive = m.drive
    p.robot = m.robot
    p.flutter = m.flutter
    p.chorus = m.chorus
    p.cutoff = m.cutoff
    p.highpass = m.highpass
    p.crush = m.crush
    p.glitch = m.glitch
    p.tune = m.tune
    p.breath = m.breath
    guard let state = HGVoiceCreate(p) else { return [] }
    defer { HGVoiceDestroy(state) }
    if call { HGVoiceResetForCall(state, p) }
    var output = [Int16](repeating: 0, count: pcm.count * 2)
    let n = pcm.withUnsafeBufferPointer { src in
        output.withUnsafeMutableBufferPointer { dst in
            HGVoiceProcess(state, src.baseAddress, src.count, dst.baseAddress)
        }
    }
    return Array(output.prefix(n))
}

final class HolyVoicePreview: UIView {
    private let clip: HolyVoiceClip
    private let call: Bool
    private let status = UILabel()
    private let record = UIButton(type: .system)
    private let original = UIButton(type: .system)
    private let processed = UIButton(type: .system)
    private let erase = UIButton(type: .system)
    private let queue = DispatchQueue(label: "HolyVoice.preview", qos: .userInitiated)
    private var generation = 0
    private var engine: AVAudioEngine?
    private var input: HolyInputBuffer?
    private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var pending = false
    private var playing = false
    private var timer: Timer?

    init(clip: HolyVoiceClip, call: Bool) {
        self.clip = clip
        self.call = call
        super.init(frame: .zero)
        if #available(iOS 13.0, *) { backgroundColor = .secondarySystemGroupedBackground }
        layer.cornerRadius = 14
        status.font = .systemFont(ofSize: 14, weight: .medium)
        status.numberOfLines = 2
        status.textAlignment = .center
        status.accessibilityTraits = .updatesFrequently
        let buttons = [(record, "Записать", #selector(capture)), (erase, "Стереть", #selector(clearClip)),
                       (original, "Оригинал", #selector(dry)), (processed, "С эффектом", #selector(wet))]
        for (button, title, action) in buttons {
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.addTarget(self, action: action, for: .touchUpInside)
        }
        record.tintColor = .systemRed
        let top = UIStackView(arrangedSubviews: [record, erase])
        let bottom = UIStackView(arrangedSubviews: [original, processed])
        for row in [top, bottom] {
            row.distribution = .fillEqually
            row.heightAnchor.constraint(equalToConstant: 44).isActive = true
        }
        let stack = UIStackView(arrangedSubviews: [status, top, bottom])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(interruption(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        refresh()
    }

    required init?(coder: NSCoder) { return nil }

    func refresh(_ message: String? = nil) {
        let ready = !pending && input == nil && !clip.samples.isEmpty
        original.isEnabled = ready
        processed.isEnabled = ready
        record.isEnabled = !pending
        erase.isEnabled = ready
        record.setTitle(input == nil ? "Записать" : "Стоп", for: .normal)
        erase.setTitle(playing ? "Стоп" : "Стереть", for: .normal)
        status.text = message ?? (clip.samples.isEmpty ? "Запиши фразу до 30 секунд" : String(format: "Моя запись · %.1f с", Double(clip.samples.count) / 48000))
    }

    @objc private func background() {
        clip.samples.removeAll()
        stop()
    }

    @objc private func interruption(_ notification: Notification) {
        guard let kind = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              kind == AVAudioSession.InterruptionType.began.rawValue else { return }
        DispatchQueue.main.async { [weak self] in self?.stop() }
    }

    func stop() {
        generation += 1
        timer?.invalidate()
        timer = nil
        if input != nil { engine?.inputNode.removeTap(onBus: 0) }
        input = nil
        engine?.stop()
        engine = nil
        pending = false
        playing = false
        if let old = previous {
            previous = nil
            let session = AVAudioSession.sharedInstance()
            if session.mode == .default {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                try? session.setCategory(old.0, mode: old.1, options: old.2)
            }
        }
        refresh()
    }

    private func begin(_ recording: Bool) throws -> AVAudioEngine {
        let session = AVAudioSession.sharedInstance()
        guard session.mode != .voiceChat, session.mode != .videoChat, session.mode != .gameChat else {
            throw NSError(domain: "HolyVoice.Busy", code: 1)
        }
        previous = (session.category, session.mode, session.categoryOptions)
        try session.setCategory(recording ? .playAndRecord : .playback, mode: .default,
                                options: recording ? [.defaultToSpeaker] : [])
        try session.setActive(true)
        let audio = AVAudioEngine()
        engine = audio
        return audio
    }

    @objc private func clearClip() {
        if !playing { clip.samples.removeAll() }
        stop()
    }

    @objc private func capture() {
        if input != nil { finish(); return }
        stop()
        pending = true
        refresh("Доступ к микрофону…")
        let ticket = generation
        let permission: (Bool) -> Void = { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self, self.generation == ticket, self.window != nil else { return }
                self.pending = false
                guard allowed else { self.refresh("Разреши микрофон в настройках iPhone"); return }
                self.startRecording()
            }
        }
        if #available(iOS 17.0, *) {
            AVAudioApplication.requestRecordPermission(completionHandler: permission)
        } else {
            AVAudioSession.sharedInstance().requestRecordPermission(permission)
        }
    }

    private func startRecording() {
        do {
            let audio = try begin(true)
            let node = audio.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.sampleRate <= 192000, format.channelCount > 0,
                  !format.isInterleaved, format.commonFormat == .pcmFormatFloat32 else {
                stop()
                refresh("Нет доступного микрофона")
                return
            }
            let buffer = HolyInputBuffer(rate: format.sampleRate)
            input = buffer
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { samples, _ in buffer.append(samples) }
            try audio.start()
            refresh("Идёт запись · 0:00")
            let started = ProcessInfo.processInfo.systemUptime
            let tick = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                guard let self, self.input != nil else { return }
                let t = Int(ProcessInfo.processInfo.systemUptime - started)
                if t >= 30 { self.finish() }
                else { self.status.text = String(format: "Идёт запись · 0:%02d", t) }
            }
            timer = tick
            RunLoop.main.add(tick, forMode: .common)
        } catch {
            stop()
            refresh("Микрофон занят или недоступен")
        }
    }

    private func finish() {
        guard let buffer = input else { return }
        stop()
        pending = true
        refresh("Готовлю запись…")
        let ticket = generation
        queue.async { [weak self] in
            let pcm = buffer.mono48k()
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                self.pending = false
                guard !pcm.isEmpty else { self.refresh("Запиши фразу чуть длиннее"); return }
                self.clip.samples = pcm
                self.refresh()
                self.audition()
            }
        }
    }

    func audition() {
        if !clip.samples.isEmpty && !pending && input == nil { wet() }
    }

    @objc private func dry() { play(original: true) }
    @objc private func wet() { play(original: false) }

    private func play(original: Bool) {
        guard !clip.samples.isEmpty, input == nil, !pending else { return }
        stop()
        let settings = HolyStudio.load()
        let isCall = call
        let mix = original ? nil : (isCall ? HolyStudio.presets.first(where: { $0.id == HolyCallVoice.selected })?.mix : settings.recordingMix())
        let name = settings.all.first(where: { $0.id == settings.selected })?.title ?? "Мой микс"
        playing = true
        refresh(mix == nil ? "Оригинал" : (isCall ? HolyCallVoice.title : name))
        let ticket = generation
        let pcm = clip.samples
        queue.async { [weak self] in
            let output = holyVoiceRender(pcm, mix: mix, depth: isCall ? 1 : settings.depth, call: isCall)
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                self.output(output, ticket: ticket)
            }
        }
    }

    private func output(_ pcm: [Int16], ticket: Int) {
        guard !pcm.isEmpty, let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count)),
              let dest = buffer.floatChannelData?[0] else { stop(); return }
        buffer.frameLength = buffer.frameCapacity
        for i in pcm.indices { dest[i] = Float(pcm[i]) / 32768 }
        do {
            let audio = try begin(false)
            let player = AVAudioPlayerNode()
            audio.attach(player)
            audio.connect(player, to: audio.mainMixerNode, format: format)
            try audio.start()
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.generation == ticket else { return }
                    self.stop()
                }
            }
            player.play()
        } catch {
            stop()
            refresh("Звук недоступен. Заверши звонок и повтори")
        }
    }
}
