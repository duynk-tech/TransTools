import XCTest
@testable import ShopeeCore

final class ShopeeCoreTests: XCTestCase {
    func testRuleEngineAllowsSafeOrderAndRespectsDryRun() {
        let rules = CheckoutRuleSet(
            maxTotal: 200_000,
            minDiscountAmount: 40_000,
            minDiscountPercent: 15,
            maxShippingFee: 15_000,
            allowedPaymentMethods: [.cod],
            requiredVoucherSlots: [.platform, .freeship],
            requireExactVariant: true,
            expectedQuantity: 1,
            requiredAddressKeyword: "Quận 1",
            allowShopeeCoins: false,
            dryRun: true
        )
        let snapshot = CheckoutSnapshot(
            subtotal: 250_000,
            shippingFee: 10_000,
            voucherDiscount: 65_000,
            finalTotal: 195_000,
            paymentMethod: .cod,
            appliedVoucherSlots: [.platform, .freeship],
            variantLabel: "Đen, Size L",
            quantity: 1,
            addressText: "123 Lê Lợi, Quận 1, TP.HCM",
            usesShopeeCoins: false
        )

        let dryReport = CheckoutRuleEngine.evaluate(snapshot: snapshot, rules: rules, expectedVariants: ["Đen", "Size L"])
        XCTAssertTrue(dryReport.passed)
        XCTAssertTrue(dryReport.violations.isEmpty)
        XCTAssertFalse(dryReport.permitsFinalOrder, "Dry run must never permit final order")

        var liveRules = rules
        liveRules.dryRun = false
        let liveReport = CheckoutRuleEngine.evaluate(snapshot: snapshot, rules: liveRules, expectedVariants: ["Đen", "Size L"])
        XCTAssertTrue(liveReport.passed)
        XCTAssertTrue(liveReport.permitsFinalOrder)
    }

    func testRuleEngineBlocksViolations() {
        let rules = CheckoutRuleSet(
            maxTotal: 150_000,
            minDiscountAmount: 50_000,
            maxShippingFee: 0,
            allowedPaymentMethods: [.cod],
            requiredVoucherSlots: [.shop],
            requireExactVariant: true,
            expectedQuantity: 1,
            requiredAddressKeyword: "Thủ Đức",
            allowShopeeCoins: false,
            dryRun: false
        )
        let badSnapshot = CheckoutSnapshot(
            subtotal: 220_000,
            shippingFee: 18_000,
            voucherDiscount: 20_000,
            finalTotal: 218_000,
            paymentMethod: .shopeePay,
            appliedVoucherSlots: [.platform],
            variantLabel: "Trắng, Size M",
            quantity: 2,
            addressText: "Quận 7, TP.HCM",
            usesShopeeCoins: true
        )

        let report = CheckoutRuleEngine.evaluate(snapshot: badSnapshot, rules: rules, expectedVariants: ["Đen", "Size L"])
        XCTAssertFalse(report.passed)
        XCTAssertFalse(report.permitsFinalOrder)
        XCTAssertTrue(report.violations.contains(.exceedsMaxTotal(observed: 218_000, maxTotal: 150_000)))
        XCTAssertTrue(report.violations.contains(.insufficientDiscountAmount(observed: 20_000, minimum: 50_000)))
        XCTAssertTrue(report.violations.contains(.shippingTooHigh(observed: 18_000, maxShipping: 0)))
        XCTAssertTrue(report.violations.contains(.missingRequiredVoucherSlot(.shop)))
        XCTAssertTrue(report.violations.contains(.unexpectedShopeeCoins))
        XCTAssertEqual(report.violations.count, 9)
    }

    func testMultiSlotVoucherOptimizerCombinesThreeSlotsRespectingSequentialMinSpend() {
        let now = Date()
        let vShopBig = VaultVoucher(title: "Shop giảm 50k", slot: .shop, shopID: "100", fixedDiscount: 50_000, minSpend: 200_000)
        let vShopSmall = VaultVoucher(title: "Shop giảm 20k", slot: .shop, shopID: "100", fixedDiscount: 20_000, minSpend: 100_000)
        let vOtherShop = VaultVoucher(title: "Shop khác giảm 90k", slot: .shop, shopID: "999", fixedDiscount: 90_000, minSpend: 100_000)
        // Platform voucher requires 210k AFTER shop voucher!
        // With vShopBig (250k - 50k = 200k), vPlatBig is ineligible (total savings 50k).
        // With vShopSmall (250k - 20k = 230k), vPlatBig (60k) IS eligible (total savings 80k)!
        let vPlatBig = VaultVoucher(title: "Sàn giảm 60k đơn 210k", slot: .platform, fixedDiscount: 60_000, minSpend: 210_000)
        let vPlatAppOnly = VaultVoucher(title: "App-only giảm 100k", slot: .platform, fixedDiscount: 100_000, minSpend: 100_000, isAppOnly: true)
        let vFreeship = VaultVoucher(title: "FreeShip tối đa 30k", slot: .freeship, maxDiscount: 30_000, minSpend: 0)

        let plan = MultiSlotVoucherOptimizer.bestCombination(
            from: [vShopBig, vShopSmall, vOtherShop, vPlatBig, vPlatAppOnly, vFreeship],
            subtotal: 250_000,
            shippingFee: 25_000,
            shopID: "100",
            allowedPayments: [.cod],
            webOnly: true,
            at: now
        )

        XCTAssertEqual(plan.shopVoucher?.id, vShopSmall.id)
        XCTAssertEqual(plan.platformVoucher?.id, vPlatBig.id)
        XCTAssertEqual(plan.freeshipVoucher?.id, vFreeship.id)
        XCTAssertEqual(plan.estimatedShopSavings, 20_000)
        XCTAssertEqual(plan.estimatedPlatformSavings, 60_000)
        XCTAssertEqual(plan.estimatedFreeshipSavings, 25_000)
        XCTAssertEqual(plan.estimatedFinalTotal, 170_000)
    }

