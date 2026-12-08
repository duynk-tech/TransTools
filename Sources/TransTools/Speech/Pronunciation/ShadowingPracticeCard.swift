import SharedCore
import AppKit
import AVFoundation
import Foundation
import SwiftUI

// MARK: - Shadowing Audio Capture & Scoring Controller

@MainActor
final class ShadowingPracticeController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Phase: Equatable {
        case idle
        case recording
        case analyzing
        case ready(PronunciationScoreDetail)
        case error(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var recordingElapsed: TimeInterval = 0
    @Published private(set) var isPlayingLearner: Bool = false
    @Published private(set) var learnerAudioURL: URL?
    @Published private(set) var resolvedIPAHint: String = ""

    let audioMeter = AudioLevelMeter()

    private let analyzer = OnDevicePronunciationAnalyzer()
    private var engine: AVAudioEngine?
    private var tapRecorder: PCMTapAccumulator?
    private var elapsedTimer: Timer?
    private var recordingStartedAt: Date?
    private var learnerPlayer: AVAudioPlayer?
    private var ipaLookupTask: Task<Void, Never>?

    private static let targetSampleRate: Double = 16_000
    private static let maxRecordingSeconds: TimeInterval = 25.0

    deinit {
        elapsedTimer?.invalidate()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        learnerPlayer?.stop()
        ipaLookupTask?.cancel()
    }

    func activeRecordingConflictMessage() -> String? {
        if MeetingModel.shared?.running == true || MeetingModel.shared?.busy == true {
            return "Đang ghi âm cuộc họp. Hãy dừng cuộc họp trước khi luyện phát âm."
        }
        if ConversationController.shared.active {
            return "Trợ lý trò chuyện đang dùng micro. Hãy đóng phiên trò chuyện trước."
        }
        if PersonalVoiceManager.shared.recording {
            return "Đang thu mẫu giọng cá nhân. Hãy dừng thu mẫu trước."
        }
        return nil
    }

    func prepareTarget(for text: String, language: LearningLanguage, providedReading: String) {
        if lastPreparedText != text || lastPreparedLanguage != language {
            lastPreparedText = text
            lastPreparedLanguage = language
            if phase != .recording && phase != .analyzing {
                phase = .idle
            }
            cleanupPreviousLearnerFile()
        }
        refreshIPAHint(for: text, language: language, providedReading: providedReading)
    }

    private var lastPreparedText: String = ""
    private var lastPreparedLanguage: LearningLanguage?

    func refreshIPAHint(for text: String, language: LearningLanguage, providedReading: String) {
        ipaLookupTask?.cancel()
        let cleanedReading = providedReading.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanedReading.isEmpty {
            resolvedIPAHint = cleanedReading
            return
        }
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard language == .english, !cleanText.isEmpty else {
            resolvedIPAHint = ""
            return
        }
        let words = cleanText.split(whereSeparator: \.isWhitespace)
        guard words.count == 1, let firstWord = words.first else {
            resolvedIPAHint = ""
            return
        }
        let lookupWord = String(firstWord).trimmingCharacters(in: .punctuationCharacters)
        guard !lookupWord.isEmpty else {
            resolvedIPAHint = ""
            return
        }
        ipaLookupTask = Task {
            let ipa = await VocabularyManager.fetchPhonetic(for: lookupWord)
            guard !Task.isCancelled else { return }
            self.resolvedIPAHint = ipa
        }
    }

    func startRecording() async {
        if let conflict = activeRecordingConflictMessage() {
            phase = .error(conflict)
            return
        }

        // Stop any active playback so microphone never picks up speaker output.
        TTSService.shared.stop()
        LanguagePronunciationService.shared.stop()
        stopLearnerPlayback()

        let granted = await ensureMicrophoneAuthorization()
        guard granted else {
            phase = .error("Chưa có quyền Micro. Mở System Settings > Privacy & Security > Microphone để cấp quyền.")
            return
        }

        cleanupPreviousLearnerFile()

        do {
            let audioEngine = AVAudioEngine()
            let inputNode = audioEngine.inputNode
            let inputFormat = inputNode.outputFormat(forBus: 0)
            guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
                phase = .error("Không tìm thấy micro đầu vào hợp lệ.")
                return
            }

            guard let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: Self.targetSampleRate,
                channels: 1,
                interleaved: true
            ), let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
                phase = .error("Không thể khởi tạo bộ chuyển đổi âm thanh.")
                return
            }

