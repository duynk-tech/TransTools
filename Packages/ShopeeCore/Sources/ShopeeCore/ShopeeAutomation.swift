import CryptoKit
import Foundation

// MARK: - Hunt Schedule Policy (pure, testable)

/// Timeline of an automatic hunt, relative to `saleTime` (server clock):
///
///     T-180s  warm up device   (start WebDriverAgent if it is not reachable)
///     T-60s   prepare          (clock sync, resolve link, WDA session/settings, lock check)
///     T-15s   open product     (deep link, dismiss popups, stay on the page)
///     T-1.5s  refresh loop     (pull-to-refresh until the buy CTA appears, then go)
///     T+45s   give up
///
/// A task whose sale time passed more than `maxLateness` ago (Mac asleep/off) is reported as missed
/// instead of firing hours late.
public enum HuntSchedulePolicy {
    public static let deviceWarmupLead: TimeInterval = 180
    public static let prepareLead: TimeInterval = 60
    public static let openProductLead: TimeInterval = 15
    public static let refreshLead: TimeInterval = 1.5
    public static let huntWindowAfterSale: TimeInterval = 45
    public static let maxLateness: TimeInterval = 120
    /// Hold a "no App Nap / no idle sleep" activity this long before a scheduled hunt.
    public static let keepAwakeLead: TimeInterval = 600

    public enum Decision: Equatable, Sendable {
        case idle
        case warmUpDevice
        case startHunt
        case missed
    }

    public static func decide(saleTime: Date, now: Date) -> Decision {
        let untilSale = saleTime.timeIntervalSince(now)
        if untilSale < -maxLateness { return .missed }
        if untilSale <= prepareLead { return .startHunt }
        if untilSale <= deviceWarmupLead { return .warmUpDevice }
        return .idle
    }

    public static func needsKeepAwake(saleTimes: [Date], now: Date) -> Bool {
        saleTimes.contains { t in
            let d = t.timeIntervalSince(now)
            return d <= keepAwakeLead && d >= -maxLateness
        }
    }

    /// Absolute deadline of the closed-loop hunt.
    public static func huntDeadline(saleTime: Date, startedAt: Date, honorSchedule: Bool) -> Date {
        let base = honorSchedule ? max(saleTime, startedAt) : startedAt
        return base.addingTimeInterval(huntWindowAfterSale)
    }
}

// MARK: - LAN (Wi-Fi) Control Protocol between the iPhone app and the Mac runner

public enum ShopeeLAN {
    /// Bonjour service advertised by the Mac runner.
    public static let serviceType = "_sanshopee._tcp"
    public static let protocolVersion = 1
    public static let pairingKeychainAccount = "lan-pairing-code"

