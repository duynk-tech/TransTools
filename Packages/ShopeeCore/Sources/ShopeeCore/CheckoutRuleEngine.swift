import Foundation

// MARK: - Checkout Rule Engine

public struct CheckoutRuleSet: Codable, Equatable, Sendable {
    /// Mandatory (> 0): Final payable total must be <= maxTotal.
    public var maxTotal: Int
    /// Optional minimum discount amount in VND (subtotal + shipping - finalTotal >= minDiscountAmount).
    public var minDiscountAmount: Int?
    /// Optional minimum discount percent relative to original subtotal (0...100).
    public var minDiscountPercent: Double?
    /// Optional maximum acceptable shipping fee in VND (e.g. 0 for strict FreeShip).
    public var maxShippingFee: Int?
    /// Allowed payment methods. Defaults to COD only for safety.
    public var allowedPaymentMethods: Set<CheckoutPaymentMethod>
    /// Voucher slots that MUST be applied before ordering.
    public var requiredVoucherSlots: Set<VoucherSlot>
    /// Require the observed checkout variant label to match expected variants.
    public var requireExactVariant: Bool
    /// Expected item quantity to guard against stale items accumulating in cart.
    public var expectedQuantity: Int
    /// Optional keyword that must appear in the delivery address.
    public var requiredAddressKeyword: String?
    /// Guard against Shopee auto-toggling Shopee Coins unexpectedly.
    public var allowShopeeCoins: Bool
    /// Safety switch: when true, stops right before pressing "Đặt hàng".
    public var dryRun: Bool
    /// When only price rules fail at checkout: go back, refresh, re-pick the best vouchers and re-check,
    /// up to this many times (nil = default 6, 0 = never).
    public var priceRetryLimit: Int?

    public static let defaultPriceRetryLimit = 6
    public var effectivePriceRetryLimit: Int { max(0, priceRetryLimit ?? Self.defaultPriceRetryLimit) }

    public init(
        maxTotal: Int,
        minDiscountAmount: Int? = nil,
        minDiscountPercent: Double? = nil,
        maxShippingFee: Int? = nil,
        allowedPaymentMethods: Set<CheckoutPaymentMethod> = [.cod],
        requiredVoucherSlots: Set<VoucherSlot> = [],
        requireExactVariant: Bool = true,
        expectedQuantity: Int = 1,
        requiredAddressKeyword: String? = nil,
        allowShopeeCoins: Bool = false,
        dryRun: Bool = true,
        priceRetryLimit: Int? = nil
    ) {
        self.maxTotal = maxTotal
        self.minDiscountAmount = minDiscountAmount
        self.minDiscountPercent = minDiscountPercent
        self.maxShippingFee = maxShippingFee
        self.allowedPaymentMethods = allowedPaymentMethods
        self.requiredVoucherSlots = requiredVoucherSlots
        self.requireExactVariant = requireExactVariant
        self.expectedQuantity = expectedQuantity
        self.requiredAddressKeyword = requiredAddressKeyword
        self.allowShopeeCoins = allowShopeeCoins
        self.dryRun = dryRun
        self.priceRetryLimit = priceRetryLimit
    }
}

public struct CheckoutSnapshot: Codable, Equatable, Sendable {
    public var subtotal: Int?
    public var shippingFee: Int?
    public var voucherDiscount: Int?
    public var finalTotal: Int?
    public var paymentMethod: CheckoutPaymentMethod
    public var appliedVoucherSlots: Set<VoucherSlot>
    public var appliedVoucherTitles: [String]
    public var variantLabel: String
    public var quantity: Int?
    public var addressText: String
    public var usesShopeeCoins: Bool