            let accumulator = PCMTapAccumulator(
                converter: converter,
                sourceFormat: inputFormat,
                targetFormat: targetFormat,
                maxBytes: Int(Self.targetSampleRate * 2 * Self.maxRecordingSeconds)
            )
            let meter = self.audioMeter

            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { buffer, _ in
                meter.update(AudioLevelMeter.rms(buffer))
                accumulator.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()

            self.engine = audioEngine
            self.tapRecorder = accumulator
            self.recordingStartedAt = Date()
            self.recordingElapsed = 0
            self.phase = .recording

            elapsedTimer?.invalidate()
            let timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.phase == .recording, let start = self.recordingStartedAt else { return }
                    let elapsed = Date().timeIntervalSince(start)
                    self.recordingElapsed = elapsed
                    if elapsed >= Self.maxRecordingSeconds {
                        await self.stopRecordingAndAnalyze(
                            referenceText: self.pendingReferenceText,
                            language: self.pendingLanguage
                        )
                    }
                }
            }
            timer.tolerance = 0.08
            self.elapsedTimer = timer
        } catch {
            stopEngineOnly()
            phase = .error("Không thể bắt đầu thu âm: \(error.localizedDescription)")
        }
    }

    private var pendingReferenceText: String = ""
    private var pendingLanguage: LearningLanguage = .english

    func beginRecording(referenceText: String, language: LearningLanguage) {
        pendingReferenceText = referenceText
        pendingLanguage = language
        Task { await startRecording() }
    }

    func stopRecordingAndAnalyze(referenceText: String, language: LearningLanguage) async {
        guard phase == .recording else { return }
        let pcmData = tapRecorder?.drainData() ?? Data()
        stopEngineOnly()

        guard pcmData.count >= 4800 else {
            phase = .error("Bản thu quá ngắn. Hãy giữ nhịp và đọc trọn vẹn câu mẫu.")
            return
        }

        let wavURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("transtools-shadow-\(UUID().uuidString).wav")
        var wavData = PCM16Wave.header(
            bytes: UInt32(pcmData.count),
            sampleRate: UInt32(Self.targetSampleRate),
            channels: 1
        )
        wavData.append(pcmData)

        do {
            try wavData.write(to: wavURL, options: .atomic)
            learnerAudioURL = wavURL
        } catch {
            phase = .error("Không thể lưu bản thu tạm: \(error.localizedDescription)")
            return
        }

        phase = .analyzing
        let request = PronunciationAnalysisRequest(
            referenceText: referenceText,
            language: language.rawValue,
            referenceAudio: wavURL,
            learnerAudio: wavURL
        )

        do {
            let detail = try await analyzer.analyzeDetailed(
                request,
                ipaHint: resolvedIPAHint.isEmpty ? nil : resolvedIPAHint,
                compareReferenceDuration: false
            )
            phase = .ready(detail)
        } catch {
            phase = .error(error.localizedDescription)
        }
    }

    func toggleLearnerPlayback() {
        if isPlayingLearner {
            stopLearnerPlayback()
            return
        }
        guard let url = learnerAudioURL, FileManager.default.fileExists(atPath: url.path) else { return }
        TTSService.shared.stop()
        LanguagePronunciationService.shared.stop()
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            guard player.play() else {
                phase = .error("Không thể phát lại bản thu của bạn.")
                return
            }
            learnerPlayer = player
            isPlayingLearner = true
        } catch {
            phase = .error("Lỗi phát lại bản thu: \(error.localizedDescription)")
        }
    }

    func stopAll() {
        stopEngineOnly()
        stopLearnerPlayback()
        if case .recording = phase {
            phase = .idle
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlayingLearner = false
        }
    }

    private func stopEngineOnly() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        tapRecorder = nil
        audioMeter.update(0)
    }

    private func stopLearnerPlayback() {
        learnerPlayer?.stop()
        learnerPlayer = nil
        isPlayingLearner = false
    }

    private func cleanupPreviousLearnerFile() {
        if let previous = learnerAudioURL {
            try? FileManager.default.removeItem(at: previous)
            learnerAudioURL = nil
        }
    }

    private func ensureMicrophoneAuthorization() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }
}

