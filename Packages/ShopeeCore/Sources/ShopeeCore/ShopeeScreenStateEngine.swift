import CoreGraphics
import Foundation

// MARK: - Normalized Screen Text Box (Top-Left Origin: x,y in 0...1)

public struct ScreenTextBox: Equatable, Sendable {
    public let text: String
    public let folded: String
    /// Normalized bounding box in top-left origin (`x`, `y`, `width`, `height` in `0...1`).
    public let frame: CGRect

    public var center: CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }

    public init(text: String, frame: CGRect) {
        self.text = text
        self.folded = ShopeeCoreText.fold(text)
        self.frame = frame
    }
}

// MARK: - Real-World Shopee iOS App Screen Classification

public enum ShopeeAppScreenKind: String, Equatable, Sendable {
    case captchaOrVerify
    case orderSuccess
    case voucherSheet
    case paymentSheet
    case checkoutScreen
    case variantSheet
    case cartScreen
    case notOnSaleYet
    case productDetail
    case splashOrPopup
    case unknown
}

public enum ShopeeScreenClassifier {
    /// Deterministically classifies the live Shopee iOS App screen from OCR boxes.
    public static func classify(_ boxes: [ScreenTextBox]) -> ShopeeAppScreenKind {
        guard !boxes.isEmpty else { return .unknown }
        let allFolded = boxes.map(\.folded).joined(separator: "\n")

        // 1. Security / CAPTCHA / Login gate — highest priority (NEVER bypass)
        if allFolded.contains("keo manh ghep") ||
            allFolded.contains("xac minh bao mat") ||
            allFolded.contains("captcha") ||
            (allFolded.contains("dang nhap") && allFolded.contains("mat khau")) {
            return .captchaOrVerify
        }

        // 2. Order Success confirmation
        if allFolded.contains("dat hang thanh cong") ||
            allFolded.contains("cam on ban da dat hang") ||
            (allFolded.contains("dang cho thanh toan") && allFolded.contains("don mua")) {
            return .orderSuccess
        }

        // 3. Voucher selection modal ("Chọn Shopee Voucher")
        if allFolded.contains("chon shopee voucher") ||
            allFolded.contains("chon voucher") ||
            (allFolded.contains("uu dai giam gia") && boxes.contains(where: { $0.folded == "dong y" && $0.center.y > 0.78 })) {
            return .voucherSheet
        }

        // 4. Checkout screen: bottom "Đặt hàng" + any checkout marker. Shopee VN (2026-11) shows
        //    "Thanh toán" title, "Tổng cộng" in the bottom bar, "Phương thức vận chuyển"; older builds "Tổng thanh toán".
        // Fast OCR often drops the leading "Đ" of white-on-orange "Đặt hàng" (reads "at hang").
        let hasBottomPlaceOrder = boxes.contains {
            $0.center.y > 0.78 && $0.folded.range(of: #"^d?at (hang|mua)$"#, options: .regularExpression) != nil
        }
        let checkoutMarkers = ["tong thanh toan", "phuong thuc thanh toan", "dia chi nhan hang", "tong cong", "phuong thuc van chuyen", "chi tiet thanh toan"]
        let hasCheckoutTitle = boxes.contains { $0.folded == "thanh toan" && $0.center.y < 0.12 }
        if hasBottomPlaceOrder && (hasCheckoutTitle || checkoutMarkers.contains(where: { allFolded.contains($0) })) {
            return .checkoutScreen
        }

        // 5. Payment method selection screen (separate full list, no "Đặt hàng" bar)
        if allFolded.contains("phuong thuc thanh toan") &&
            allFolded.contains("thanh toan khi nhan hang") &&
            !allFolded.contains("dat hang") {
            return .paymentSheet
        }

        // 6. Variant bottom sheet ("Kho:"/"Chỉ còn:" or "Phân loại" + "Số lượng" + bottom CTA)
        let hasStock = boxes.contains { $0.folded.hasPrefix("kho:") || $0.folded.contains("kho: ") || $0.folded.contains("ton kho") || $0.folded.hasPrefix("chi con") }
        let hasQty = boxes.contains { $0.folded == "so luong" || $0.folded.hasPrefix("so luong") }
        let hasVariantLabel = boxes.contains { $0.center.y > 0.20 && $0.center.y < 0.80 && $0.folded.hasPrefix("phan loai") }
        let hasBottomBuyOrConfirm = boxes.contains {
            ($0.folded.contains("mua ngay") || $0.folded.contains("mua voi voucher") || $0.folded == "xac nhan") && $0.center.y > 0.78
        }
        if hasQty && (hasStock || hasVariantLabel) || (hasStock && hasBottomBuyOrConfirm && hasVariantLabel) {
            return .variantSheet
        }

        // 7. Cart screen ("Giỏ hàng" + bottom "Mua hàng")
        if allFolded.contains("gio hang") && boxes.contains(where: { $0.folded.hasPrefix("mua hang") && $0.center.y > 0.78 }) {
            return .cartScreen
        }

        // 8. Product page NOT on sale yet / out of stock (needs rapid pull-to-refresh)
        // Pre-sale products show "Nhắc nhở tôi" (remind me) instead of a buy button, plus "Mở bán vào 06 Thg 11, 07:00".
        let notReadyWords = ["sap mo ban", "nhac toi", "nhac nho", "het hang", "bat dau sau", "mo ban vao", "mo ban luc"]
        let hasBottomNotReady = boxes.contains { b in
            b.center.y > 0.72 && notReadyWords.contains { b.folded.contains($0) }
        }
        if hasBottomNotReady && !hasBottomBuyOrConfirm {
            return .notOnSaleYet
        }

        // 9. Product Detail Page with active bottom CTA ("Mua với voucher" / "Mua ngay")
        if hasBottomBuyOrConfirm {
            return .productDetail
        }

        // 10. Promo splash / interstitial popup
        if boxes.contains(where: { $0.folded == "bo qua" || $0.folded == "de sau" || $0.folded == "khong, cam on" || $0.folded == "cap nhat sau" }) {
            return .splashOrPopup
        }

        return .unknown
    }
}

// MARK: - Precision CTA & Variant Matcher

public enum ShopeeVariantMatcher {
    private static let forbiddenVariantTokens: Set<String> = [
        "mua ngay", "mua voi voucher", "them vao gio", "them vao gio hang",
        "so luong", "kho", "het hang", "xac nhan", "dong y", "dat hang",
        "chat ngay", "xem shop", "phan loai", "chon loai"
    ]

