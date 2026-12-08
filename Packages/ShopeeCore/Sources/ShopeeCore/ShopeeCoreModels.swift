import Foundation

// MARK: - Text & Money Helpers

public enum ShopeeCoreText {
    /// Lowercases, strips Vietnamese diacritics, and collapses whitespace for resilient matching.
    public static func fold(_ raw: String) -> String {
        let replaced = raw
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        let folded = replaced.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        let collapsed = folded.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.lowercased()
    }

    /// Strips the badge prefix that OCR reads in front of product titles in the Shopee app
    /// ("=8 Xử Lý Mall Nước giặt…" → "Nước giặt…"). Only looks at the first few words.
    public static func cleanProductTitle(_ raw: String) -> String {
        let words = raw.split(separator: " ").map(String.init)
        var cut = -1
        var i = 0
        while i < min(words.count, 7) {
            let w = fold(words[i])
            let next = i + 1 < words.count ? fold(words[i + 1]) : ""
            if ["mall", "live", "thich", "thich+", "xtra"].contains(w) { cut = i }
            if w == "xu" && next == "ly" { cut = i + 1; i += 1 }
            i += 1
        }
        let rest = cut >= 0 ? Array(words.dropFirst(cut + 1)) : words
        let joined = rest.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.count >= 6 ? joined : raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func formatMoney(_ amount: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        let formatted = formatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
        return "₫\(formatted)"
    }

    /// Parses Vietnamese currency amounts like "₫199.000", "199.000đ", "₫50k", "50K".
    public static func parseMoney(in text: String) -> [Int] {
        var results: [Int] = []
        let pattern = #"(?:₫\s*([\d\.,]+)\s*([kK]?)|([\d\.,]+)\s*(?:đ|₫|[kK]\b))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let numRange = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 3)
            guard numRange.location != NSNotFound else { continue }
            let rawNum = ns.substring(with: numRange)
            let fullMatch = ns.substring(with: match.range).lowercased()
            let isK = fullMatch.hasSuffix("k")
            if isK {
                let normalized = rawNum.replacingOccurrences(of: ",", with: ".")
                if let val = Double(normalized), val > 0 {
                    results.append(Int((val * 1000).rounded()))
                }
            } else {
                let digits = rawNum.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
                if let val = Int(digits), val >= 1000 {
                    results.append(val)
                }
            }
        }
        return results
    }
}

// MARK: - Link Helpers

public enum ShopeeCoreLink {
    public static func isShopeeURL(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host?.lowercased() else { return false }
        return host == "shopee.vn" || host.hasSuffix(".shopee.vn") || host == "shp.ee" || host.hasSuffix(".shp.ee")
    }

    public static func extractFirstShopeeURL(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if isShopeeURL(trimmed) { return trimmed }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let ns = raw as NSString
        let matches = detector?.matches(in: raw, range: NSRange(location: 0, length: ns.length)) ?? []
        for match in matches {
            if let url = match.url?.absoluteString, isShopeeURL(url) {
                return url
            }
        }
        return nil
    }

