import Foundation

// MARK: - Monotonic Precision Clock (Immune to Local Clock Skew)

/// Synchronizes against Shopee's HTTP `Date` header using multiple samples + median RTT/2,
/// anchored to monotonic `ProcessInfo.processInfo.systemUptime` so manual device clock changes
/// never drift the sale countdown.
public final class PrecisionClock: @unchecked Sendable {
    public static let shared = PrecisionClock()

    public struct SyncSample: Equatable, Sendable {
        public let serverEpochSeconds: TimeInterval
        public let uptimeSeconds: TimeInterval
        public let rttSeconds: TimeInterval

        public init(serverEpochSeconds: TimeInterval, uptimeSeconds: TimeInterval, rttSeconds: TimeInterval) {
            self.serverEpochSeconds = serverEpochSeconds
            self.uptimeSeconds = uptimeSeconds
            self.rttSeconds = rttSeconds
        }

        /// Estimated `serverEpoch - uptime` anchor.
        public var anchorOffset: TimeInterval {
            serverEpochSeconds - uptimeSeconds
        }
    }

    private let lock = NSLock()
    private var anchorEpochMinusUptime: TimeInterval?
    private var _lastRTTMilliseconds: Int?
    private var _lastSyncedAt: Date?

    public init() {}

    public var isSynced: Bool {
        lock.lock()
        defer { lock.unlock() }
        return anchorEpochMinusUptime != nil
    }

    public var lastRTTMilliseconds: Int? {
        lock.lock()
        defer { lock.unlock() }
        return _lastRTTMilliseconds
    }

    public var lastSyncedAt: Date? {
        lock.lock()
        defer { lock.unlock() }
        return _lastSyncedAt
    }