    /// Finds the best matching OCR box for a requested variant (e.g. `"Cửa trên"`, `"Cửa trước"`, `"Size L"`)
    /// strictly inside the variant sheet region (`y` between `0.25` and `0.85`).
    public static func bestMatch(for requested: String, in boxes: [ScreenTextBox]) -> ScreenTextBox? {
        let target = ShopeeCoreText.fold(requested)
        guard !target.isEmpty else { return nil }
        let targetTokens = Set(target.split(separator: " ").map(String.init))

        let candidates = boxes.filter { box in
            guard box.center.y >= 0.22 && box.center.y <= 0.85 else { return false }
            guard !box.folded.isEmpty, box.folded.count <= 48 else { return false }
            if forbiddenVariantTokens.contains(box.folded) { return false }
            if box.folded.hasPrefix("kho:") || box.folded.hasPrefix("₫") { return false }
            return true
        }

        // 1. Exact folded match (highest precision)
        if let exact = candidates.first(where: { $0.folded == target }) {
            return exact
        }

        // 2. Score-based token & substring match
        var bestBox: ScreenTextBox?
        var bestScore: Double = 0

        for box in candidates {
            let candidateTokens = Set(box.folded.split(separator: " ").map(String.init))
            var score = 0.0
            if box.folded.contains(target) {
                score = 0.88 + (Double(target.count) / Double(max(box.folded.count, 1))) * 0.10
            } else if target.contains(box.folded) && box.folded.count >= 3 {
                score = 0.78 + (Double(box.folded.count) / Double(max(target.count, 1))) * 0.10
            } else if !targetTokens.isEmpty && !candidateTokens.isEmpty {
                let overlap = targetTokens.intersection(candidateTokens).count
                let union = targetTokens.union(candidateTokens).count
                score = Double(overlap) / Double(max(union, 1))
            }
            if score > bestScore {
                bestScore = score
                bestBox = box
            }
        }

        return bestScore >= 0.65 ? bestBox : nil
    }