    func testPrecisionClockMedianRejectsJitterAndUsesMonotonicUptime() {
        let clock = PrecisionClock()
        let baseEpoch: TimeInterval = 1_800_000_000
        let samples: [PrecisionClock.SyncSample] = [
            .init(serverEpochSeconds: baseEpoch + 10.0, uptimeSeconds: 100.0, rttSeconds: 0.04),
            .init(serverEpochSeconds: baseEpoch + 10.05, uptimeSeconds: 100.0, rttSeconds: 0.03),
            .init(serverEpochSeconds: baseEpoch + 12.9, uptimeSeconds: 100.0, rttSeconds: 1.50) // jitter spike
        ]
        XCTAssertTrue(clock.applySamples(samples))
        XCTAssertTrue(clock.isSynced)
        XCTAssertEqual(clock.lastRTTMilliseconds, 30)

        let tAt105 = clock.now(uptime: 105.0)
        XCTAssertEqual(tAt105.timeIntervalSince1970, baseEpoch + 15.05, accuracy: 0.001)
    }

    func testCoreTextAndLinkHelpers() {
        XCTAssertEqual(ShopeeCoreText.fold("Đặt Hàng Ngay"), "dat hang ngay")
        XCTAssertEqual(ShopeeCoreText.parseMoney(in: "Tổng ₫1.234.000 giảm 50k"), [1_234_000, 50_000])
        let ids = ShopeeCoreLink.productIDs(from: "https://shopee.vn/Ao-Thun-i.12345.67890?sp=1")
        XCTAssertEqual(ids?.shopID, "12345")
        XCTAssertEqual(ids?.itemID, "67890")
        XCTAssertEqual(
            ShopeeCoreLink.nativeAppDeepLink(for: "https://shopee.vn/product/12345/67890")?.absoluteString,
            "https://shopee.vn/product/12345/67890"
        )
        let omoURL = "https://shopee.vn/N%C6%B0%E1%BB%9Bc-gi%E1%BA%B7t-OMO-Matic-Chuy%C3%AAn-Gia-Gi%E1%BB%AF-M%C3%A0u-3.8KG-(t%C3%BAi)-i.26947756.41126509270"
        XCTAssertEqual(ShopeeCoreLink.titleFromSlug(of: omoURL), "Nước giặt OMO Matic Chuyên Gia Giữ Màu 3.8KG (túi)")
        let omoIDs = ShopeeCoreLink.productIDs(from: omoURL)
        XCTAssertEqual(omoIDs?.shopID, "26947756")
        XCTAssertEqual(omoIDs?.itemID, "41126509270")
    }

    func testCloudSyncMergeCombinesDevicesAndHonorsTombstones() {
        let tMac = HuntTaskItem(title: "SP từ Mac", productURL: "https://shopee.vn/product/1/2")
        let tPhone = HuntTaskItem(title: "SP từ iPhone", productURL: "https://shopee.vn/product/3/4")
        let tDeleted = HuntTaskItem(title: "SP đã xóa", productURL: "https://shopee.vn/product/5/6")
        let vMac = VaultVoucher(title: "Mã Mac", slot: .platform, fixedDiscount: 30_000)
        let vPhone = VaultVoucher(title: "Mã iPhone", slot: .freeship, maxDiscount: 25_000)

        let local = ShopeeSyncPayload(
            updatedAt: Date(),
            sourceDevice: "Mac",
            tasks: [tMac, tDeleted],
            vouchers: [vMac]
        )
        let remote = ShopeeSyncPayload(
            updatedAt: Date().addingTimeInterval(-10),
            sourceDevice: "iPhone",
            tasks: [tPhone],
            vouchers: [vPhone],
            deletedTaskIDs: [tDeleted.id]
        )

        let merged = ShopeeSyncPayload.merge(local: local, remote: remote)
        XCTAssertEqual(Set(merged.tasks.map(\.id)), Set([tMac.id, tPhone.id]))
        XCTAssertFalse(merged.tasks.contains { $0.id == tDeleted.id })
        XCTAssertEqual(Set(merged.vouchers.map(\.id)), Set([vMac.id, vPhone.id]))
    }

