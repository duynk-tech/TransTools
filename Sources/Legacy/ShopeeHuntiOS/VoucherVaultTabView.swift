import ShopeeCore
import SwiftUI
#if os(iOS)
import UIKit

struct VoucherVaultTabView: View {
    @EnvironmentObject private var store: ShopeeHuntiOSStore

    @State private var showAddVoucher = false
    @State private var simulatorSubtotalText = "250000"
    @State private var copiedToast = ""

    private var simulatedSubtotal: Int {
        max(0, Int(simulatorSubtotalText.filter(\.isNumber)) ?? 250_000)
    }

    private var simulatedPlan: VoucherCombinationPlan {
        MultiSlotVoucherOptimizer.bestCombination(
            from: store.vouchers,
            subtotal: simulatedSubtotal,
            shippingFee: 25_000,
            allowedPayments: [.cod, .shopeePay],
            webOnly: false,
            at: PrecisionClock.shared.now()
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    openShopeeAppVoucherCard
                    optimizerSimulatorCard

                    if !copiedToast.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(ShopeeTheme.emerald)
                            Text(copiedToast)
                                .font(.caption.weight(.semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(ShopeeTheme.emerald.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    ForEach(VoucherSlot.allCases) { slot in
                        let items = store.vouchers.filter { $0.slot == slot }
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(slot.displayName, systemImage: ShopeeTheme.slotIcon(slot))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(ShopeeTheme.slotColor(slot))
                                Spacer()
                                Text("\(items.count) mã")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 4)

                            if items.isEmpty {
                                Text("Chưa có mã trong nhóm này. Bấm + để thêm hoặc đồng bộ từ Mac.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            } else {
                                ForEach(items) { voucher in
                                    VoucherTicketCard(
                                        voucher: voucher,
                                        onCopyCode: {
                                            UIPasteboard.general.string = voucher.code
                                            ShopeeHaptics.notify(.success)
                                            copiedToast = "Đã sao chép mã \(voucher.code) — dán ngay vào App Shopee!"
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { copiedToast = "" }
                                        },
                                        onToggleUsed: {
                                            if let idx = store.vouchers.firstIndex(where: { $0.id == voucher.id }) {
                                                store.vouchers[idx].isUsed.toggle()
                                                store.saveVouchers()
                                                ShopeeHaptics.impact(.light)
                                            }
                                        }
                                    )
                                    .contextMenu {
                                        if !voucher.code.isEmpty {
                                            Button("Sao chép mã", systemImage: "doc.on.doc") {
                                                UIPasteboard.general.string = voucher.code
                                            }
                                        }
                                        Button("Xóa mã", systemImage: "trash", role: .destructive) {
                                            store.deleteVoucher(id: voucher.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(ShopeeTheme.groupedBackground)
            .navigationTitle("Kho mã 3 tầng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        ShopeeHaptics.impact(.light)
                        showAddVoucher = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(ShopeeTheme.orange)
                    }
                }
            }
            .sheet(isPresented: $showAddVoucher) {
                AddVoucherSheet { v in
                    store.addVoucher(v)
                    ShopeeHaptics.notify(.success)
                }
            }
        }
    }

    private var openShopeeAppVoucherCard: some View {
        Button {
            ShopeeHaptics.impact(.medium)
            UIApplication.shared.open(ShopeeCoreLink.nativeAppVoucherHubURL())
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "ticket.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(ShopeeTheme.coral, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mở App Shopee để lưu mã App-only")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Text("Nhảy thẳng sang ứng dụng Shopee thật (không qua web)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ShopeeTheme.orange)
            }
            .padding(12)
            .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var optimizerSimulatorCard: some View {
        let plan = simulatedPlan
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Mô phỏng tối ưu 3 tầng mã", systemImage: "wand.and.stars")
                    .font(.subheadline.weight(.bold))
                Spacer()
                HStack(spacing: 4) {
                    Text("Đơn:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("250000", text: $simulatorSubtotalText)
                        .keyboardType(.numberPad)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .frame(width: 76)
                        .textFieldStyle(.roundedBorder)
                }
            }

            HStack(spacing: 8) {
                slotSummaryPill("Shop", value: plan.estimatedShopSavings, tint: ShopeeTheme.orange)
                slotSummaryPill("Sàn", value: plan.estimatedPlatformSavings, tint: ShopeeTheme.coral)
                slotSummaryPill("Ship", value: plan.estimatedFreeshipSavings, tint: ShopeeTheme.emerald)
            }

            HStack {
                Text("Tổng giảm tối ưu:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(ShopeeCoreText.formatMoney(plan.totalEstimatedSavings))
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(ShopeeTheme.emerald)
                Spacer()
                Text("Còn \(ShopeeCoreText.formatMoney(plan.estimatedFinalTotal))")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(ShopeeTheme.orange)
            }
        }
        .padding(14)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(ShopeeTheme.orange.opacity(0.18), lineWidth: 1)
        )
    }

    private func slotSummaryPill(_ name: String, value: Int, tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(name)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value > 0 ? "-\(ShopeeCoreText.formatMoney(value))" : "—")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(value > 0 ? tint : .secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct AddVoucherSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var code = ""
    @State private var shopName = ""
    @State private var slot: VoucherSlot = .platform
    @State private var discountPercentText = ""
    @State private var fixedDiscountText = ""
    @State private var maxDiscountText = ""
    @State private var minSpendText = ""
    @State private var isAppOnly = true
    let onAdd: (VaultVoucher) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        parseFromClipboard()
                    } label: {
                        Label("Tự điền từ Clipboard", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ShopeeTheme.orange)
                    }
                }
                Section("Thông tin mã") {
                    TextField("Tên mô tả (vd: Giảm 20% tối đa 50k)", text: $title)
                    TextField("Mã nhập tay (tùy chọn)", text: $code).textInputAutocapitalization(.characters)
                    Picker("Tầng mã", selection: $slot) {
                        ForEach(VoucherSlot.allCases) { s in Text(s.displayName).tag(s) }
                    }
                    if slot == .shop { TextField("Tên Shop áp dụng", text: $shopName) }
                }
                Section("Giá trị giảm & Điều kiện") {
                    TextField("Giảm theo %", text: $discountPercentText).keyboardType(.numberPad)
                    TextField("Giảm cố định VNĐ", text: $fixedDiscountText).keyboardType(.numberPad)
                    TextField("Giảm tối đa VNĐ", text: $maxDiscountText).keyboardType(.numberPad)
                    TextField("Đơn tối thiểu VNĐ", text: $minSpendText).keyboardType(.numberPad)
                    Toggle("Mã App-only (App Shopee)", isOn: $isAppOnly)
                }
            }
            .navigationTitle("Thêm mã giảm giá")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Thêm") {
                        onAdd(VaultVoucher(
                            code: code.trimmingCharacters(in: .whitespacesAndNewlines),
                            title: title.isEmpty ? (code.isEmpty ? slot.displayName : code) : title,
                            slot: slot,
                            shopName: shopName.trimmingCharacters(in: .whitespacesAndNewlines),
                            discountPercent: Int(discountPercentText.filter(\.isNumber)) ?? 0,
                            fixedDiscount: Int(fixedDiscountText.filter(\.isNumber)) ?? 0,
                            maxDiscount: Int(maxDiscountText.filter(\.isNumber)) ?? 0,
                            minSpend: Int(minSpendText.filter(\.isNumber)) ?? 0,
                            isAppOnly: isAppOnly
                        ))
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }

    private func parseFromClipboard() {
        let raw = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        title = String(raw.prefix(80))
        let folded = ShopeeCoreText.fold(raw)
        if folded.contains("freeship") || folded.contains("van chuyen") { slot = .freeship }
        else if folded.contains("cua shop") { slot = .shop }
        else { slot = .platform }
        if let pctMatch = folded.range(of: #"(\d{1,2})\s*%"#, options: .regularExpression) {
            discountPercentText = String(folded[pctMatch]).filter(\.isNumber)
        }
        let amounts = ShopeeCoreText.parseMoney(in: raw)
        if amounts.count >= 2 {
            maxDiscountText = "\(amounts[0])"
            minSpendText = "\(amounts[1])"
        } else if amounts.count == 1 {
            if discountPercentText.isEmpty { fixedDiscountText = "\(amounts[0])" }
            else { maxDiscountText = "\(amounts[0])" }
        }
        ShopeeHaptics.notify(.success)
    }
}
#endif