    public static func productIDs(from urlString: String) -> (shopID: String, itemID: String)? {
        let path = URL(string: urlString)?.path ?? urlString
        // Format 1: /product/{shopID}/{itemID}
        if let regex = try? NSRegularExpression(pattern: #"/product/(\d+)/(\d+)"#),
           let m = regex.firstMatch(in: path, range: NSRange(location: 0, length: (path as NSString).length)) {
            let ns = path as NSString
            return (ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)))
        }
        // Format 2: /...-i.{shopID}.{itemID}
        if let regex = try? NSRegularExpression(pattern: #"-i\.(\d+)\.(\d+)"#),
           let m = regex.firstMatch(in: path, range: NSRange(location: 0, length: (path as NSString).length)) {
            let ns = path as NSString
            return (ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)))
        }
        return nil
    }

    /// Link that opens the product page directly in the native Shopee iOS app.
    /// Verified on device (Shopee VN, 2026-11-25): the universal link `https://shopee.vn/product/<shop>/<item>`
    /// lands on the product page, whereas the custom scheme `shopeevn://product/<shop>/<item>` only opens Home.
    public static func nativeAppDeepLink(for urlString: String) -> URL? {
        guard let ids = productIDs(from: urlString) else { return nil }
        return URL(string: "https://shopee.vn/product/\(ids.shopID)/\(ids.itemID)")
    }

    /// Deep link to open Shopee's voucher hub or a custom URL inside the native Shopee iOS app.
    public static func nativeAppVoucherHubURL() -> URL {
        URL(string: "shopeevn://home")!
    }

    /// Resolves Shopee short share links (`https://vn.shp.ee/...` or `https://shp.ee/...`) via HTTP redirect
    /// without needing any WebView, returning the canonical `https://shopee.vn/...-i.{shopID}.{itemID}` URL.
    public static func resolveShortLinkIfNeeded(_ rawURL: String, session: URLSession = .shared) async -> String {
        let extracted = extractFirstShopeeURL(from: rawURL) ?? rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: extracted), let host = url.host?.lowercased() else { return extracted }
        guard host.contains("shp.ee") || productIDs(from: extracted) == nil else { return extracted }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 6.0
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        do {
            let (_, response) = try await session.data(for: req)
            if let finalURL = response.url?.absoluteString, isShopeeURL(finalURL) {
                return finalURL
            }
        } catch {}
        return extracted
    }

    /// Extracts a human-readable product title from a Shopee slug URL such as
    /// `https://shopee.vn/N%C6%B0%E1%BB%9Bc-gi%E1%BA%B7t-OMO-i.26947756.41126509270`.
    public static func titleFromSlug(of urlString: String) -> String? {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let rawPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !rawPath.isEmpty, !rawPath.lowercased().hasPrefix("product/") else { return nil }
        let decoded = rawPath.removingPercentEncoding ?? rawPath
        let stripped: String
        if let range = decoded.range(of: #"-i\.\d+\.\d+$"#, options: .regularExpression) {
            stripped = String(decoded[..<range.lowerBound])
        } else {
            stripped = decoded
        }
        let cleaned = stripped
            .replacingOccurrences(of: "-", with: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return cleaned.count >= 3 ? cleaned : nil
    }
}

public struct ProductVariantGroup: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { ShopeeCoreText.fold(name) }
    public var name: String
    public var options: [String]

    public init(name: String, options: [String]) {
        self.name = name
        self.options = options
    }
}

public struct ShopeeAccountProfile: Codable, Equatable, Sendable {
    public var userID: String
    public var username: String
    public var displayName: String
    public var avatarURL: String

    public init(userID: String = "", username: String = "", displayName: String = "", avatarURL: String = "") {
        self.userID = userID
        self.username = username
        self.displayName = displayName
        self.avatarURL = avatarURL
    }

    public var label: String {
        if !displayName.isEmpty { return displayName }
        if !username.isEmpty { return username }
        if !userID.isEmpty { return "Shopee #\(userID)" }
        return "Đã đăng nhập Shopee"
    }
}

// MARK: - Voucher & Payment Models

public enum VoucherSlot: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case shop
    case platform
    case freeship

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .shop: return "Mã của Shop"
        case .platform: return "Mã Shopee"
        case .freeship: return "FreeShip"
        }
    }
}

public enum CheckoutPaymentMethod: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case cod
    case shopeePay
    case bankTransfer
    case creditCard
    case sPayLater
    case unknown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cod: return "Thanh toán khi nhận hàng (COD)"
        case .shopeePay: return "Ví ShopeePay"
        case .bankTransfer: return "Chuyển khoản ngân hàng"
        case .creditCard: return "Thẻ Tín dụng / Ghi nợ"
        case .sPayLater: return "SPayLater"
        case .unknown: return "Không xác định"
        }
    }

    /// Detects the payment method from the text of the *selected payment row only*.
    /// Fails closed: when the text mentions zero or several different methods (e.g. a promo line
    /// "giảm 10k khi thanh toán bằng ShopeePay" next to COD), the result is `.unknown`.
    public static func detect(from rawText: String) -> CheckoutPaymentMethod {
        let f = ShopeeCoreText.fold(rawText)
        var found = Set<CheckoutPaymentMethod>()
        if f.contains("khi nhan hang") || f.range(of: #"\bcod\b"#, options: .regularExpression) != nil { found.insert(.cod) }
        if f.contains("shopeepay") || f.contains("shopee pay") || f.contains("vi shopee") { found.insert(.shopeePay) }
        if f.contains("spaylater") || f.contains("spay later") { found.insert(.sPayLater) }
        if f.contains("chuyen khoan") || f.contains("napas") || f.contains("ngan hang") { found.insert(.bankTransfer) }
        if f.contains("tin dung") || f.contains("ghi no") || f.contains("visa") || f.contains("mastercard") { found.insert(.creditCard) }
        return found.count == 1 ? found.first! : .unknown
    }
}

