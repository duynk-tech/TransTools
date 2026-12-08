import Foundation

// MARK: - Multi-Slot Voucher Optimizer (Shop + Platform + FreeShip)

public struct VoucherCombinationPlan: Equatable, Sendable {
    public let shopVoucher: VaultVoucher?
    public let platformVoucher: VaultVoucher?
    public let freeshipVoucher: VaultVoucher?
    public let estimatedShopSavings: Int
    public let estimatedPlatformSavings: Int
    public let estimatedFreeshipSavings: Int
    public let estimatedFinalTotal: Int

    public var totalEstimatedSavings: Int {
        estimatedShopSavings + estimatedPlatformSavings + estimatedFreeshipSavings
    }

    public var selectedVouchers: [VaultVoucher] {
        [shopVoucher, platformVoucher, freeshipVoucher].compactMap { $0 }
    }

    public var appliedSlots: Set<VoucherSlot> {
        Set(selectedVouchers.map(\.slot))
    }
}

public enum MultiSlotVoucherOptimizer {
    /// Finds the optimal 3-slot combination (Shop + Platform + FreeShip) for an order,
    /// taking into account Shopee's sequential discount model (Shop voucher reduces subtotal before Platform voucher minSpend).
    public static func bestCombination(
        from vault: [VaultVoucher],
        subtotal: Int,
        shippingFee: Int,
        shopID: String = "",
        shopName: String = "",
        allowedPayments: Set<CheckoutPaymentMethod> = [.cod],
        webOnly: Bool = false,
        at date: Date = Date()
    ) -> VoucherCombinationPlan {
        let eligible = vault.filter { v in
            guard v.isUsable(at: date) else { return false }
            if webOnly && v.isAppOnly { return false }
            if let reqPay = v.requiredPayment, !allowedPayments.isEmpty, !allowedPayments.contains(reqPay) {
                return false
            }
            if v.slot == .shop {
                if !v.shopID.isEmpty, !shopID.isEmpty, v.shopID != shopID {
                    return false
                }
                if v.shopID.isEmpty, !v.shopName.isEmpty, !shopName.isEmpty {
                    let a = ShopeeCoreText.fold(v.shopName)
                    let b = ShopeeCoreText.fold(shopName)
                    if !a.contains(b) && !b.contains(a) { return false }
                }
            }
            return true
        }

        let shopCandidates: [VaultVoucher?] = [nil] + eligible.filter { $0.slot == .shop }
        let platformCandidates: [VaultVoucher?] = [nil] + eligible.filter { $0.slot == .platform }
        let freeshipCandidates: [VaultVoucher?] = [nil] + eligible.filter { $0.slot == .freeship }

        var bestPlan = VoucherCombinationPlan(
            shopVoucher: nil,
            platformVoucher: nil,
            freeshipVoucher: nil,
            estimatedShopSavings: 0,
            estimatedPlatformSavings: 0,
            estimatedFreeshipSavings: 0,
            estimatedFinalTotal: max(0, subtotal + shippingFee)
        )

        for shop in shopCandidates {
            let shopSave: Int
            if let s = shop {
                guard subtotal >= s.minSpend else { continue }
                shopSave = s.estimatedSavings(subtotal: subtotal, shippingFee: shippingFee)
            } else {
                shopSave = 0
            }
            let afterShop = max(0, subtotal - shopSave)

            for platform in platformCandidates {
                let platSave: Int
                if let p = platform {
                    guard afterShop >= p.minSpend else { continue }
                    platSave = p.estimatedSavings(subtotal: afterShop, shippingFee: shippingFee)
                } else {
                    platSave = 0
                }
                let afterPlatform = max(0, afterShop - platSave)

                for ship in freeshipCandidates {
                    let shipSave: Int
                    if let f = ship {
                        guard subtotal >= f.minSpend else { continue }
                        shipSave = f.estimatedSavings(subtotal: subtotal, shippingFee: shippingFee)
                    } else {
                        shipSave = 0
                    }
                    let finalTotal = max(0, afterPlatform + max(0, shippingFee - shipSave))
                    let candidate = VoucherCombinationPlan(
                        shopVoucher: shop,
                        platformVoucher: platform,
                        freeshipVoucher: ship,
                        estimatedShopSavings: shopSave,
                        estimatedPlatformSavings: platSave,
                        estimatedFreeshipSavings: shipSave,
                        estimatedFinalTotal: finalTotal
                    )
                    if candidate.estimatedFinalTotal < bestPlan.estimatedFinalTotal ||
                        (candidate.estimatedFinalTotal == bestPlan.estimatedFinalTotal &&
                         candidate.selectedVouchers.count < bestPlan.selectedVouchers.count) {
                        bestPlan = candidate
                    }
                }
            }
        }

        return bestPlan
    }
}