    func testScreenClassifierDetectsRealWorldShopeeScreens() {
        let captcha = [ScreenTextBox(text: "Xác minh bảo mật - Kéo mảnh ghép", frame: CGRect(x: 0.1, y: 0.4, width: 0.8, height: 0.05))]
        XCTAssertEqual(ShopeeScreenClassifier.classify(captcha), .captchaOrVerify)

        let notOnSale = [ScreenTextBox(text: "Sắp mở bán 12:00", frame: CGRect(x: 0.5, y: 0.90, width: 0.4, height: 0.06))]
        XCTAssertEqual(ShopeeScreenClassifier.classify(notOnSale), .notOnSaleYet)

        let pdp = [
            ScreenTextBox(text: "Nước giặt OMO Matic 3.8KG", frame: CGRect(x: 0.05, y: 0.52, width: 0.8, height: 0.05)),
            ScreenTextBox(text: "Mua với voucher ₫149.000", frame: CGRect(x: 0.55, y: 0.91, width: 0.4, height: 0.06))
        ]
        XCTAssertEqual(ShopeeScreenClassifier.classify(pdp), .productDetail)

        let variantSheet = [
            ScreenTextBox(text: "Kho: 128", frame: CGRect(x: 0.35, y: 0.42, width: 0.25, height: 0.03)),
            ScreenTextBox(text: "Cửa trên", frame: CGRect(x: 0.05, y: 0.56, width: 0.3, height: 0.04)),
            ScreenTextBox(text: "Cửa trước", frame: CGRect(x: 0.40, y: 0.56, width: 0.3, height: 0.04)),
            ScreenTextBox(text: "Số lượng", frame: CGRect(x: 0.05, y: 0.72, width: 0.3, height: 0.04)),
            ScreenTextBox(text: "Mua với voucher", frame: CGRect(x: 0.1, y: 0.91, width: 0.8, height: 0.06))
        ]
        XCTAssertEqual(ShopeeScreenClassifier.classify(variantSheet), .variantSheet)

        let voucherModal = [
            ScreenTextBox(text: "Chọn Shopee Voucher", frame: CGRect(x: 0.2, y: 0.12, width: 0.6, height: 0.04)),
            ScreenTextBox(text: "Đồng ý", frame: CGRect(x: 0.1, y: 0.90, width: 0.8, height: 0.06))
        ]
        XCTAssertEqual(ShopeeScreenClassifier.classify(voucherModal), .voucherSheet)

        let checkout = [
            ScreenTextBox(text: "Thanh toán", frame: CGRect(x: 0.3, y: 0.06, width: 0.4, height: 0.04)),
            ScreenTextBox(text: "Tổng thanh toán", frame: CGRect(x: 0.05, y: 0.78, width: 0.4, height: 0.03)),
            ScreenTextBox(text: "Đặt hàng", frame: CGRect(x: 0.65, y: 0.91, width: 0.3, height: 0.06))
        ]
        XCTAssertEqual(ShopeeScreenClassifier.classify(checkout), .checkoutScreen)

        let success = [ScreenTextBox(text: "Đặt hàng thành công! Cảm ơn bạn đã đặt hàng", frame: CGRect(x: 0.1, y: 0.3, width: 0.8, height: 0.06))]
        XCTAssertEqual(ShopeeScreenClassifier.classify(success), .orderSuccess)
    }

    func testVariantMatcherAndBottomBarCTAFiltering() {
        let boxes = [
            ScreenTextBox(text: "Mua ngay", frame: CGRect(x: 0.6, y: 0.42, width: 0.3, height: 0.04)), // mid-screen decoy!
            ScreenTextBox(text: "Cửa trên", frame: CGRect(x: 0.05, y: 0.56, width: 0.3, height: 0.04)),
            ScreenTextBox(text: "Cửa trước", frame: CGRect(x: 0.40, y: 0.56, width: 0.3, height: 0.04)),
            ScreenTextBox(text: "Mua với voucher", frame: CGRect(x: 0.55, y: 0.91, width: 0.4, height: 0.06))
        ]
        let picked = ShopeeVariantMatcher.bestMatch(for: "Cửa trước", in: boxes)
        XCTAssertEqual(picked?.text, "Cửa trước")

        let cta = ShopeeVariantMatcher.bottomBarButton(in: boxes, keywords: ["mua ngay", "mua voi voucher"])
        XCTAssertEqual(cta?.text, "Mua với voucher", "Must ignore mid-screen decoy and tap bottom bar CTA")
    }