    /// Finds a primary bottom-bar button (`y > 0.78`) matching any keyword in priority order,
    /// avoiding accidental taps on product recommendation cards in the middle of the screen.
    public static func bottomBarButton(in boxes: [ScreenTextBox], keywords: [String]) -> ScreenTextBox? {
        let bottomBoxes = boxes.filter { $0.center.y >= 0.78 }
        for kw in keywords {
            let f = ShopeeCoreText.fold(kw)
            if let exact = bottomBoxes.first(where: { $0.folded == f }) {
                return exact
            }
            if let hit = bottomBoxes.first(where: { $0.folded.contains(f) }) {
                return hit
            }
        }
        return nil
    }
}

// MARK: - Spatial Row-Aligned Checkout OCR Parser

/// One accurate read of the checkout at a given scroll position, plus pixel facts OCR cannot see.
public struct CheckoutPageRead: Sendable {
    public var boxes: [ScreenTextBox]
    /// Normalized Y centers of filled selection marks (red ✓ radio) found in the right-hand column.
    public var selectionMarkerYs: [CGFloat]
    /// State of the "Dùng … Shopee Xu" switch when it was visible (nil = not visible / unknown).
    public var coinToggleOn: Bool?

    public init(boxes: [ScreenTextBox], selectionMarkerYs: [CGFloat] = [], coinToggleOn: Bool? = nil) {
        self.boxes = boxes
        self.selectionMarkerYs = selectionMarkerYs
        self.coinToggleOn = coinToggleOn
    }
}

public enum ShopeeOCRCheckoutParser {
    /// Single-screen parse (legacy layouts / tests).
    public static func parse(_ boxes: [ScreenTextBox]) -> CheckoutSnapshot {
        parse(pages: [CheckoutPageRead(boxes: boxes)])
    }

