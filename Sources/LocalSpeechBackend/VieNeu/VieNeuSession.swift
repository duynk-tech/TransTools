import Foundation

private final class VieNeuCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    private var epoch = UUID()
    func snapshot() -> UUID { lock.lock(); defer { lock.unlock() }; return epoch }
    func invalidate() { lock.lock(); epoch = UUID(); lock.unlock() }
    func check(_ expected: UUID) throws { lock.lock(); let same = epoch == expected; lock.unlock(); if !same { throw CancellationError() } }
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func check() throws { lock.lock(); let cancelled = value; lock.unlock(); if cancelled { throw CancellationError() }; try Task.checkCancellation() }
}

/// ONNX sessions and the mmap pronunciation dictionary live off the main actor.
/// One request at a time; explicit cancellation is checked between graph calls.
/// Stopping or cancelling a read keeps the model warm: only `release()`, memory
/// pressure or the idle timeout unload it, so the next read starts at once.
public actor VieNeuSession {
    public static let shared = VieNeuSession()
    private var model: VieNeuModel?
    private var directory: URL?
    private var active: UUID?
    private var activeEpoch: UUID?
    private var activeIsWarmUp = false
    private var idle: Task<Void, Never>?
    private var idleSeconds: UInt64 = 120
    private nonisolated let cancellation = VieNeuCancellation()
    private var requestCancellation: VieNeuCancellation?
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []
    private var finishWaiters: [CheckedContinuation<Void, Never>] = []
    /// Cancels the read in progress. The loaded model stays warm.
    public nonisolated func stop() { cancellation.invalidate() }
    public func release() async {
        cancellation.invalidate(); requestCancellation?.cancel(); idle?.cancel()
        if active != nil { await withCheckedContinuation { releaseWaiters.append($0) } }
        model = nil; directory = nil
    }
    /// How long an idle model stays loaded (e.g. longer while a meeting reads captions aloud).
    public func keepWarm(seconds: Double) {
        idleSeconds = UInt64(max(10, min(3600, seconds)))
        if active == nil, model != nil { scheduleIdleRelease() }
    }
    public var isLoaded: Bool { model != nil }
    /// Loads the model ahead of the first read and primes the graphs with a short phrase.
    public func prepare(directory: URL, resources: URL, voice: String) async throws {
        guard active == nil, model == nil || self.directory != directory else { return }
        try await synthesize(text: "Chúng ta bắt đầu nhé.", voice: voice, directory: directory, resources: resources, maximumRetries: 0, warmUp: true) { _ in }
    }
    private func scheduleIdleRelease() {
        idle?.cancel()
        let seconds = idleSeconds
        idle = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
            await self?.releaseIfIdle()
        }
    }
    public func synthesize(text: String, voice: String, directory: URL, resources: URL, maximumRetries: Int = 2,
                           emit: @escaping @Sendable ([Float]) async throws -> Void) async throws {
        try await synthesize(text: text, voice: voice, directory: directory, resources: resources, maximumRetries: maximumRetries, warmUp: false, emit: emit)
    }
    private func synthesize(text: String, voice: String, directory: URL, resources: URL, maximumRetries: Int, warmUp: Bool,
                            emit: @escaping @Sendable ([Float]) async throws -> Void) async throws {
        // A newer read replaces a cancelled one or a warm-up: wait for its graph call to return instead of failing.
        while active != nil {
            if warmUp { return }
            let stale = activeIsWarmUp || activeEpoch != cancellation.snapshot() || requestCancellation?.isCancelled == true
            guard stale else { throw vieNeuError("VieNeu đang xử lý một đoạn đọc khác.") }
            requestCancellation?.cancel()
            await withCheckedContinuation { finishWaiters.append($0) }
            try Task.checkCancellation()
        }
        let epoch = cancellation.snapshot()
        let id = UUID(), request = VieNeuCancellation(); active = id; activeEpoch = epoch; activeIsWarmUp = warmUp; requestCancellation = request
        idle?.cancel()
        defer {
            if active == id { active = nil; activeEpoch = nil; activeIsWarmUp = false; requestCancellation = nil }
            if !releaseWaiters.isEmpty {
                model = nil; self.directory = nil
                let waiters = releaseWaiters; releaseWaiters.removeAll()
                waiters.forEach { $0.resume() }
            }
            let waiting = finishWaiters; finishWaiters.removeAll()
            waiting.forEach { $0.resume() }
            if model != nil { scheduleIdleRelease() }
        }
        try await withTaskCancellationHandler(operation: {
            try request.check()
            if model == nil || self.directory != directory {
                model = try VieNeuModel(directory: directory, resources: resources); self.directory = directory
            }
            guard let loaded = model else { throw CancellationError() }
            for attempt in 0...min(2, max(0, maximumRetries)) {
                do {
                    try await loaded.synthesize(text: text, voice: voice, check: { try request.check(); try self.cancellation.check(epoch) }, emit: emit)
                    break
                } catch {
                    // Only retry a capped short phrase: those samples are held
                    // until EOS, so a retry never repeats already-played audio.
                    guard (error as NSError).domain == "VieNeuNative", (error as NSError).code == 2, attempt < maximumRetries else { throw error }
                }
            }
        }, onCancel: { request.cancel() })
    }
    private func releaseIfIdle() { if active == nil { model = nil; directory = nil } }
}
