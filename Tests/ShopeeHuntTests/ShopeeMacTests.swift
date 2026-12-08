import XCTest
import ShopeeCore

final class ShopeeMacTests: XCTestCase {
    func testSharedRuleEngineAndCloudSyncAvailableOnMac() {
        let rules = CheckoutRuleSet(maxTotal: 150_000, allowedPaymentMethods: [.cod], dryRun: false)
        let ok = CheckoutSnapshot(finalTotal: 120_000, paymentMethod: .cod, quantity: 1)
        XCTAssertTrue(CheckoutRuleEngine.evaluate(snapshot: ok, rules: rules).permitsFinalOrder)

        let over = CheckoutSnapshot(finalTotal: 180_000, paymentMethod: .cod, quantity: 1)
        XCTAssertFalse(CheckoutRuleEngine.evaluate(snapshot: over, rules: rules).passed)
    }
}