    func testSpatialCheckoutOCRParserAlignsRowsAccurately() {
        let boxes = [
            ScreenTextBox(text: "Địa chỉ nhận hàng: Quận 1, TP.HCM", frame: CGRect(x: 0.05, y: 0.14, width: 0.85, height: 0.04)),
            ScreenTextBox(text: "Áo thun Đen Size L cao cấp", frame: CGRect(x: 0.25, y: 0.27, width: 0.6, height: 0.03)),
            ScreenTextBox(text: "Trắng, Size M", frame: CGRect(x: 0.25, y: 0.31, width: 0.3, height: 0.03)),
            ScreenTextBox(text: "₫210.000", frame: CGRect(x: 0.25, y: 0.35, width: 0.2, height: 0.03)),
            ScreenTextBox(text: "x1", frame: CGRect(x: 0.85, y: 0.35, width: 0.1, height: 0.03)),
            ScreenTextBox(text: "Phương thức thanh toán", frame: CGRect(x: 0.05, y: 0.54, width: 0.45, height: 0.03)),
            ScreenTextBox(text: "Xem tất cả >", frame: CGRect(x: 0.72, y: 0.54, width: 0.22, height: 0.03)),
            ScreenTextBox(text: "Thanh toán khi nhận hàng", frame: CGRect(x: 0.05, y: 0.58, width: 0.6, height: 0.03)),
            ScreenTextBox(text: "Ví ShopeePay - giảm 10k", frame: CGRect(x: 0.05, y: 0.63, width: 0.6, height: 0.03)),
            ScreenTextBox(text: "Tổng tiền hàng", frame: CGRect(x: 0.05, y: 0.68, width: 0.4, height: 0.03)),
            ScreenTextBox(text: "₫210.000", frame: CGRect(x: 0.72, y: 0.68, width: 0.22, height: 0.03)),
            ScreenTextBox(text: "Tổng tiền phí vận chuyển", frame: CGRect(x: 0.05, y: 0.72, width: 0.5, height: 0.03)),
            ScreenTextBox(text: "₫15.000", frame: CGRect(x: 0.74, y: 0.72, width: 0.2, height: 0.03)),
            ScreenTextBox(text: "Tổng cộng Voucher giảm giá", frame: CGRect(x: 0.05, y: 0.76, width: 0.55, height: 0.03)),
            ScreenTextBox(text: "-₫50.000", frame: CGRect(x: 0.72, y: 0.76, width: 0.22, height: 0.03)),
            ScreenTextBox(text: "Tổng thanh toán", frame: CGRect(x: 0.05, y: 0.82, width: 0.4, height: 0.03)),
            ScreenTextBox(text: "₫175.000", frame: CGRect(x: 0.72, y: 0.82, width: 0.22, height: 0.03))
        ]
        let snap = ShopeeOCRCheckoutParser.parse(boxes)
        XCTAssertEqual(snap.subtotal, 210_000)
        XCTAssertEqual(snap.shippingFee, 15_000)
        XCTAssertEqual(snap.voucherDiscount, 50_000)
        XCTAssertEqual(snap.finalTotal, 175_000)
        XCTAssertEqual(snap.paymentMethod, .cod)
        XCTAssertEqual(snap.quantity, 1)
        XCTAssertEqual(snap.variantLabel, "Trắng, Size M", "Variant must come from the item's variant line, not the title")
        XCTAssertTrue(snap.addressText.contains("Quận 1"))
        XCTAssertTrue(snap.appliedVoucherSlots.contains(.platform))

        // Title contains "Đen Size L" but the selected variant is "Trắng, Size M" → must be blocked.
        let rules = CheckoutRuleSet(maxTotal: 500_000, allowedPaymentMethods: [.cod], dryRun: false)
        let report = CheckoutRuleEngine.evaluate(snapshot: snap, rules: rules, expectedVariants: ["Đen", "Size L"])
        XCTAssertFalse(report.passed)
        XCTAssertTrue(report.violations.contains { if case .variantMismatch = $0 { return true }; return false })
    }

    func testParserFailsClosedWhenQuantityOrPaymentUnreadable() {
        let boxes = [
            ScreenTextBox(text: "Tổng thanh toán", frame: CGRect(x: 0.05, y: 0.90, width: 0.4, height: 0.03)),
            ScreenTextBox(text: "₫99.000", frame: CGRect(x: 0.45, y: 0.90, width: 0.2, height: 0.03)),
            ScreenTextBox(text: "Đặt hàng", frame: CGRect(x: 0.7, y: 0.90, width: 0.25, height: 0.05)),
            // Promo banner mentioning COD somewhere on the page must not count as the selected method.
            ScreenTextBox(text: "Miễn phí thanh toán khi nhận hàng cho đơn từ 0đ", frame: CGRect(x: 0.05, y: 0.40, width: 0.9, height: 0.03))
        ]
        let snap = ShopeeOCRCheckoutParser.parse(boxes)
        XCTAssertNil(snap.quantity)
        XCTAssertEqual(snap.paymentMethod, .unknown)

        let rules = CheckoutRuleSet(maxTotal: 200_000, allowedPaymentMethods: [.cod], dryRun: false)
        let report = CheckoutRuleEngine.evaluate(snapshot: snap, rules: rules)
        XCTAssertFalse(report.permitsFinalOrder)
        XCTAssertTrue(report.violations.contains(.quantityMismatch(observed: nil, expected: 1)))
        XCTAssertTrue(report.violations.contains(.disallowedPayment(observed: .unknown, allowed: [.cod])))
    }