    /// Parses a checkout read across several scroll positions (top → bottom). Every safety field fails closed:
    /// - quantity: main-item stepper values + `x<N>` badges outside gift/insurance rows; `nil` when none;
    /// - variant: the line directly above the item's price/quantity row; `""` when not found;
    /// - address: block under `Địa chỉ nhận hàng` or the `(+84)` phone line; `""` when not found;
    /// - payment: the option carrying the selection mark (or its group header), `.unknown` when ambiguous;
    /// - final total: "Tổng thanh toán" and bottom-bar "Tổng cộng" must agree when both are visible.
    public static func parse(pages: [CheckoutPageRead]) -> CheckoutSnapshot {
        let all = pages.flatMap(\.boxes)
        let foldedFull = ShopeeCoreText.fold(all.map(\.text).joined(separator: "\n"))
        let first = pages.first?.boxes ?? []

        // Totals: detail line wins, bottom bar must agree.
        var detailTotal: Int?
        var barTotal: Int?
        for page in pages {
            if let v = moneyOnSameRow(page.boxes, labels: ["tong thanh toan"]) { detailTotal = v }
            if let v = moneyOnSameRow(page.boxes, labels: ["tong cong"], excluding: ["voucher", "giam gia"], bottomOnly: true) { barTotal = v }
        }
        let finalTotal: Int?
        switch (detailTotal, barTotal) {
        case let (d?, b?): finalTotal = d == b ? d : nil
        case let (d?, nil): finalTotal = d
        case let (nil, b?): finalTotal = b
        default: finalTotal = nil
        }

        func firstMoney(_ labels: [String], excluding: [String] = []) -> Int? {
            for page in pages { if let v = moneyOnSameRow(page.boxes, labels: labels, excluding: excluding) { return v } }
            return nil
        }
        let subtotal = firstMoney(["tong tien hang", "tam tinh"])
        let shippingFee = firstMoney(["tong tien phi van chuyen", "phi van chuyen"], excluding: ["giam gia"])

        // Discounts: explicit voucher total, else the sum of negative lines in "Chi tiết thanh toán".
        var voucherDiscount = firstMoney(["tong cong voucher giam gia", "voucher giam gia"])
        var shippingDiscount = 0
        var negativeLabels: [String] = []
        if voucherDiscount == nil {
            var sum = 0
            for page in pages {
                for (label, amount) in negativeDetailLines(page.boxes) {
                    sum += amount
                    negativeLabels.append(label)
                    if label.contains("van chuyen") { shippingDiscount += amount }
                }
            }
            if sum > 0 { voucherDiscount = sum }
        }

        var appliedSlots = Set<VoucherSlot>()
        if negativeLabels.contains(where: { $0.contains("voucher") && !$0.contains("van chuyen") }) ||
            foldedFull.contains("voucher giam gia") || foldedFull.contains("giam ₫") {
            appliedSlots.insert(.platform)
        }
        if shippingFee == 0 || (shippingFee != nil && shippingDiscount >= (shippingFee ?? 0) && shippingDiscount > 0) ||
            foldedFull.contains("mien phi van chuyen") {
            appliedSlots.insert(.freeship)
        }
        if negativeLabels.contains(where: { $0.contains("shop") }) { appliedSlots.insert(.shop) }

        // Coins: the switch state (pixels) is authoritative; text "-₫" line is the fallback.
        let coinStates = pages.compactMap(\.coinToggleOn)
        let usesCoins = coinStates.contains(true) ||
            all.contains { $0.folded.contains("shopee xu") && $0.text.contains("-") && !ShopeeCoreText.parseMoney(in: $0.text).isEmpty }

        let qtyBoxes = quantityBoxes(in: first)

        return CheckoutSnapshot(
            subtotal: subtotal,
            shippingFee: shippingFee,
            voucherDiscount: voucherDiscount,
            finalTotal: finalTotal,
            paymentMethod: paymentMethod(pages: pages),
            appliedVoucherSlots: appliedSlots,
            variantLabel: variantLine(in: first, quantityBoxes: qtyBoxes),
            quantity: qtyBoxes.isEmpty ? nil : qtyBoxes.reduce(0) { $0 + $1.quantity },
            addressText: addressBlock(in: first),
            usesShopeeCoins: usesCoins
        )
    }

    // MARK: Field extractors

    static func moneyOnSameRow(_ boxes: [ScreenTextBox], labels: [String], excluding: [String] = [], bottomOnly: Bool = false) -> Int? {
        for kw in labels {
            let fkw = ShopeeCoreText.fold(kw)
            let candidates = boxes
                .filter { b in b.folded.contains(fkw) && !excluding.contains(where: { b.folded.contains($0) }) && (!bottomOnly || b.center.y > 0.85) }
                .sorted { $0.center.y > $1.center.y }
            for labelBox in candidates {
                if let inline = ShopeeCoreText.parseMoney(in: labelBox.text).last { return inline }
                let sameRow = boxes
                    .filter { $0.center.x > labelBox.center.x && abs($0.center.y - labelBox.center.y) < 0.02 }
                    .sorted { $0.center.x < $1.center.x }
                for candidate in sameRow.reversed() {
                    if let amt = ShopeeCoreText.parseMoney(in: candidate.text).last { return amt }
                }
            }
        }
        return nil
    }

    /// `(foldedLabel, amount)` for every "-₫…" value inside the "Chi tiết thanh toán" section.
    static func negativeDetailLines(_ boxes: [ScreenTextBox]) -> [(String, Int)] {
        guard let header = boxes.first(where: { $0.folded.contains("chi tiet thanh toan") }) else { return [] }
        let totalY = boxes.first(where: { $0.folded.contains("tong thanh toan") && $0.center.y > header.center.y })?.center.y ?? 1
        var out: [(String, Int)] = []
        for value in boxes where value.center.y > header.center.y && value.center.y < totalY && value.center.x > 0.55 {
            let t = value.text.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("-") || t.hasPrefix("−"), let amt = ShopeeCoreText.parseMoney(in: t).last else { continue }
            let label = boxes
                .filter { $0.center.x < 0.55 && abs($0.center.y - value.center.y) < 0.02 }
                .map(\.folded).joined(separator: " ")
            out.append((label, amt))
        }
        return out
    }