    /// Random 6-digit pairing code shown on the Mac and typed once on the iPhone.
    public static func makePairingCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }

    public static func makeNonce() -> String {
        (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    /// HMAC-SHA256(pairingCode, nonce): proves knowledge of the code without sending it over the network.
    public static func proof(pairingCode: String, nonce: String) -> String {
        let key = SymmetricKey(data: Data(pairingCode.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data("sanshopee-v1:\(nonce)".utf8), using: key)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    /// Constant-time comparison of two proofs.
    public static func proofsMatch(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}

public struct LANHello: Codable, Equatable, Sendable {
    public var deviceName: String
    public var proof: String
    /// The iPhone's Wi-Fi IPv4 address, used by the Mac to reach WebDriverAgent wirelessly (`http://ip:8100`).
    public var wifiIPv4: String?
    public var protocolVersion: Int

    public init(deviceName: String, proof: String, wifiIPv4: String?, protocolVersion: Int = ShopeeLAN.protocolVersion) {
        self.deviceName = deviceName
        self.proof = proof
        self.wifiIPv4 = wifiIPv4
        self.protocolVersion = protocolVersion
    }
}

/// Messages sent iPhone → Mac.
public enum LANClientMessage: Codable, Equatable, Sendable {
    case hello(LANHello)
    case upsertTask(HuntTaskItem)
    case deleteTask(UUID)
    case upsertVoucher(VaultVoucher)
    case deleteVoucher(UUID)
    case runNow(taskID: UUID, dryRun: Bool?)
    case stop
    case requestState
    case ping
}

/// Snapshot of the Mac runner pushed to every authenticated iPhone whenever something changes.
public struct LANMacState: Codable, Equatable, Sendable {
    public var macName: String
    public var tasks: [HuntTaskItem]
    public var vouchers: [VaultVoucher]
    public var auditLogs: [HuntAuditEntry]
    public var runningTaskID: UUID?
    public var liveStatus: String
    public var wdaReady: Bool
    public var wdaEndpoint: String
    public var clockSynced: Bool
    public var clockUncertaintyMs: Int?
    public var autoStartWDA: Bool
    public var sentAt: Date

    public init(
        macName: String,
        tasks: [HuntTaskItem],
        vouchers: [VaultVoucher],
        auditLogs: [HuntAuditEntry],
        runningTaskID: UUID?,
        liveStatus: String,
        wdaReady: Bool,
        wdaEndpoint: String,
        clockSynced: Bool,
        clockUncertaintyMs: Int?,
        autoStartWDA: Bool,
        sentAt: Date = Date()
    ) {
        self.macName = macName
        self.tasks = tasks
        self.vouchers = vouchers
        self.auditLogs = auditLogs
        self.runningTaskID = runningTaskID
        self.liveStatus = liveStatus
        self.wdaReady = wdaReady
        self.wdaEndpoint = wdaEndpoint
        self.clockSynced = clockSynced
        self.clockUncertaintyMs = clockUncertaintyMs
        self.autoStartWDA = autoStartWDA
        self.sentAt = sentAt
    }
}

/// Messages sent Mac → iPhone.
public enum LANServerMessage: Codable, Equatable, Sendable {
    case challenge(nonce: String, macName: String, protocolVersion: Int)
    case welcome(macName: String)
    case rejected(reason: String)
    case state(LANMacState)
    case ack(commandID: UUID, ok: Bool, message: String)
    case pong
}

public struct LANEnvelope<Body: Codable & Sendable>: Codable, Sendable {
    public var id: UUID
    public var body: Body

    public init(id: UUID = UUID(), body: Body) {
        self.id = id
        self.body = body
    }
}

/// Length-prefixed JSON framing: `[UInt32 big-endian length][JSON bytes]`.
public enum LANFrameCodec {
    public static let maxFrameBytes = 8 * 1024 * 1024

    public enum FrameError: Error, Equatable {
        case frameTooLarge(Int)
    }

    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let json = try encoder.encode(value)
        var len = UInt32(json.count).bigEndian
        var out = Data(bytes: &len, count: 4)
        out.append(json)
        return out
    }

    public static func decode<T: Decodable>(_ type: T.Type, from frame: Data) throws -> T {
        try decoder.decode(type, from: frame)
    }

    /// Incremental stream splitter; feed raw TCP chunks, get complete JSON frames back.
    public struct StreamBuffer: Sendable {
        private var buffer = Data()

        public init() {}

        public mutating func append(_ chunk: Data) throws -> [Data] {
            buffer.append(chunk)
            var frames: [Data] = []
            while buffer.count >= 4 {
                let start = buffer.startIndex
                let len = buffer[start..<start + 4].reduce(0) { ($0 << 8) | Int($1) }
                guard len <= LANFrameCodec.maxFrameBytes else { throw FrameError.frameTooLarge(len) }
                guard buffer.count >= 4 + len else { break }
                frames.append(Data(buffer[(start + 4)..<(start + 4 + len)]))
                buffer = Data(buffer[(start + 4 + len)...])
            }
            return frames
        }
    }
}

// MARK: - Voucher drop hunting (Shopee app "Mã giảm giá" screen)

/// Daily voucher drops (Shopee VN usually releases codes at 9:00, 12:00, 15:00, 18:00 local time).
public struct VoucherHuntPlan: Codable, Equatable, Sendable {
    public var enabled: Bool
    /// Minutes after midnight, Vietnam time (UTC+7).
    public var dropMinutes: [Int]
    /// Link that opens the voucher screen inside the Shopee app.
    public var screenURL: String
    /// Open the screen this many seconds before the drop.
    public var leadSeconds: Double
    /// Keep refreshing and tapping "Lưu" this long after the drop.
    public var burstSeconds: Double
    public var lastRunDrop: Date?

    public static let defaultScreenURL = "https://shopee.vn/m/ma-giam-gia"
    public static let vietnam = TimeZone(secondsFromGMT: 7 * 3600)!

    public init(
        enabled: Bool = false,
        dropMinutes: [Int] = [9 * 60, 12 * 60, 15 * 60, 18 * 60],
        screenURL: String = VoucherHuntPlan.defaultScreenURL,
        leadSeconds: Double = 20,
        burstSeconds: Double = 25,
        lastRunDrop: Date? = nil
    ) {
        self.enabled = enabled
        self.dropMinutes = dropMinutes
        self.screenURL = screenURL
        self.leadSeconds = leadSeconds
        self.burstSeconds = burstSeconds
        self.lastRunDrop = lastRunDrop
    }

    /// Next drop strictly after `now - burstSeconds` (so a drop in progress is still returned), skipping `lastRunDrop`.
    public func nextDrop(after now: Date) -> Date? {
        guard !dropMinutes.isEmpty else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Self.vietnam
        let startOfDay = cal.startOfDay(for: now)
        var candidates: [Date] = []
        for dayOffset in 0...1 {
            guard let day = cal.date(byAdding: .day, value: dayOffset, to: startOfDay) else { continue }
            for m in dropMinutes.sorted() {
                candidates.append(day.addingTimeInterval(TimeInterval(m * 60)))
            }
        }
        return candidates.first { $0 > now.addingTimeInterval(-burstSeconds) && $0 != lastRunDrop }
    }

    public static func label(minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}

/// Finds claimable "Lưu" buttons and the voucher text on the same card.
public enum ShopeeVoucherScreenParser {
    public struct Claimable: Equatable, Sendable {
        public let button: ScreenTextBox
        public let title: String
    }

    /// Supports both layouts seen in the Shopee app: full-width cards (button at the right, text on its left)
    /// and the 2-column "Siêu Voucher" grid (button at the bottom of each card, text above it in the same column).
    public static func claimables(in boxes: [ScreenTextBox]) -> [Claimable] {
        boxes
            .filter { ($0.folded == "luu" || $0.folded == "luu ma") && $0.center.x > 0.12 && $0.center.y > 0.1 && $0.center.y < 0.95 }
            .sorted { abs($0.center.y - $1.center.y) < 0.012 ? $0.center.x < $1.center.x : $0.center.y < $1.center.y }
            .map { button in
                let others = boxes.filter { $0 != button && !$0.folded.hasPrefix("luu") }
                // 1. Text on the same row, left of the button (full-width card).
                var parts = others.filter { $0.frame.maxX <= button.frame.minX + 0.01 && abs($0.center.y - button.center.y) < 0.04 && button.center.x > 0.6 }
                // 2. Otherwise text just above the button in the same column (grid card).
                if parts.isEmpty {
                    parts = others.filter {
                        $0.center.y < button.center.y && $0.center.y > button.center.y - 0.09 && abs($0.center.x - button.center.x) < 0.22
                    }
                }
                let title = parts
                    .sorted { abs($0.center.y - $1.center.y) < 0.012 ? $0.center.x < $1.center.x : $0.center.y < $1.center.y }
                    .map(\.text)
                    .joined(separator: " ")
                return Claimable(button: button, title: title)
            }
    }
}

// MARK: - Variant sheet reader (replaces the old web inspector)

public enum ShopeeVariantSheetParser {
    /// Group headers seen in Shopee's variant sheet ("Phân loại", "Màu sắc", "Kích cỡ", "Size", …), each followed
    /// by rows of option chips, until "Số lượng".
    public static func groups(in boxes: [ScreenTextBox]) -> [ProductVariantGroup] {
        let qtyY = boxes.first { $0.folded.hasPrefix("so luong") }?.center.y ?? 0.85
        let headerWords = ["phan loai", "mau sac", "mau", "kich co", "kich thuoc", "size", "loai", "dung tich", "trong luong", "phien ban"]
        let headers = boxes
            .filter { b in b.center.y < qtyY && b.frame.minX < 0.1 && headerWords.contains { b.folded == $0 || b.folded.hasPrefix($0 + " ") || b.folded.hasPrefix($0 + ":") } }
            .sorted { $0.center.y < $1.center.y }
        var out: [ProductVariantGroup] = []
        for (i, h) in headers.enumerated() {
            let endY = i + 1 < headers.count ? headers[i + 1].center.y : qtyY
            let options = boxes
                .filter { $0.center.y > h.center.y + 0.01 && $0.center.y < endY - 0.005 && !$0.folded.isEmpty && $0.folded.count <= 40 && ShopeeCoreText.parseMoney(in: $0.text).isEmpty }
                // Same visual row (|Δy| < 0.012) → left to right.
                .sorted { a, b in abs(a.center.y - b.center.y) < 0.012 ? a.center.x < b.center.x : a.center.y < b.center.y }
                .map(\.text)
            if !options.isEmpty {
                out.append(ProductVariantGroup(name: h.text.trimmingCharacters(in: CharacterSet(charactersIn: ": ")), options: options))
            }
        }
        return out
    }
}

// MARK: - "Mở bán vào 06 Thg 11, 07:00" → sale time

public enum ShopeeSaleTimeParser {
    /// Parses Shopee's Vietnamese pre-sale banner (e.g. "Mở bán vào 06 Thg 11, 07:00") in Vietnam time.
    /// The year is the current one, or next year if that date already passed.
    public static func saleTime(in boxes: [ScreenTextBox], now: Date = Date()) -> Date? {
        let text = boxes.map(\.folded).joined(separator: " ")
        let pattern = #"mo ban (?:vao|luc)\s*(\d{1,2})\s*thg\s*(\d{1,2}),?\s*(\d{1,2}):(\d{2})"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func g(_ i: Int) -> Int? { Range(m.range(at: i), in: text).flatMap { Int(text[$0]) } }
        guard let day = g(1), let month = g(2), let hour = g(3), let minute = g(4),
              (1...31).contains(day), (1...12).contains(month), hour < 24, minute < 60 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = VoucherHuntPlan.vietnam
        let year = cal.component(.year, from: now)
        guard var date = cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) else { return nil }
        if date < now.addingTimeInterval(-86_400) {
            date = cal.date(byAdding: .year, value: 1, to: date) ?? date
        }
        return date
    }
}