private final class PCMTapAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private let converter: AVAudioConverter
    private let sourceFormat: AVAudioFormat
    private let targetFormat: AVAudioFormat
    private let maxBytes: Int
    private var pcmBytes = Data()

    init(
        converter: AVAudioConverter,
        sourceFormat: AVAudioFormat,
        targetFormat: AVAudioFormat,
        maxBytes: Int
    ) {
        self.converter = converter
        self.sourceFormat = sourceFormat
        self.targetFormat = targetFormat
        self.maxBytes = maxBytes
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let ratio = targetFormat.sampleRate / max(1, sourceFormat.sampleRate)
        let outFrames = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrames) else { return }

        var error: NSError?
        var consumed = false
        let status = converter.convert(to: outputBuffer, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        guard status != .error, error == nil,
              let channelData = outputBuffer.int16ChannelData else { return }
        let byteCount = Int(outputBuffer.frameLength) * MemoryLayout<Int16>.size
        guard byteCount > 0 else { return }

        let chunk = Data(bytes: channelData[0], count: byteCount)
        lock.lock()
        if pcmBytes.count < maxBytes {
            let remaining = maxBytes - pcmBytes.count
            pcmBytes.append(chunk.prefix(remaining))
        }
        lock.unlock()
    }

    func drainData() -> Data {
        lock.lock()
        defer { lock.unlock() }
        let copy = pcmBytes
        pcmBytes.removeAll(keepingCapacity: false)
        return copy
    }
}

// MARK: - Shadowing Practice SwiftUI Card & Sheet

struct ShadowingPracticeCard: View {
    let language: LearningLanguage
    let defaultSentence: String
    let defaultReading: String
    let defaultTranslation: String
    var allowCustomInput: Bool = true

    @StateObject private var controller = ShadowingPracticeController()
    @ObservedObject private var vocabManager = VocabularyManager.shared
    @State private var useCustomSentence: Bool = false
    @State private var customSentence: String = ""

    private var activeSentence: String {
        let trimmedCustom = customSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        return (useCustomSentence && !trimmedCustom.isEmpty) ? trimmedCustom : defaultSentence
    }