    /// Current server time computed from monotonic uptime (falls back to `Date()` before first sync).
    public func now(uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Date {
        lock.lock()
        let anchor = anchorEpochMinusUptime
        lock.unlock()
        guard let anchor else { return Date() }
        return Date(timeIntervalSince1970: anchor + uptime)
    }

    public func secondsUntil(_ target: Date, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        target.timeIntervalSince(now(uptime: uptime))
    }

    /// Applies multiple samples using median filtering to reject network jitter spikes.
    @discardableResult
    public func applySamples(_ samples: [SyncSample]) -> Bool {
        let valid = samples.filter { $0.rttSeconds >= 0 && $0.rttSeconds < 5.0 }
        guard !valid.isEmpty else { return false }
        let sortedOffsets = valid.map(\.anchorOffset).sorted()
        let medianOffset = sortedOffsets[sortedOffsets.count / 2]
        let minRTT = valid.map(\.rttSeconds).min() ?? 0

        lock.lock()
        anchorEpochMinusUptime = medianOffset
        _lastRTTMilliseconds = Int(max(1, (minRTT * 1000).rounded()))
        _lastSyncedAt = Date()
        lock.unlock()
        return true
    }

    public static func parseRFC1123Date(_ raw: String) -> Date? {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return fmt.date(from: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Interval ("second-edge") estimation

    /// One HTTP round trip: the server's whole-second `Date` header plus local send/receive uptimes.
    public struct RawDateSample: Equatable, Sendable {
        /// Server epoch seconds as printed in the `Date` header (always a whole second).
        public let headerEpochSecond: TimeInterval
        public let sentUptime: TimeInterval
        public let receivedUptime: TimeInterval

        public init(headerEpochSecond: TimeInterval, sentUptime: TimeInterval, receivedUptime: TimeInterval) {
            self.headerEpochSecond = headerEpochSecond
            self.sentUptime = sentUptime
            self.receivedUptime = receivedUptime
        }

        public var rtt: TimeInterval { receivedUptime - sentUptime }
    }

    public struct AnchorEstimate: Equatable, Sendable {
        /// `serverEpoch - uptime`.
        public let anchor: TimeInterval
        /// Half-width of the feasible interval (seconds); the true anchor lies within ±uncertainty.
        public let uncertainty: TimeInterval
        public let usedIntervalIntersection: Bool
    }

    /// Each sample constrains the anchor: the server stamped second `N` at some uptime `s ∈ [sent, received]`
    /// while its real clock was in `[N, N+1)`, so `anchor ∈ (N - received, N + 1 - sent)`.
    /// Intersecting all samples gives a tight interval once a run of samples straddles a second boundary
    /// (accuracy ≈ RTT instead of the ±500 ms of a single 1-second-resolution header).
    /// Falls back to the median midpoint estimate when the intervals are inconsistent (e.g. CDN edges with skewed clocks).
    public static func estimateAnchor(from samples: [RawDateSample]) -> AnchorEstimate? {
        let valid = samples.filter { $0.rtt >= 0 && $0.rtt < 2.0 }
        guard !valid.isEmpty else { return nil }

        var lower = -Double.infinity
        var upper = Double.infinity
        for s in valid {
            lower = max(lower, s.headerEpochSecond - s.receivedUptime)
            upper = min(upper, s.headerEpochSecond + 1.0 - s.sentUptime)
        }
        if lower <= upper {
            return AnchorEstimate(anchor: (lower + upper) * 0.5, uncertainty: (upper - lower) * 0.5, usedIntervalIntersection: true)
        }

        // Inconsistent constraints: median of per-sample midpoint estimates.
        // The server stamped the header at roughly the round-trip midpoint, so no extra RTT/2 is added.
        let offsets = valid.map { s -> TimeInterval in
            let mid = (s.sentUptime + s.receivedUptime) * 0.5
            return s.headerEpochSecond + 0.5 - mid
        }.sorted()
        let maxRTT = valid.map(\.rtt).max() ?? 0
        return AnchorEstimate(anchor: offsets[offsets.count / 2], uncertainty: 0.5 + maxRTT * 0.5, usedIntervalIntersection: false)
    }

    private var _lastUncertaintyMilliseconds: Int?

    /// Half-width of the last sync's error bound, in milliseconds.
    public var lastUncertaintyMilliseconds: Int? {
        lock.lock()
        defer { lock.unlock() }
        return _lastUncertaintyMilliseconds
    }

    @discardableResult
    public func apply(_ estimate: AnchorEstimate, minRTT: TimeInterval) -> Bool {
        lock.lock()
        anchorEpochMinusUptime = estimate.anchor
        _lastRTTMilliseconds = Int(max(1, (minRTT * 1000).rounded()))
        _lastUncertaintyMilliseconds = Int((estimate.uncertainty * 1000).rounded())
        _lastSyncedAt = Date()
        lock.unlock()
        return true
    }

    /// Dedicated keep-alive session so consecutive samples reuse one TLS connection (small, stable RTT).
    private static let syncSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpMaximumConnectionsPerHost = 1
        cfg.timeoutIntervalForRequest = 3
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: cfg)
    }()

    /// Samples Shopee's HTTP `Date` header back-to-back for at least `duration` seconds (so the run straddles
    /// at least one server second boundary) and applies the interval-intersection estimate.
    public func syncWithShopee(sampleCount: Int = 3, duration: TimeInterval = 1.3, session: URLSession? = nil) async -> Bool {
        guard let url = URL(string: "https://shopee.vn") else { return false }
        let session = session ?? Self.syncSession
        var collected: [RawDateSample] = []
        let begin = ProcessInfo.processInfo.systemUptime
        var attempts = 0
        var failures = 0

        while !Task.isCancelled {
            let elapsed = ProcessInfo.processInfo.systemUptime - begin
            if collected.count >= max(1, sampleCount) && elapsed >= duration { break }
            if attempts >= 80 || failures >= 4 || elapsed > duration + 4 { break }
            attempts += 1

            var req = URLRequest(url: url)
            req.httpMethod = "HEAD"
            req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            req.timeoutInterval = 3.0
            let t0 = ProcessInfo.processInfo.systemUptime
            do {
                let (_, response) = try await session.data(for: req)
                let t1 = ProcessInfo.processInfo.systemUptime
                if let http = response as? HTTPURLResponse,
                   let dateHeader = http.value(forHTTPHeaderField: "Date"),
                   let serverDate = Self.parseRFC1123Date(dateHeader) {
                    collected.append(RawDateSample(
                        headerEpochSecond: serverDate.timeIntervalSince1970.rounded(.down),
                        sentUptime: t0,
                        receivedUptime: t1
                    ))
                } else {
                    failures += 1
                }
            } catch {
                failures += 1
            }
        }

        // The first sample usually includes TLS handshake time; drop it when we have enough others.
        let usable = collected.count > 4 ? Array(collected.dropFirst()) : collected
        guard let estimate = Self.estimateAnchor(from: usable) else { return false }
        let minRTT = usable.map(\.rtt).min() ?? 0
        return apply(estimate, minRTT: minRTT)
    }
}