    func testParserSumsQuantitiesOfStaleCartItems() {
        let boxes = [
            ScreenTextBox(text: "x1", frame: CGRect(x: 0.85, y: 0.30, width: 0.1, height: 0.03)),
            ScreenTextBox(text: "x1", frame: CGRect(x: 0.85, y: 0.45, width: 0.1, height: 0.03))
        ]
        XCTAssertEqual(ShopeeOCRCheckoutParser.parse(boxes).quantity, 2)
    }

    func testPaymentDetectIsStrict() {
        XCTAssertEqual(CheckoutPaymentMethod.detect(from: "Thanh toán khi nhận hàng"), .cod)
        XCTAssertEqual(CheckoutPaymentMethod.detect(from: "COD"), .cod)
        XCTAssertEqual(CheckoutPaymentMethod.detect(from: "Nhập voucher code"), .unknown, "'code' must not match COD")
        XCTAssertEqual(CheckoutPaymentMethod.detect(from: "Thanh toán khi nhận hàng · giảm khi dùng ShopeePay"), .unknown)
        XCTAssertEqual(CheckoutPaymentMethod.detect(from: "Ví ShopeePay"), .shopeePay)
    }

    func testCheckoutStabilityRequiresIdenticalReads() {
        let a = CheckoutSnapshot(finalTotal: 150_000, paymentMethod: .cod, quantity: 1)
        var b = a
        XCTAssertTrue(ShopeeCheckoutStability.isStable(a, b))
        b.finalTotal = 140_000
        XCTAssertFalse(ShopeeCheckoutStability.isStable(a, b))
        XCTAssertFalse(ShopeeCheckoutStability.isStable(CheckoutSnapshot(), CheckoutSnapshot()), "Unreadable total is never stable")
    }

    func testPerItemMergeKeepsNewerEditFromEitherDevice() {
        let old = Date(timeIntervalSince1970: 1_800_000_000)
        var onMac = HuntTaskItem(title: "SP", productURL: "https://shopee.vn/product/1/2", rules: CheckoutRuleSet(maxTotal: 100_000), updatedAt: old)
        var onPhone = onMac
        onPhone.rules.maxTotal = 80_000
        onPhone.updatedAt = old.addingTimeInterval(60)
        onMac.lastSummary = "stale"

        // The Mac syncs later (payload updatedAt newer) but its copy of the task is older.
        let local = ShopeeSyncPayload(updatedAt: Date(), sourceDevice: "Mac", tasks: [onMac])
        let remote = ShopeeSyncPayload(updatedAt: Date().addingTimeInterval(-30), sourceDevice: "iPhone", tasks: [onPhone])
        let merged = ShopeeSyncPayload.merge(local: local, remote: remote)
        XCTAssertEqual(merged.tasks.first?.rules.maxTotal, 80_000)
    }

    func testCloudSyncConfigNeverEncodesToken() throws {
        let cfg = CloudSyncConfig(enabled: true, token: "ghp_secret", gistID: "abc")
        let json = String(data: try JSONEncoder().encode(cfg), encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("ghp_secret"))
        let legacy = #"{"enabled":true,"provider":"github_gist","token":"old","gistID":"g","customURL":"","autoSyncOnChange":true}"#
        let decoded = try JSONDecoder().decode(CloudSyncConfig.self, from: Data(legacy.utf8))
        XCTAssertEqual(decoded.token, "old", "Legacy token is still readable for Keychain migration")
    }

    func testClockIntervalEstimateUsesSecondEdge() {
        // True anchor: server = uptime + 1_800_000_000.3 ; RTT 40ms, stamp at midpoint.
        let trueAnchor = 1_800_000_000.3
        var samples: [PrecisionClock.RawDateSample] = []
        var t = 100.0
        while t < 101.5 {
            let mid = t + 0.02
            let server = mid + trueAnchor
            samples.append(.init(headerEpochSecond: server.rounded(.down), sentUptime: t, receivedUptime: t + 0.04))
            t += 0.045
        }
        let est = PrecisionClock.estimateAnchor(from: samples)
        XCTAssertNotNil(est)
        XCTAssertTrue(est!.usedIntervalIntersection)
        XCTAssertEqual(est!.anchor, trueAnchor, accuracy: 0.05)
        XCTAssertLessThan(est!.uncertainty, 0.05)

        // A single sample has the old ±0.5s ambiguity but no RTT/2 bias.
        let single = PrecisionClock.estimateAnchor(from: [samples[0]])!
        XCTAssertLessThanOrEqual(abs(single.anchor - trueAnchor), 0.5 + 0.04)
    }