    public init(
        subtotal: Int? = nil,
        shippingFee: Int? = nil,
        voucherDiscount: Int? = nil,
        finalTotal: Int? = nil,
        paymentMethod: CheckoutPaymentMethod = .unknown,
        appliedVoucherSlots: Set<VoucherSlot> = [],
        appliedVoucherTitles: [String] = [],
        variantLabel: String = "",
        quantity: Int? = nil,
        addressText: String = "",
        usesShopeeCoins: Bool = false
    ) {
        self.subtotal = subtotal
        self.shippingFee = shippingFee
        self.voucherDiscount = voucherDiscount
        self.finalTotal = finalTotal
        self.paymentMethod = paymentMethod
        self.appliedVoucherSlots = appliedVoucherSlots
        self.appliedVoucherTitles = appliedVoucherTitles
        self.variantLabel = variantLabel
        self.quantity = quantity
        self.addressText = addressText
        self.usesShopeeCoins = usesShopeeCoins
    }

    public var effectiveDiscount: Int {
        if let explicit = voucherDiscount, explicit >= 0 {
            return explicit
        }
        if let sub = subtotal, let total = finalTotal {
            let ship = shippingFee ?? 0
            return max(0, (sub + ship) - total)
        }
        return 0
    }
}

public enum RuleViolation: Equatable, Sendable {
    case missingMaxTotal
    case unreadableTotal
    case exceedsMaxTotal(observed: Int, maxTotal: Int)
    case insufficientDiscountAmount(observed: Int, minimum: Int)
    case insufficientDiscountPercent(observed: Double, minimum: Double)
    case shippingTooHigh(observed: Int, maxShipping: Int)
    case disallowedPayment(observed: CheckoutPaymentMethod, allowed: Set<CheckoutPaymentMethod>)
    case missingRequiredVoucherSlot(VoucherSlot)
    case variantMismatch(observed: String, expected: [String])
    case quantityMismatch(observed: Int?, expected: Int)
    case addressMismatch(keyword: String)
    case unexpectedShopeeCoins

    public var message: String {
        switch self {
        case .missingMaxTotal:
            return "Chưa đặt giá trần (maxTotal phải > 0)"
        case .unreadableTotal:
            return "Không đọc được Tổng thanh toán trên màn hình"
        case let .exceedsMaxTotal(observed, maxTotal):
            return "Tổng \(ShopeeCoreText.formatMoney(observed)) vượt giá trần \(ShopeeCoreText.formatMoney(maxTotal))"
        case let .insufficientDiscountAmount(observed, minimum):
            return "Mức giảm \(ShopeeCoreText.formatMoney(observed)) thấp hơn tối thiểu \(ShopeeCoreText.formatMoney(minimum))"
        case let .insufficientDiscountPercent(observed, minimum):
            return String(format: "Mức giảm %.1f%% thấp hơn tối thiểu %.1f%%", observed, minimum)
        case let .shippingTooHigh(observed, maxShipping):
            return "Phí ship \(ShopeeCoreText.formatMoney(observed)) vượt mức tối đa \(ShopeeCoreText.formatMoney(maxShipping))"
        case let .disallowedPayment(observed, _):
            return "Phương thức thanh toán '\(observed.displayName)' không nằm trong danh sách cho phép"
        case let .missingRequiredVoucherSlot(slot):
            return "Chưa áp được voucher bắt buộc: \(slot.displayName)"
        case let .variantMismatch(observed, expected):
            return "Phân loại '\(observed)' không khớp yêu cầu (\(expected.joined(separator: ", ")))"
        case let .quantityMismatch(observed, expected):
            let obsText = observed.map(String.init) ?? "?"
            return "Số lượng (\(obsText)) khác yêu cầu (\(expected))"
        case let .addressMismatch(keyword):
            return "Địa chỉ giao hàng không chứa từ khóa '\(keyword)'"
        case .unexpectedShopeeCoins:
            return "Shopee Xu đang bị bật ngoài ý muốn"
        }
    }
}

public struct RuleEvaluationReport: Equatable, Sendable {
    public let passed: Bool
    public let violations: [RuleViolation]
    public let permitsFinalOrder: Bool

