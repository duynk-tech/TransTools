import ShopeeCore
import SwiftUI
#if os(iOS)
import UIKit

enum ShopeeTheme {
    static let orange = Color(red: 1.0, green: 0.34, blue: 0.13)
    static let coral = Color(red: 0.93, green: 0.23, blue: 0.14)
    static let gold = Color(red: 1.0, green: 0.72, blue: 0.0)
    static let emerald = Color(red: 0.10, green: 0.68, blue: 0.42)
    static let indigo = Color(red: 0.35, green: 0.34, blue: 0.84)

    static let heroGradient = LinearGradient(
        colors: [
            Color(red: 1.00, green: 0.47, blue: 0.16),
            Color(red: 0.94, green: 0.26, blue: 0.14),
            Color(red: 0.82, green: 0.15, blue: 0.13)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let groupedBackground = Color(.systemGroupedBackground)

    static func slotColor(_ slot: VoucherSlot) -> Color {
        switch slot {
        case .shop: return orange
        case .platform: return coral
        case .freeship: return emerald
        }
    }

    static func slotIcon(_ slot: VoucherSlot) -> String {
        switch slot {
        case .shop: return "storefront.fill"
        case .platform: return "ticket.fill"
        case .freeship: return "shippingbox.fill"
        }
    }

    static func statusColor(_ status: HuntRunStatus) -> Color {
        switch status {
        case .done, .dryRunPassed: return emerald
        case .blockedByRule, .failed: return .red
        case .needsUserAction, .running, .preWarming, .claimingVoucher: return orange
        case .scheduled: return .blue
        case .stopped: return .secondary
        }
    }
}

enum ShopeeHaptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}

// MARK: - Product Thumbnail

struct ProductThumbnailView: View {
    let urlString: String
    var size: CGFloat = 62

    var body: some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [ShopeeTheme.orange.opacity(0.16), ShopeeTheme.coral.opacity(0.22)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "bag.fill")
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(ShopeeTheme.orange)
        }
    }
}

// MARK: - Rule Chip & Status Pill

struct RuleChipBadge: View {
    let text: String
    var icon: String? = nil
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(0.12), in: Capsule())
    }
}

struct StatusPillBadge: View {
    let status: HuntRunStatus

    var body: some View {
        let color = ShopeeTheme.statusColor(status)
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(status.displayName)
                .font(.caption2.weight(.bold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color.opacity(0.13), in: Capsule())
    }
}

// MARK: - Coupon Ticket Card

struct VoucherTicketCard: View {
    let voucher: VaultVoucher
    let onCopyCode: () -> Void
    let onToggleUsed: () -> Void

    var body: some View {
        let accent = ShopeeTheme.slotColor(voucher.slot)
        HStack(spacing: 0) {
            // Left stub
            VStack(spacing: 5) {
                Image(systemName: ShopeeTheme.slotIcon(voucher.slot))
                    .font(.title3.weight(.bold))
                Text(voucher.slot == .freeship ? "SHIP" : (voucher.slot == .shop ? "SHOP" : "SÀN"))
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
            }
            .foregroundStyle(.white)
            .frame(width: 68)
            .frame(maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [accent, accent.opacity(0.82)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

            // Ticket info
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Text(voucher.title)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                        .strikethrough(voucher.isUsed, color: .secondary)
                    Spacer(minLength: 4)
                    if voucher.isAppOnly {
                        RuleChipBadge(text: "App-only", icon: "iphone", tint: .purple)
                    }
                }

                HStack(spacing: 8) {
                    if voucher.discountPercent > 0 {
                        Text("Giảm \(voucher.discountPercent)%")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(accent)
                    } else if voucher.fixedDiscount > 0 {
                        Text("Giảm \(ShopeeCoreText.formatMoney(voucher.fixedDiscount))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(accent)
                    }
                    if voucher.maxDiscount > 0 {
                        Text("Tối đa \(ShopeeCoreText.formatMoney(voucher.maxDiscount))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if voucher.minSpend > 0 {
                        Text("Đơn từ \(ShopeeCoreText.formatMoney(voucher.minSpend))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 8) {
                    if !voucher.code.isEmpty {
                        Button(action: onCopyCode) {
                            HStack(spacing: 4) {
                                Text(voucher.code)
                                    .font(.caption2.monospaced().weight(.bold))
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 10))
                            }
                            .foregroundStyle(accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    if !voucher.shopName.isEmpty {
                        Text(voucher.shopName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(action: onToggleUsed) {
                        Text(voucher.isUsed ? "Đã dùng" : "Còn hạn")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(voucher.isUsed ? .secondary : ShopeeTheme.emerald)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
        .background(ShopeeTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .opacity(voucher.isUsed ? 0.62 : 1.0)
    }
}

// MARK: - Countdown Formatting

enum CountdownFormatter {
    static func string(from target: Date, now: Date) -> String {
        let diff = max(0, target.timeIntervalSince(now))
        if diff <= 0 { return "00:00:00" }
        let totalSeconds = Int(diff)
        let days = totalSeconds / 86400
        let hours = (totalSeconds % 86400) / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if days > 0 {
            return String(format: "%dd %02d:%02d:%02d", days, hours, minutes, seconds)
        }
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }
}
#endif