    func testSchedulePolicyTimeline() {
        let sale = Date(timeIntervalSince1970: 1_900_000_000)
        XCTAssertEqual(HuntSchedulePolicy.decide(saleTime: sale, now: sale.addingTimeInterval(-600)), .idle)
        XCTAssertEqual(HuntSchedulePolicy.decide(saleTime: sale, now: sale.addingTimeInterval(-120)), .warmUpDevice)
        XCTAssertEqual(HuntSchedulePolicy.decide(saleTime: sale, now: sale.addingTimeInterval(-59)), .startHunt)
        XCTAssertEqual(HuntSchedulePolicy.decide(saleTime: sale, now: sale.addingTimeInterval(30)), .startHunt)
        XCTAssertEqual(HuntSchedulePolicy.decide(saleTime: sale, now: sale.addingTimeInterval(3600)), .missed, "Never fire hours late")
        XCTAssertTrue(HuntSchedulePolicy.needsKeepAwake(saleTimes: [sale], now: sale.addingTimeInterval(-300)))
        XCTAssertFalse(HuntSchedulePolicy.needsKeepAwake(saleTimes: [sale], now: sale.addingTimeInterval(-3600)))
    }

    func testLANFramingAndPairingProof() throws {
        let task = HuntTaskItem(title: "SP", productURL: "https://shopee.vn/product/1/2")
        let msgs: [LANEnvelope<LANClientMessage>] = [
            .init(body: .upsertTask(task)),
            .init(body: .runNow(taskID: task.id, dryRun: true)),
            .init(body: .stop)
        ]
        var stream = Data()
        for m in msgs { stream.append(try LANFrameCodec.encode(m)) }

        var buffer = LANFrameCodec.StreamBuffer()
        var frames: [Data] = []
        // Feed in awkward 7-byte chunks to exercise partial frames.
        var i = stream.startIndex
        while i < stream.endIndex {
            let j = min(i + 7, stream.endIndex)
            frames += try buffer.append(Data(stream[i..<j]))
            i = j
        }
        XCTAssertEqual(frames.count, 3)
        let decoded = try frames.map { try LANFrameCodec.decode(LANEnvelope<LANClientMessage>.self, from: $0) }
        XCTAssertEqual(decoded.map(\.body), msgs.map(\.body))

        let nonce = ShopeeLAN.makeNonce()
        let good = ShopeeLAN.proof(pairingCode: "123456", nonce: nonce)
        XCTAssertTrue(ShopeeLAN.proofsMatch(good, ShopeeLAN.proof(pairingCode: "123456", nonce: nonce)))
        XCTAssertFalse(ShopeeLAN.proofsMatch(good, ShopeeLAN.proof(pairingCode: "654321", nonce: nonce)))
        XCTAssertFalse(good.contains("123456"))

        var big = LANFrameCodec.StreamBuffer()
        XCTAssertThrowsError(try big.append(Data([0xFF, 0xFF, 0xFF, 0xFF])))
    }

