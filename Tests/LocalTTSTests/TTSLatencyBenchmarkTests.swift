import XCTest
import AVFoundation
@testable import TransTools
@testable import LocalSpeechBackend

/// Opt-in first-audio latency benchmark for Vietnamese read-aloud. Never downloads models.
/// `TRANSTOOLS_TTS_BENCH=1 swift test --skip-build --filter TTSLatencyBenchmarkTests 2>&1 | grep BENCH`
/// Set TRANSTOOLS_TTS_BENCH_ONLINE=1 as well to include the Edge voice (sends sample sentences only).
/// "cold" = model unloaded before the read: before this change every app read was cold, because
/// stopping or interrupting speech unloaded the VieNeu model.
final class TTSLatencyBenchmarkTests: XCTestCase {
    static let meeting = "Chúng ta sẽ bắt đầu cuộc họp ngay bây giờ."
    static let meetingLong = "Tuy nhiên, chúng ta cần hoàn thành báo cáo quý trước thứ sáu, sau đó gửi cho khách hàng để họ xem xét và phản hồi sớm nhất có thể."
    static let preview = "Xin chào, cùng học ngôn ngữ với Trans Tools nhé."
    static let voice = "Hải Đăng"

    private func gate() throws {
        guard ProcessInfo.processInfo.environment["TRANSTOOLS_TTS_BENCH"] == "1" else { throw XCTSkip("Opt-in latency benchmark") }
    }
    private static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    private static func ms(since start: UInt64) -> Int { Int((now() - start) / 1_000_000) }
    private func log(_ line: String) { print("[BENCH] " + line) }

    func testLeadingClauseSplit() {
        XCTAssertEqual(TTSEngineRouter.splitLeadingClause(Self.meetingLong),
                       ["Tuy nhiên, chúng ta cần hoàn thành báo cáo quý trước thứ sáu,", "sau đó gửi cho khách hàng để họ xem xét và phản hồi sớm nhất có thể."])
        XCTAssertEqual(TTSEngineRouter.splitLeadingClause(Self.meeting), [Self.meeting])
        XCTAssertEqual(TTSEngineRouter.splitLeadingClause("Giá là 3,5 triệu đồng cho mỗi gói dịch vụ hằng tháng của công ty."), ["Giá là 3,5 triệu đồng cho mỗi gói dịch vụ hằng tháng của công ty."])
        XCTAssertEqual(TTSEngineRouter.splitLeadingClause("Chúng tôi đã xem xét kỹ lưỡng, nhưng chưa xong."), ["Chúng tôi đã xem xét kỹ lưỡng, nhưng chưa xong."])
    }

    // MARK: VieNeu (native ONNX)

    func testVieNeuSessionFirstPacket() async throws {
        try gate()
        guard ExternalTTSModel.vieneu.isInstalled else { throw XCTSkip("VieNeu not installed") }
        let directory = ExternalTTSModel.vieneu.directory, resources = NativeVieNeu.resources
        let clause = TTSEngineRouter.splitLeadingClause(Self.meetingLong)[0]
        await VieNeuSession.shared.release()
        for (label, text) in [("cold.meeting", Self.meeting), ("warm.meeting", Self.meeting), ("warm.meetingLong.whole", Self.meetingLong),
                              ("warm.meetingLong.firstClause", clause), ("warm.preview", Self.preview)] {
            let start = Self.now()
            let first = FirstMark()
            try await VieNeuSession.shared.synthesize(text: text, voice: Self.voice, directory: directory, resources: resources) { first.mark($0.count) }
            log("vieneu.session.\(label) firstPacket ms=\(first.elapsed(since: start)) total ms=\(Self.ms(since: start)) audio ms=\(first.totalSamples * 1000 / 48000)")
        }
        await VieNeuSession.shared.release()
    }

    @MainActor
    func testVieNeuRouterFirstAudio() async throws {
        try gate()
        guard ExternalTTSModel.vieneu.isInstalled else { throw XCTSkip("VieNeu not installed") }
        // As during meeting read-aloud: a memory-pressure warning does not unload the model.
        OfflineVoiceResidency.setMeetingReadAloud(true); defer { OfflineVoiceResidency.setMeetingReadAloud(false) }
        for (label, text) in [("meeting", Self.meeting), ("meetingLong", Self.meetingLong), ("preview", Self.preview)] {
            await VieNeuSession.shared.release()
            try await routerFirstAudio(engine: .vieneu, label: "vieneu.router.cold(before: every read).\(label)", text: text)
            try await routerFirstAudio(engine: .vieneu, label: "vieneu.router.warm.\(label)", text: text)
        }
        // Settings opened / meeting started: prewarm runs before the first read.
        await VieNeuSession.shared.release()
        let warm = Self.now()
        await NativeVieNeu.shared.prewarm(voice: Self.voice)
        log("vieneu.prewarm(background) ms=\(Self.ms(since: warm))")
        try await routerFirstAudio(engine: .vieneu, label: "vieneu.router.afterPrewarm.preview", text: Self.preview)
        try await routerFirstAudio(engine: .vieneu, label: "vieneu.router.warm.manualVerified", text: Self.meeting, verify: true)
        // Interrupting a read must keep the model warm and not fail the next read.
        let interrupted = Task { @MainActor in try await TTSEngineRouter.shared.synthesizeAndPlay(text: Self.meetingLong, language: "vi-VN", options: TTSOptions(rate: 0.44, volume: 0.02), engine: .vieneu) }
        try await Task.sleep(nanoseconds: 700_000_000)
        TTSEngineRouter.shared.stop(); interrupted.cancel()
        try await routerFirstAudio(engine: .vieneu, label: "vieneu.router.afterInterrupt.meeting", text: Self.meeting)
        await VieNeuSession.shared.release()
    }

