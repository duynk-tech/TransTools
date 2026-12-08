import Accelerate
import AVFoundation
import Foundation
import Observation

/// Microphone → recogniser. The tap copies each buffer and hands it to `onBuffer` on the
/// audio thread; `level` (0…1) drives the mic button's ring.
@MainActor
@Observable
final class MicrophoneCapture {
    private(set) var isRunning = false
    private(set) var level: Double = 0

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let gate = AudioGate()

    /// Drops microphone audio while the phone itself is speaking, so the recogniser does
    /// not transcribe its own Vietnamese read-aloud.
    var muted: Bool {
        get { gate.muted }
        set { gate.muted = newValue }
    }

    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    static var permissionDenied: Bool {
        AVAudioApplication.shared.recordPermission == .denied
    }

    func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        guard !isRunning else { return }
        try AudioSessionSetup.activate()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "Microphone", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Không mở được micro trên máy này."])
        }
        let gate = gate
        let meter = LevelMeter()
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            // Only hop to the main actor when the ring would visibly change.
            if let level = meter.update(Self.rmsLevel(buffer)) {
                Task { @MainActor [weak self] in self?.level = level }
            }
            guard let copy = buffer.deepCopy() else { return }
            if gate.muted { copy.silence() }
            onBuffer(copy)
        }
        engine.prepare()
        try engine.start()
        isRunning = true
        self.onBuffer = onBuffer
        observeInterruptions()
    }

    @ObservationIgnored private var onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// A route change (AirPods, read-aloud starting) or a phone call can stop the engine;
    /// put the tap back so listening goes on.
    private func observeInterruptions() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restartIfNeeded() }
        })
        #if os(iOS)
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let ended = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
            if ended { Task { @MainActor in self?.restartIfNeeded() } }
        })
        #endif
    }

    private func restartIfNeeded() {
        guard isRunning, !engine.isRunning, let onBuffer else { return }
        isRunning = false
        try? start(onBuffer: onBuffer)
    }

    func stop() {
        guard isRunning else { return }
        onBuffer = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
        level = 0
    }

    nonisolated private static func rmsLevel(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var rms: Float = 0
        vDSP_rmsqv(data, 1, &rms, vDSP_Length(buffer.frameLength))
        let decibels = 20 * log10(max(rms, 0.000_01))
        return Double(min(max((decibels + 50) / 45, 0), 1))
    }
}

/// Audio-thread state for the level ring: reports a new value only when it moved enough.
private final class LevelMeter: @unchecked Sendable {
    private var shown = -1.0
    func update(_ level: Double) -> Double? {
        guard abs(level - shown) >= 0.04 || (level == 0 && shown != 0) else { return nil }
        shown = level
        return level
    }
}

final class AudioGate: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var muted: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

enum AudioSessionSetup {
    /// Record and play through the loudspeaker (or AirPods), ducking other audio.
    static func activate() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP, .duckOthers]
        // Re-setting the category while the mic runs can reroute audio and stop the engine.
        if session.category != .playAndRecord || session.categoryOptions != options {
            try session.setCategory(.playAndRecord, mode: .default, options: options)
        }
        try session.setActive(true)
        #endif
    }
}

/// Reads translations aloud with `AVSpeechSynthesizer` (on-device voices only).
@MainActor
@Observable
final class SpeechOutput: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    @ObservationIgnored var onSpeakingChanged: ((Bool) -> Void)?
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var queued = 0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, language: ConversationLanguage) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? AudioSessionSetup.activate()
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = VoicePacks.bestVoice(for: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        utterance.postUtteranceDelay = 0.05
        queued += 1
        setSpeaking(true)
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        queued = 0
        setSpeaking(false)
    }

    // `synthesizer.isSpeaking` is still true inside didFinish, so count utterances instead.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }

    private func utteranceEnded() {
        queued = max(0, queued - 1)
        if queued == 0 { setSpeaking(false) }
    }

    private func setSpeaking(_ speaking: Bool) {
        guard speaking != isSpeaking else { return }
        isSpeaking = speaking
        onSpeakingChanged?(speaking)
    }
}