    // Layout observed on Shopee VN iOS (2026-11-25): "Chỉ còn" sheet, "Tổng cộng" bar, stepper quantity,
    // gift/insurance "x1" rows, radio-list payment with a pixel-detected tick.
    func testRealDeviceLayout2026() {
        func b(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 0.2) -> ScreenTextBox {
            ScreenTextBox(text: t, frame: CGRect(x: x, y: y - 0.008, width: w, height: 0.016))
        }
        let sheet = [b("Chỉ còn: 693", 0.36, 0.20), b("Phân loại", 0.03, 0.46), b("Cửa trước", 0.03, 0.51), b("Cửa trên", 0.22, 0.51),
                     b("Số lượng", 0.03, 0.57), b("Mua ngay", 0.4, 0.93)]
        XCTAssertEqual(ShopeeScreenClassifier.classify(sheet), .variantSheet)

        let top = [b("Thanh toán", 0.38, 0.08), b("(+84) 909 000 000", 0.3, 0.14), b("16 Đường A, Quận 1", 0.07, 0.165, 0.5),
                   b("Nước giặt OMO Matic Cửa trên 3.8KG", 0.245, 0.305, 0.7), b("Cửa trên", 0.245, 0.321, 0.11),
                   b("325.999đ 349.000đ", 0.245, 0.373, 0.28), b("- 1 +", 0.80, 0.371, 0.15),
                   b("Bảo hiểm bảo vệ người tiêu dùng", 0.13, 0.442, 0.45), b("3.999đ x1", 0.79, 0.443, 0.14),
                   b("[HC Gift] Giấy thơm", 0.13, 0.50, 0.4), b("x1", 0.80, 0.50, 0.05), b("Miễn phí", 0.88, 0.50, 0.1),
                   b("Phương thức vận chuyển", 0.05, 0.55, 0.4),
                   b("Tổng cộng 325.999đ", 0.36, 0.935, 0.3), b("Đặt hàng", 0.75, 0.935, 0.2)]
        XCTAssertEqual(ShopeeScreenClassifier.classify(top), .checkoutScreen)

        let pay = [b("Phương thức thanh toán", 0.05, 0.40, 0.45), b("Xem tất cả", 0.78, 0.40, 0.18),
                   b("ShopeePay", 0.07, 0.43, 0.2), b("VCB", 0.18, 0.47, 0.1), b("*99**", 0.80, 0.47, 0.08),
                   b("SPayLater (22.668.579đ)", 0.18, 0.52, 0.4),
                   b("Chi tiết thanh toán", 0.05, 0.66, 0.4),
                   b("Tổng tiền hàng", 0.05, 0.69, 0.3), b("349.000đ", 0.82, 0.69, 0.15),
                   b("Tổng tiền phí vận chuyển", 0.05, 0.72, 0.4), b("26.700đ", 0.84, 0.72, 0.13),
                   b("Ưu đãi sản phẩm", 0.05, 0.75, 0.3), b("-23.001đ", 0.82, 0.75, 0.15),
                   b("Giảm giá phí vận chuyển", 0.05, 0.78, 0.4), b("-26.700đ", 0.82, 0.78, 0.15),
                   b("Tổng thanh toán", 0.05, 0.81, 0.3), b("325.999đ", 0.82, 0.81, 0.15),
                   b("Tổng cộng 325.999đ", 0.36, 0.935, 0.3), b("Đặt hàng", 0.75, 0.935, 0.2)]
        let snap = ShopeeOCRCheckoutParser.parse(pages: [
            CheckoutPageRead(boxes: top),
            CheckoutPageRead(boxes: pay, selectionMarkerYs: [0.47], coinToggleOn: false)
        ])
        XCTAssertEqual(snap.finalTotal, 325_999)
        XCTAssertEqual(snap.subtotal, 349_000)
        XCTAssertEqual(snap.shippingFee, 26_700)
        XCTAssertEqual(snap.voucherDiscount, 49_701)
        XCTAssertEqual(snap.quantity, 1, "Gift and insurance x1 rows must not count")
        XCTAssertEqual(snap.variantLabel, "Cửa trên")
        XCTAssertEqual(snap.paymentMethod, .shopeePay, "Linked VCB card belongs to the ShopeePay group")
        XCTAssertTrue(snap.appliedVoucherSlots.contains(.freeship))
        XCTAssertFalse(snap.usesShopeeCoins)

        // Stepper OCR variants seen on device.
        for variant in ["1 +", "- 1", "−1+"] {
            var t = top
            t[6] = b(variant, 0.86, 0.371, 0.09)
            XCTAssertEqual(ShopeeOCRCheckoutParser.parse(t).quantity, 1, variant)
        }

        // Two ticks (or none with a radio list) → ambiguous → unknown.
        let twoTicks = ShopeeOCRCheckoutParser.parse(pages: [CheckoutPageRead(boxes: pay, selectionMarkerYs: [0.47, 0.52])])
        XCTAssertEqual(twoTicks.paymentMethod, .unknown)

        // Bottom bar and detail total disagree → unreadable (fail closed).
        var mismatch = pay
        mismatch[mismatch.count - 2] = b("Tổng cộng 300.000đ", 0.36, 0.935, 0.3)
        XCTAssertNil(ShopeeOCRCheckoutParser.parse(pages: [CheckoutPageRead(boxes: mismatch)]).finalTotal)
    }

