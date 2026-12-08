import Foundation

/// Collects per-caption timing milestones (data-model.md `CaptionLatency`) and summarizes
/// them per stream. Times are seconds from the start of the session. Stores no text.
struct CaptionLatencyTracker {
    struct Summary: Equatable {
        let count: Int
        let p50: Double
        let p95: Double
    }

    private var entries: [UUID: (role: MeetingStreamRole, latency: CaptionLatency)] = [:]
    /// Caption IDs in the order their speech started, for windowed summaries.
    private var order: [UUID] = []

    mutating func reset() {
        entries.removeAll()
        order.removeAll()
    }

    mutating func speechStarted(id: UUID, role: MeetingStreamRole, at time: Double) {
        guard entries[id] == nil else { return }
        entries[id] = (role, CaptionLatency(speechStartAt: time))
        order.append(id)
    }

    /// Only the first partial counts (SC-002).
    mutating func partialShown(id: UUID, at time: Double) {
        guard var entry = entries[id], entry.latency.firstPartialShownAt == nil else { return }
        entry.latency.firstPartialShownAt = time
        entries[id] = entry
    }

    /// Latest end of recognized speech while the caption is still growing.
    mutating func speechEnded(id: UUID, at time: Double) {
        guard var entry = entries[id] else { return }
        entry.latency.speechEndAt = max(entry.latency.speechEndAt ?? time, time)
        entries[id] = entry
    }

    mutating func finalized(id: UUID, speechEndAt end: Double, at time: Double) {
        guard var entry = entries[id] else { return }
        entry.latency.speechEndAt = end
        entry.latency.finalizedAt = time
        entries[id] = entry
    }

    /// A later translation (after a partial one, or after the source grew) replaces the time.
    mutating func translationShown(id: UUID, at time: Double) {
        guard var entry = entries[id] else { return }
        entry.latency.translationShownAt = time
        entries[id] = entry
    }

    func latency(for id: UUID) -> CaptionLatency? { entries[id]?.latency }

    func translationDelaySummary(for role: MeetingStreamRole, window: Int? = nil) -> Summary? {
        summary(for: role, window: window) { $0.translationDelay }
    }

    func firstPartialDelaySummary(for role: MeetingStreamRole, window: Int? = nil) -> Summary? {
        summary(for: role, window: window) { $0.firstPartialDelay }
    }

    private func summary(for role: MeetingStreamRole, window: Int?, value: (CaptionLatency) -> Double?) -> Summary? {
        var values: [Double] = []
        for id in order.reversed() {
            guard let entry = entries[id], entry.role == role, let measured = value(entry.latency) else { continue }
            values.append(measured)
            if let window, values.count >= window { break }
        }
        guard let p50 = Self.percentile(values, 0.5), let p95 = Self.percentile(values, 0.95) else { return nil }
        return Summary(count: values.count, p50: p50, p95: p95)
    }

    /// Nearest-rank percentile; nil for no values.
    static func percentile(_ values: [Double], _ fraction: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let rank = Int((fraction * Double(sorted.count)).rounded(.up))
        return sorted[min(sorted.count - 1, max(0, rank - 1))]
    }
}