    struct QuantityBox {
        let box: ScreenTextBox
        let quantity: Int
    }

    private static let nonItemRowWords = ["bao hiem", "gift", "qua tang", "khuyen mai", "mien phi", "tang kem"]

    private static func rowText(of box: ScreenTextBox, in boxes: [ScreenTextBox]) -> String {
        boxes.filter { abs($0.center.y - box.center.y) < 0.015 }.map(\.folded).joined(separator: " ")
    }

    static func quantityBoxes(in boxes: [ScreenTextBox]) -> [QuantityBox] {
        var out: [QuantityBox] = []
        for box in boxes {
            let f = box.folded
            // "x2" badge (legacy layout) — but not on gift / insurance add-on rows.
            if f.range(of: #"^[x×]\s*\d{1,2}$"#, options: .regularExpression) != nil, let n = Int(f.filter(\.isNumber)), n > 0 {
                let row = rowText(of: box, in: boxes)
                if !nonItemRowWords.contains(where: { row.contains($0) }) { out.append(QuantityBox(box: box, quantity: n)) }
                continue
            }
            // "− 1 +" stepper (current layout), read as one box or as a bare number between +/- boxes.
            // OCR variants seen on device: "- 1 +", "1 +", "- 1".
            if box.center.x > 0.7,
               f.range(of: #"^([-−–]\s*\d{1,2}\s*\+?|[-−–]?\s*\d{1,2}\s*\+)$"#, options: .regularExpression) != nil,
               let n = Int(f.filter(\.isNumber)), n > 0 {
                out.append(QuantityBox(box: box, quantity: n))
                continue
            }
            if f.range(of: #"^\d{1,2}$"#, options: .regularExpression) != nil, let n = Int(f), n > 0, box.center.x > 0.6 {
                let neighbours = boxes.filter { $0 != box && abs($0.center.y - box.center.y) < 0.015 && abs($0.center.x - box.center.x) < 0.12 }
                if neighbours.contains(where: { ["+", "-", "−", "–"].contains($0.folded) }) {
                    out.append(QuantityBox(box: box, quantity: n))
                }
            }
        }
        return out
    }

    private static func isMoneyOrBadge(_ box: ScreenTextBox) -> Bool {
        if !ShopeeCoreText.parseMoney(in: box.text).isEmpty { return true }
        if box.folded.range(of: #"^[x×+\-−–\d\s]+$"#, options: .regularExpression) != nil { return true }
        return box.folded.count <= 1
    }

    /// The variant line sits directly above the price/quantity row of the (single) item.
    static func variantLine(in boxes: [ScreenTextBox], quantityBoxes: [QuantityBox]) -> String {
        guard quantityBoxes.count == 1, let qty = quantityBoxes.first?.box else { return "" }
        let region = boxes.filter { b in
            b.center.y < qty.center.y - 0.008 &&
                b.center.y > qty.center.y - 0.10 &&
                b.center.x > 0.18 &&
                !isMoneyOrBadge(b)
        }
        if let labelled = region.first(where: { $0.folded.hasPrefix("phan loai") }) {
            return labelled.text
        }
        guard let closest = region.max(by: { $0.center.y < $1.center.y }) else { return "" }
        return region
            .filter { abs($0.center.y - closest.center.y) < 0.012 }
            .sorted { $0.center.x < $1.center.x }
            .map(\.text)
            .joined(separator: " ")
    }

    static func addressBlock(in boxes: [ScreenTextBox]) -> String {
        let anchor = boxes.first(where: { $0.folded.contains("dia chi nhan hang") })
            ?? boxes.first(where: { $0.text.range(of: #"\(\+84\)|\b0\d{9}\b"#, options: .regularExpression) != nil })
        guard let anchor else { return "" }
        return boxes
            .filter { $0.center.y >= anchor.center.y - 0.025 && $0.center.y <= anchor.center.y + 0.13 }
            .sorted { ($0.center.y, $0.center.x) < ($1.center.y, $1.center.x) }
            .map(\.text)
            .joined(separator: " ")
    }

    /// Payment method from the page that shows "Phương thức thanh toán".
    static func paymentMethod(pages: [CheckoutPageRead]) -> CheckoutPaymentMethod {
        for page in pages {
            guard let label = page.boxes.first(where: { $0.folded.contains("phuong thuc thanh toan") }) else { continue }
            let markers = page.selectionMarkerYs.filter { $0 > label.center.y + 0.01 && $0 < label.center.y + 0.45 }
            if markers.isEmpty {
                // No pixel info: compact layout where the selected method is printed on/under the label row.
                return CheckoutPaymentMethod.detect(from: paymentRowText(in: page.boxes))
            }
            guard markers.count == 1, let y = markers.first else { return .unknown }
            let row = page.boxes.filter { abs($0.center.y - y) < 0.02 && $0.center.x < 0.8 }
            let rowMethod = CheckoutPaymentMethod.detect(from: row.map(\.text).joined(separator: " "))
            if rowMethod != .unknown { return rowMethod }
            // A linked card/bank row ("VCB *99**") belongs to the nearest group header above it ("ShopeePay").
            let header = page.boxes
                .filter { $0.center.y < y - 0.01 && $0.center.y > label.center.y && $0.frame.minX < 0.12 }
                .max(by: { $0.center.y < $1.center.y })
            return header.map { CheckoutPaymentMethod.detect(from: $0.text) } ?? .unknown
        }
        return .unknown
    }

    static func paymentRowText(in boxes: [ScreenTextBox]) -> String {
        let label = "phuong thuc thanh toan"
        guard let labelBox = boxes.first(where: { $0.folded.contains(label) }) else { return "" }

        if let r = labelBox.folded.range(of: label) {
            let rest = labelBox.folded[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " :>›"))
            if rest.count >= 3 && !rest.hasPrefix("xem tat ca") { return String(rest) }
        }
        let ignored: (ScreenTextBox) -> Bool = { $0.folded.contains("xem tat ca") || $0.folded == ">" || $0.folded == "›" }

        let sameRow = boxes.filter {
            $0 != labelBox && $0.center.x > labelBox.center.x && abs($0.center.y - labelBox.center.y) < 0.02 && !ignored($0)
        }
        if !sameRow.isEmpty {
            return sameRow.sorted { $0.center.x < $1.center.x }.map(\.text).joined(separator: " ")
        }

        let below = boxes
            .filter { $0.center.y > labelBox.center.y + 0.01 && $0.center.y < labelBox.center.y + 0.07 && !ignored($0) }
            .sorted { $0.center.y < $1.center.y }
        guard let first = below.first else { return "" }
        return below.filter { abs($0.center.y - first.center.y) < 0.015 }.map(\.text).joined(separator: " ")
    }
}

// MARK: - Checkout Stability Guard

public enum ShopeeCheckoutStability {
    /// Two consecutive reads must agree on every value that a rule depends on before "Đặt hàng" may be tapped.
    /// Shopee recalculates totals asynchronously after voucher/payment changes; a single read can be stale.
    public static func isStable(_ a: CheckoutSnapshot, _ b: CheckoutSnapshot) -> Bool {
        guard a.finalTotal != nil else { return false }
        return a.finalTotal == b.finalTotal &&
            a.subtotal == b.subtotal &&
            a.shippingFee == b.shippingFee &&
            a.voucherDiscount == b.voucherDiscount &&
            a.paymentMethod == b.paymentMethod &&
            a.quantity == b.quantity &&
            a.usesShopeeCoins == b.usesShopeeCoins &&
            a.appliedVoucherSlots == b.appliedVoucherSlots &&
            ShopeeCoreText.fold(a.variantLabel) == ShopeeCoreText.fold(b.variantLabel)
    }
}