    // MARK: Supertonic 3

    func testSupertonicSession() async throws {
        try gate()
        guard LocalTTSModelManager.isModelFileInstalled() else { throw XCTSkip("Supertonic not installed") }
        let directory = LocalTTSModelManager.defaultActiveModelDirectory
        let clause = TTSEngineRouter.splitLeadingClause(Self.meetingLong)[0]
        await SupertonicSession.shared.release()
        let load = Self.now()
        try await SupertonicSession.shared.prepare(directory: directory)
        log("supertonic.prepare(cold) ms=\(Self.ms(since: load))")
        for (label, text) in [("warm.meeting", Self.meeting), ("warm.meetingLong.whole", Self.meetingLong), ("warm.meetingLong.firstClause", clause), ("warm.preview", Self.preview)] {
            let start = Self.now()
            let output = try await SupertonicSession.shared.synthesize(text: text, language: "vi", directory: directory, speed: 1)
            log("supertonic.session.\(label) total ms=\(Self.ms(since: start)) audio ms=\(output.samples.count * 1000 / output.sampleRate)")
        }
        await SupertonicSession.shared.release()
    }

    @MainActor
    func testSupertonicRouterFirstAudio() async throws {
        try gate()
        guard LocalTTSModelManager.isModelFileInstalled() else { throw XCTSkip("Supertonic not installed") }
        OfflineVoiceResidency.setMeetingReadAloud(true); defer { OfflineVoiceResidency.setMeetingReadAloud(false) }
        for (label, text) in [("meeting", Self.meeting), ("meetingLong", Self.meetingLong), ("preview", Self.preview)] {
            await SupertonicSession.shared.release()
            try await routerFirstAudio(engine: .local, label: "supertonic.router.cold.\(label)", text: text)
            try await routerFirstAudio(engine: .local, label: "supertonic.router.warm.\(label)", text: text)
        }
        await SupertonicSession.shared.release()
        let warm = Self.now()
        try await LocalTTSSession.shared.warmUpIfNeeded(language: "vi-VN")
        log("supertonic.prewarm(background) ms=\(Self.ms(since: warm))")
        try await routerFirstAudio(engine: .local, label: "supertonic.router.afterPrewarm.meeting", text: Self.meeting)
        await SupertonicSession.shared.release()
    }

    // MARK: Edge (online)

    func testEdgeFirstAudio() async throws {
        try gate()
        guard ProcessInfo.processInfo.environment["TRANSTOOLS_TTS_BENCH_ONLINE"] == "1" else { throw XCTSkip("Online benchmark is opt-in") }
        for attempt in 1...2 {
            // A unique suffix bypasses the cache so this measures a real network request.
            let text = Self.meeting + " Lần \(Int.random(in: 1000...9999))."
            let start = Self.now()
            do {
                let data = try await EdgeTTSService.shared.synthesize(text: text, locale: "vi-VN", rateModifier: 1)
                log("edge.attempt\(attempt) ok wholeFile ms=\(Self.ms(since: start)) bytes=\(data.count)")
            } catch {
                log("edge.attempt\(attempt) failed after ms=\(Self.ms(since: start)) -> system fallback (\((error as NSError).domain) \((error as NSError).code))")
            }
        }
    }

    // MARK: System voice

    @MainActor
    func testSystemFirstAudio() async throws {
        try gate()
        for (label, text) in [("first", Self.meeting), ("warm", Self.preview)] {
            let synthesizer = AVSpeechSynthesizer()
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = TTSService.shared.bestVoice(for: "vi-VN")
            let start = Self.now()
            let first = FirstMark()
            let done = expectation(description: label)
            var finished = false
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength > 0 { first.mark(Int(pcm.frameLength)) }
                if pcm.frameLength == 0, !finished { finished = true; done.fulfill() }
            }
            await fulfillment(of: [done], timeout: 20)
            log("system.\(label) voice=\(utterance.voice?.identifier ?? "-") firstBuffer ms=\(first.elapsed(since: start)) (+preUtteranceDelay 60)")
        }
    }

    // MARK: Helpers

    @MainActor
    private func routerFirstAudio(engine: LanguageVoiceEngine, label: String, text: String, verify: Bool = false) async throws {
        TTSEngineRouter.shared.stop()
        var options = TTSOptions(rate: 0.44, volume: 0.02)
        options.verifyBeforePlayback = verify
        let start = Self.now()
        var firstAudio: Int?
        let watcher = Task { @MainActor in
            while !Task.isCancelled {
                if TTSAudioPlayer.shared.isPlaying { firstAudio = Self.ms(since: start); return }
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
        }
        let finished = expectation(description: label)
        _ = try await TTSEngineRouter.shared.synthesizeAndPlay(text: text, language: "vi-VN", options: options, engine: engine, onComplete: { finished.fulfill() })
        await fulfillment(of: [finished], timeout: 60)
        watcher.cancel()
        log("\(label) firstAudio ms=\(firstAudio.map(String.init) ?? "-") finished ms=\(Self.ms(since: start))")
        TTSEngineRouter.shared.stop()
    }
}

private final class FirstMark: @unchecked Sendable {
    private let lock = NSLock()
    private var at: UInt64?
    private(set) var totalSamples = 0
    func mark(_ count: Int) {
        lock.lock(); defer { lock.unlock() }
        totalSamples += count
        if at == nil { at = DispatchTime.now().uptimeNanoseconds }
    }
    func elapsed(since start: UInt64) -> String {
        lock.lock(); defer { lock.unlock() }
        return at.map { String(($0 - start) / 1_000_000) } ?? "-"
    }
}