public struct VaultVoucher: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var code: String
    public var title: String
    public var slot: VoucherSlot
    public var shopID: String
    public var shopName: String
    public var discountPercent: Int
    public var fixedDiscount: Int
    public var maxDiscount: Int
    public var minSpend: Int
    public var claimURL: String
    public var usableFrom: Date?
    public var expiresAt: Date?
    public var requiredPayment: CheckoutPaymentMethod?
    public var isAppOnly: Bool
    public var isClaimed: Bool
    public var isUsed: Bool
    public var createdAt: Date
    /// Last modification time, used for per-item last-writer-wins sync merging.
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        code: String = "",
        title: String,
        slot: VoucherSlot,
        shopID: String = "",
        shopName: String = "",
        discountPercent: Int = 0,
        fixedDiscount: Int = 0,
        maxDiscount: Int = 0,
        minSpend: Int = 0,
        claimURL: String = "",
        usableFrom: Date? = nil,
        expiresAt: Date? = nil,
        requiredPayment: CheckoutPaymentMethod? = nil,
        isAppOnly: Bool = false,
        isClaimed: Bool = false,
        isUsed: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.code = code
        self.title = title
        self.slot = slot
        self.shopID = shopID
        self.shopName = shopName
        self.discountPercent = discountPercent
        self.fixedDiscount = fixedDiscount
        self.maxDiscount = maxDiscount
        self.minSpend = minSpend
        self.claimURL = claimURL
        self.usableFrom = usableFrom
        self.expiresAt = expiresAt
        self.requiredPayment = requiredPayment
        self.isAppOnly = isAppOnly
        self.isClaimed = isClaimed
        self.isUsed = isUsed
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, code, title, slot, shopID, shopName, discountPercent, fixedDiscount, maxDiscount, minSpend
        case claimURL, usableFrom, expiresAt, requiredPayment, isAppOnly, isClaimed, isUsed, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        slot = try c.decodeIfPresent(VoucherSlot.self, forKey: .slot) ?? .platform
        shopID = try c.decodeIfPresent(String.self, forKey: .shopID) ?? ""
        shopName = try c.decodeIfPresent(String.self, forKey: .shopName) ?? ""
        discountPercent = try c.decodeIfPresent(Int.self, forKey: .discountPercent) ?? 0
        fixedDiscount = try c.decodeIfPresent(Int.self, forKey: .fixedDiscount) ?? 0
        maxDiscount = try c.decodeIfPresent(Int.self, forKey: .maxDiscount) ?? 0
        minSpend = try c.decodeIfPresent(Int.self, forKey: .minSpend) ?? 0
        claimURL = try c.decodeIfPresent(String.self, forKey: .claimURL) ?? ""
        usableFrom = try c.decodeIfPresent(Date.self, forKey: .usableFrom)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        requiredPayment = try c.decodeIfPresent(CheckoutPaymentMethod.self, forKey: .requiredPayment)
        isAppOnly = try c.decodeIfPresent(Bool.self, forKey: .isAppOnly) ?? false
        isClaimed = try c.decodeIfPresent(Bool.self, forKey: .isClaimed) ?? false
        isUsed = try c.decodeIfPresent(Bool.self, forKey: .isUsed) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }

    public func isUsable(at date: Date) -> Bool {
        guard !isUsed else { return false }
        if let from = usableFrom, date < from { return false }
        if let exp = expiresAt, date > exp { return false }
        return true
    }

    /// Estimates savings in VND for a given order subtotal and shipping fee.
    public func estimatedSavings(subtotal: Int, shippingFee: Int = 30_000) -> Int {
        guard subtotal >= minSpend else { return 0 }
        if slot == .freeship {
            let cap = maxDiscount > 0 ? maxDiscount : (fixedDiscount > 0 ? fixedDiscount : shippingFee)
            return min(shippingFee, cap)
        }
        var raw = fixedDiscount
        if discountPercent > 0 {
            let pct = Int((Double(subtotal) * Double(discountPercent) / 100.0).rounded(.down))
            raw = max(raw, pct)
        }
        if maxDiscount > 0 {
            return min(raw, maxDiscount)
        }
        return raw
    }
}