    func testVoucherHuntPlanNextDropInVietnamTime() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = VoucherHuntPlan.vietnam
        let at = { (h: Int, m: Int) in cal.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: h, minute: m))! }
        let plan = VoucherHuntPlan(enabled: true)
        XCTAssertEqual(plan.nextDrop(after: at(8, 59)), at(9, 0))
        XCTAssertEqual(plan.nextDrop(after: at(9, 0).addingTimeInterval(10)), at(9, 0), "A drop in progress is still current")
        XCTAssertEqual(plan.nextDrop(after: at(9, 1)), at(12, 0))
        XCTAssertEqual(plan.nextDrop(after: at(19, 0)), cal.date(byAdding: .day, value: 1, to: at(9, 0)))
        var ran = plan; ran.lastRunDrop = at(9, 0)
        XCTAssertEqual(ran.nextDrop(after: at(8, 59)), at(12, 0), "Already-run drop is skipped")
    }

    func testVoucherScreenClaimablesAndVariantSheetGroups() {
        func b(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 0.2) -> ScreenTextBox {
            ScreenTextBox(text: t, frame: CGRect(x: x, y: y - 0.008, width: w, height: 0.016))
        }
        let screen = [b("Giảm 20% Giảm tối đa 50k", 0.3, 0.30, 0.4), b("Lưu", 0.82, 0.30, 0.1),
                      b("Freeship tối đa 30k", 0.3, 0.45, 0.4), b("Dùng ngay", 0.8, 0.45, 0.15),
                      b("Giảm 15k", 0.3, 0.60, 0.3), b("Lưu", 0.82, 0.60, 0.1)]
        let c = ShopeeVoucherScreenParser.claimables(in: screen)
        XCTAssertEqual(c.map(\.title), ["Giảm 20% Giảm tối đa 50k", "Giảm 15k"])

        // 2-column "Siêu Voucher" grid: buttons at the bottom of each card, both columns.
        let grid = [b("giảm 25%", 0.23, 0.52, 0.15), b("Giảm tối đa 100kđ", 0.23, 0.545, 0.2), b("Lưu", 0.25, 0.575, 0.15),
                    b("giảm 20%", 0.70, 0.52, 0.15), b("Giảm tối đa 300kđ", 0.70, 0.545, 0.2), b("Đã hết mã", 0.70, 0.575, 0.2)]
        let g2 = ShopeeVoucherScreenParser.claimables(in: grid)
        XCTAssertEqual(g2.count, 1)
        XCTAssertEqual(g2.first?.title, "giảm 25% Giảm tối đa 100kđ")

        let sheet = [b("Chỉ còn: 693", 0.36, 0.20), b("Phân loại", 0.03, 0.46), b("Cửa trước", 0.03, 0.51), b("Cửa trên", 0.22, 0.51),
                     b("Kích cỡ", 0.03, 0.57), b("S", 0.03, 0.61, 0.05), b("M", 0.15, 0.61, 0.05),
                     b("Số lượng", 0.03, 0.67), b("Mua ngay", 0.4, 0.93)]
        let g = ShopeeVariantSheetParser.groups(in: sheet)
        XCTAssertEqual(g.map(\.name), ["Phân loại", "Kích cỡ"])
        XCTAssertEqual(g.first?.options, ["Cửa trước", "Cửa trên"])
        XCTAssertEqual(g.last?.options, ["S", "M"])
    }

    func testCleanProductTitleStripsBadges() {
        XCTAssertEqual(ShopeeCoreText.cleanProductTitle("Eô xử lý Mall Nước giặt OMO Matic Chuyên Gia Giữ Màu 3.8KG"), "Nước giặt OMO Matic Chuyên Gia Giữ Màu 3.8KG")
        XCTAssertEqual(ShopeeCoreText.cleanProductTitle("=8 Xử lý Mall Nước giặt OMO Matic 3.8KG"), "Nước giặt OMO Matic 3.8KG")
        XCTAssertEqual(ShopeeCoreText.cleanProductTitle("Mall Áo thun nam cổ tròn"), "Áo thun nam cổ tròn")
        XCTAssertEqual(ShopeeCoreText.cleanProductTitle("Áo thun nam cổ tròn hàng hiệu"), "Áo thun nam cổ tròn hàng hiệu")
    }

    func testPreSaleReminderPageAndSaleTimeBanner() {
        let page = [
            ScreenTextBox(text: "Mở bán vào 06 Thg 11, 07:00", frame: CGRect(x: 0.05, y: 0.55, width: 0.6, height: 0.03)),
            ScreenTextBox(text: "Nhắc nhở tôi", frame: CGRect(x: 0.55, y: 0.92, width: 0.4, height: 0.05))
        ]
        XCTAssertEqual(ShopeeScreenClassifier.classify(page), .notOnSaleYet, "Must pull-to-refresh, not reopen the link")

        var cal = Calendar(identifier: .gregorian); cal.timeZone = VoucherHuntPlan.vietnam
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 20))!
        XCTAssertEqual(ShopeeSaleTimeParser.saleTime(in: page, now: now), cal.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 7)))
        let jan = cal.date(from: DateComponents(year: 2026, month: 12, day: 30))!
        let b = [ScreenTextBox(text: "Mở bán vào 02 Thg 1, 12:00", frame: .zero)]
        XCTAssertEqual(ShopeeSaleTimeParser.saleTime(in: b, now: jan), cal.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 12)))
    }

    func testOnlyPriceViolationsAreRetryable() throws {
        let rules = CheckoutRuleSet(maxTotal: 250_000, allowedPaymentMethods: [.shopeePay], dryRun: true)
        let tooExpensive = CheckoutSnapshot(finalTotal: 275_999, paymentMethod: .shopeePay, variantLabel: "Cửa trên", quantity: 1)
        let r1 = CheckoutRuleEngine.evaluate(snapshot: tooExpensive, rules: rules, expectedVariants: ["Cửa trên"])
        XCTAssertTrue(r1.onlyPriceViolations)

        var wrongVariant = tooExpensive
        wrongVariant.variantLabel = "Cửa trước"
        let r2 = CheckoutRuleEngine.evaluate(snapshot: wrongVariant, rules: rules, expectedVariants: ["Cửa trên"])
        XCTAssertFalse(r2.onlyPriceViolations, "Wrong variant must stop immediately, never retry")

        XCTAssertEqual(rules.effectivePriceRetryLimit, 6)
        let legacy = #"{"maxTotal":1,"allowedPaymentMethods":["cod"],"requiredVoucherSlots":[],"requireExactVariant":true,"expectedQuantity":1,"allowShopeeCoins":false,"dryRun":true}"#
        XCTAssertNil(try JSONDecoder().decode(CheckoutRuleSet.self, from: Data(legacy.utf8)).priceRetryLimit, "Old saved tasks still decode")
    }
}