    /// True when every violation is about money (price/discount/shipping/voucher) — things a refresh and a
    /// new voucher pick can change. Identity/safety violations (variant, quantity, address, payment,
    /// unreadable total, coins) are never retried.
    public var onlyPriceViolations: Bool {
        !violations.isEmpty && violations.allSatisfy { v in
            switch v {
            case .exceedsMaxTotal, .insufficientDiscountAmount, .insufficientDiscountPercent, .shippingTooHigh, .missingRequiredVoucherSlot:
                return true
            default:
                return false
            }
        }
    }

    public var violationMessages: [String] {
        violations.map(\.message)
    }
}

public enum CheckoutRuleEngine {
    public static func evaluate(
        snapshot: CheckoutSnapshot,
        rules: CheckoutRuleSet,
        expectedVariants: [String] = [],
        cancelled: Bool = false
    ) -> RuleEvaluationReport {
        var violations: [RuleViolation] = []

        if rules.maxTotal <= 0 {
            violations.append(.missingMaxTotal)
        }

        if let total = snapshot.finalTotal {
            if rules.maxTotal > 0, total > rules.maxTotal {
                violations.append(.exceedsMaxTotal(observed: total, maxTotal: rules.maxTotal))
            }
        } else {
            violations.append(.unreadableTotal)
        }

        if let minDiscount = rules.minDiscountAmount, minDiscount > 0 {
            let discount = snapshot.effectiveDiscount
            if discount < minDiscount {
                violations.append(.insufficientDiscountAmount(observed: discount, minimum: minDiscount))
            }
        }

        if let minPct = rules.minDiscountPercent, minPct > 0 {
            if let sub = snapshot.subtotal, sub > 0 {
                let pct = (Double(snapshot.effectiveDiscount) / Double(sub)) * 100.0
                if pct + 0.05 < minPct {
                    violations.append(.insufficientDiscountPercent(observed: pct, minimum: minPct))
                }
            } else {
                violations.append(.insufficientDiscountPercent(observed: 0, minimum: minPct))
            }
        }

        if let maxShip = rules.maxShippingFee, maxShip >= 0 {
            if let ship = snapshot.shippingFee, ship > maxShip {
                violations.append(.shippingTooHigh(observed: ship, maxShipping: maxShip))
            }
        }

        if !rules.allowedPaymentMethods.isEmpty && !rules.allowedPaymentMethods.contains(snapshot.paymentMethod) {
            violations.append(.disallowedPayment(observed: snapshot.paymentMethod, allowed: rules.allowedPaymentMethods))
        }

        for requiredSlot in rules.requiredVoucherSlots.sorted(by: { $0.rawValue < $1.rawValue }) {
            if !snapshot.appliedVoucherSlots.contains(requiredSlot) {
                violations.append(.missingRequiredVoucherSlot(requiredSlot))
            }
        }

        if rules.requireExactVariant && !expectedVariants.isEmpty {
            let foldedObserved = ShopeeCoreText.fold(snapshot.variantLabel)
            let allMatched = expectedVariants.allSatisfy { expected in
                let f = ShopeeCoreText.fold(expected)
                return f.isEmpty || foldedObserved.contains(f)
            }
            if !allMatched {
                violations.append(.variantMismatch(observed: snapshot.variantLabel, expected: expectedVariants))
            }
        }

        // Fail closed: an unreadable quantity must never be treated as "1".
        if rules.expectedQuantity > 0, snapshot.quantity != rules.expectedQuantity {
            violations.append(.quantityMismatch(observed: snapshot.quantity, expected: rules.expectedQuantity))
        }

        if let keyword = rules.requiredAddressKeyword?.trimmingCharacters(in: .whitespacesAndNewlines), !keyword.isEmpty {
            if !ShopeeCoreText.fold(snapshot.addressText).contains(ShopeeCoreText.fold(keyword)) {
                violations.append(.addressMismatch(keyword: keyword))
            }
        }

        if !rules.allowShopeeCoins && snapshot.usesShopeeCoins {
            violations.append(.unexpectedShopeeCoins)
        }

        let passed = violations.isEmpty
        let permitsFinalOrder = passed && !rules.dryRun && !cancelled
        return RuleEvaluationReport(passed: passed, violations: violations, permitsFinalOrder: permitsFinalOrder)
    }
}