// MARK: - Hunt Task & Audit Log Models

public enum HuntRunStatus: String, Codable, Equatable, Sendable {
    case scheduled
    case preWarming
    case claimingVoucher
    case running
    case needsUserAction
    case dryRunPassed
    case done
    case blockedByRule
    case failed
    case stopped

    public var displayName: String {
        switch self {
        case .scheduled: return "Chờ giờ"
        case .preWarming: return "Chuẩn bị"
        case .claimingVoucher: return "Đang lưu mã"
        case .running: return "Đang săn"
        case .needsUserAction: return "Cần xác minh"
        case .dryRunPassed: return "Chạy thử OK"
        case .done: return "Hoàn tất"
        case .blockedByRule: return "Bị chặn bởi Rule"
        case .failed: return "Lỗi"
        case .stopped: return "Đã dừng"
        }
    }
}

public struct HuntTaskItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var productURL: String
    public var imageURL: String
    public var shopID: String
    public var shopName: String
    public var selectedVariants: [String]
    public var availableVariantGroups: [ProductVariantGroup]
    public var saleTime: Date
    public var voucherClaimURL: String
    public var rules: CheckoutRuleSet
    public var status: HuntRunStatus
    public var enabled: Bool
    public var lastSummary: String
    /// Last modification time (any field, including status), used for per-item sync merging.
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "",
        productURL: String,
        imageURL: String = "",
        shopID: String = "",
        shopName: String = "",
        selectedVariants: [String] = [],
        availableVariantGroups: [ProductVariantGroup] = [],
        saleTime: Date = Date().addingTimeInterval(300),
        voucherClaimURL: String = "",
        rules: CheckoutRuleSet = CheckoutRuleSet(maxTotal: 200_000),
        status: HuntRunStatus = .scheduled,
        enabled: Bool = true,
        lastSummary: String = "",
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.productURL = productURL
        self.imageURL = imageURL
        self.shopID = shopID
        self.shopName = shopName
        self.selectedVariants = selectedVariants
        self.availableVariantGroups = availableVariantGroups
        self.saleTime = saleTime
        self.voucherClaimURL = voucherClaimURL
        self.rules = rules
        self.status = status
        self.enabled = enabled
        self.lastSummary = lastSummary
        self.updatedAt = updatedAt
    }

    /// Marks the item as modified now so that sync merges prefer this copy.
    public mutating func touch(_ date: Date = Date()) {
        updatedAt = date
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        productURL = try c.decode(String.self, forKey: .productURL)
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL) ?? ""
        shopID = try c.decodeIfPresent(String.self, forKey: .shopID) ?? ""
        shopName = try c.decodeIfPresent(String.self, forKey: .shopName) ?? ""
        selectedVariants = try c.decodeIfPresent([String].self, forKey: .selectedVariants) ?? []
        availableVariantGroups = try c.decodeIfPresent([ProductVariantGroup].self, forKey: .availableVariantGroups) ?? []
        saleTime = try c.decodeIfPresent(Date.self, forKey: .saleTime) ?? Date().addingTimeInterval(300)
        voucherClaimURL = try c.decodeIfPresent(String.self, forKey: .voucherClaimURL) ?? ""
        rules = try c.decodeIfPresent(CheckoutRuleSet.self, forKey: .rules) ?? CheckoutRuleSet(maxTotal: 200_000)
        status = try c.decodeIfPresent(HuntRunStatus.self, forKey: .status) ?? .scheduled
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        lastSummary = try c.decodeIfPresent(String.self, forKey: .lastSummary) ?? ""
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }
}

public struct HuntAuditEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var taskID: UUID?
    public var taskTitle: String
    public var phase: String
    public var outcome: HuntRunStatus
    public var message: String
    public var observedTotal: Int?
    public var appliedVouchers: [String]
    public var ruleViolations: [String]

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        taskID: UUID? = nil,
        taskTitle: String,
        phase: String,
        outcome: HuntRunStatus,
        message: String,
        observedTotal: Int? = nil,
        appliedVouchers: [String] = [],
        ruleViolations: [String] = []
    ) {
        self.id = id
        self.timestamp = timestamp
        self.taskID = taskID
        self.taskTitle = taskTitle
        self.phase = phase
        self.outcome = outcome
        self.message = message
        self.observedTotal = observedTotal
        self.appliedVouchers = appliedVouchers
        self.ruleViolations = ruleViolations
    }
}