    private var activeReading: String {
        useCustomSentence ? controller.resolvedIPAHint : (defaultReading.isEmpty ? controller.resolvedIPAHint : defaultReading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            sentenceBox
            controlRow
            statusAndBreakdownSection
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
        .onAppear {
            controller.prepareTarget(for: activeSentence, language: language, providedReading: defaultReading)
        }
        .onChange(of: activeSentence) { _, nextValue in
            controller.prepareTarget(
                for: nextValue,
                language: language,
                providedReading: useCustomSentence ? "" : defaultReading
            )
        }
        .onChange(of: language) { _, nextLang in
            controller.prepareTarget(
                for: activeSentence,
                language: nextLang,
                providedReading: useCustomSentence ? "" : defaultReading
            )
        }
        .onDisappear {
            controller.stopAll()
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform.and.mic")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(TransToolsTheme.accent)
            Text("Luyện phát âm & Shadowing (On-Device)")
                .font(.system(size: 14, weight: .bold))

            Spacer()

            if allowCustomInput {
                Toggle("Câu tự nhập", isOn: $useCustomSentence)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11, weight: .medium))
            }
        }
    }

    private var sentenceBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            if useCustomSentence {
                TextField("Nhập từ hoặc câu bạn muốn luyện nói...", text: $customSentence)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13))
            } else {
                Text(defaultSentence)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)

                if !activeReading.isEmpty {
                    Text(activeReading)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(TransToolsTheme.accent)
                }
                if !defaultTranslation.isEmpty {
                    Text("“\(defaultTranslation)”")
                        .font(.system(size: 12))
                        .foregroundStyle(.glassSecondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var controlRow: some View {
        HStack(spacing: 8) {
            Button {
                vocabManager.speak(activeSentence, language: language.voiceLocale, rate: 0.46)
            } label: {
                Label("Nghe mẫu", systemImage: "speaker.wave.2.fill")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(TransToolsActionButtonStyle())
            .disabled(activeSentence.isEmpty || controller.phase == .recording)

            Button {
                vocabManager.speak(activeSentence, language: language.voiceLocale, rate: 0.32)
            } label: {
                Label("0.7x", systemImage: "tortoise.fill")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(TransToolsActionButtonStyle())
            .disabled(activeSentence.isEmpty || controller.phase == .recording)

            if controller.phase == .recording {
                Button {
                    Task {
                        await controller.stopRecordingAndAnalyze(
                            referenceText: activeSentence,
                            language: language
                        )
                    }
                } label: {
                    HStack(spacing: 6) {
                        IsolatedAudioMeterView(meter: controller.audioMeter)
                        Text("Dừng & Chấm (\(String(format: "%.1fs", controller.recordingElapsed)))")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.16), in: Capsule())
                    .foregroundStyle(Color.red)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    controller.beginRecording(referenceText: activeSentence, language: language)
                } label: {
                    Label("Nói & Chấm điểm", systemImage: "mic.fill")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true))
                .disabled(activeSentence.isEmpty || controller.phase == .analyzing)
            }

            if controller.learnerAudioURL != nil && controller.phase != .recording {
                Button {
                    controller.toggleLearnerPlayback()
                } label: {
                    Label(controller.isPlayingLearner ? "Dừng phát" : "Nghe lại", systemImage: controller.isPlayingLearner ? "stop.fill" : "play.circle")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(TransToolsActionButtonStyle())
            }

            Spacer()
        }
    }

    @ViewBuilder
    private var statusAndBreakdownSection: some View {
        switch controller.phase {
        case .idle:
            Text("Nhấn \"Nói & Chấm điểm\" để thu âm trực tiếp qua Apple Speech on-device (không gửi audio lên đám mây).")
                .font(.system(size: 11))
                .foregroundStyle(.glassSecondary)

        case .recording:
            HStack(spacing: 8) {
                Circle().fill(Color.red).frame(width: 7, height: 7)
                Text("Đang thu âm... Đọc tự nhiên rồi nhấn Dừng & Chấm.")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.glassSecondary)
            }

        case .analyzing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Đang phân tích phát âm, nhịp điệu & trọng âm...")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.glassSecondary)
            }

        case .error(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.orange)
                if message.contains("System Settings"), let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    Button("Mở Cài đặt Quyền riêng tư") {
                        NSWorkspace.shared.open(settingsURL)
                    }
                    .font(.system(size: 11, weight: .semibold))
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))

        case .ready(let detail):
            scoreBreakdownView(detail)
        }
    }

    private func scoreBreakdownView(_ detail: PronunciationScoreDetail) -> some View {
        let tint: Color = detail.overallScore >= 85 ? .green : (detail.overallScore >= 65 ? .orange : .red)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(detail.overallScore.rounded()))")
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .foregroundStyle(tint)
                    Text("/100")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.glassSecondary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 12) {
                        metricBadge(title: "Âm vị", value: detail.phonemeAccuracy)
                        metricBadge(title: "Nhịp điệu", value: detail.rhythm)
                        metricBadge(title: "Trọng âm", value: detail.stress)
                        if detail.wordsPerMinute > 0 {
                            Text("\(Int(detail.wordsPerMinute)) từ/p")
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.glassSecondary)
                        }
                    }
                    Text(detail.feedback)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary)
                }
            }

            if !detail.wordFeedback.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(detail.wordFeedback) { word in
                            let wordColor: Color = switch word.status {
                            case .matched: .green
                            case .approximated: .orange
                            case .missed, .extra: .red
                            }
                            Text(word.expected)
                                .font(.system(size: 11.5, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(wordColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(wordColor)
                        }
                    }
                }
            }

            if !detail.recognizedText.isEmpty {
                Text("Máy nghe được: “\(detail.recognizedText)”")
                    .font(.system(size: 11))
                    .foregroundStyle(.glassSecondary)
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .background(tint.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 1)
        )
    }

    private func metricBadge(title: String, value: Double) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.glassSecondary)
            Text("\(Int((value * 100).rounded()))%")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(TransToolsTheme.accent)
        }
    }
}

struct ShadowingPracticeSheet: View {
    let language: LearningLanguage
    let dialogue: ScenarioDialogue
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Luyện nói theo tình huống · \(dialogue.speaker)")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button("Đóng") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            ShadowingPracticeCard(
                language: language,
                defaultSentence: dialogue.original,
                defaultReading: dialogue.reading,
                defaultTranslation: dialogue.translation,
                allowCustomInput: true
            )
        }
        .padding(20)
        .frame(width: 560)
    }
}
