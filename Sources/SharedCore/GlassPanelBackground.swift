import SwiftUI
import AppKit

/// Glass background shared by the menu bar panel, tool panel, mascot wheel, quick subtitle and
/// command palette (FR-017b, contracts/shell-ui.md §6).
///
/// macOS 26+ draws the system Liquid Glass (`NSGlassEffectView`); older systems draw the
/// popover material. Either way a tint sits on top, so text keeps 4.5:1 on any wallpaper
/// (`DesignSystemTests.testGlassTextOverWorstCaseWallpaper`), and a thin light rim along the
/// top edge gives the glass its edge. "Increase contrast" thickens the tint and draws a firm
/// border; "Reduce transparency" draws the tint solid.
public struct GlassPanelBackground: View {
    public var cornerRadius: CGFloat
    /// When set, the panel has a popover arrow on `arrowEdge`, its tip this far from the
    /// leading edge (top/bottom) or the top edge (leading/trailing) (see `ArrowPanelShape`).
    public var arrowX: CGFloat?
    public var arrowEdge: Edge
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(cornerRadius: CGFloat = 14, arrowX: CGFloat? = nil, arrowEdge: Edge = .top) {
        self.cornerRadius = cornerRadius
        self.arrowX = arrowX
        self.arrowEdge = arrowEdge
    }

    public var body: some View {
        if let arrowX {
            layers(ArrowPanelShape(cornerRadius: cornerRadius, arrowX: arrowX, edge: arrowEdge))
        } else {
            layers(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    private func layers<S: InsettableShape>(_ shape: S) -> some View {
        let dark = colorScheme == .dark
        let increased = contrast == .increased
        return ZStack {
            if !reduceTransparency { GlassMaterial(cornerRadius: cornerRadius) }
            TransToolsSurface.glassTint.color
                .opacity(TransToolsSurface.glassTintOpacity(dark: dark, increasedContrast: increased,
                                                            reduceTransparency: reduceTransparency))
        }
        .clipShape(shape)
        .overlay {
            if increased {
                shape.strokeBorder(Color.primary.opacity(0.45), lineWidth: 1)
            } else {
                // Liquid Glass edge: a light rim that fades down the sides, over a faint outline.
                shape.strokeBorder(Color.primary.opacity(dark ? 0.16 : 0.10), lineWidth: 1)
                shape.inset(by: 0.5).strokeBorder(
                    LinearGradient(colors: [.white.opacity(dark ? 0.22 : 0.85), .white.opacity(0)],
                                   startPoint: .top, endPoint: .center),
                    lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A rounded panel with a small arrow on one edge, like `NSPopover`: on the top edge it points up
/// at the menu bar item that opened it. The `arrowHeight` points of the frame on that edge hold
/// only the arrow, so lay the content out inside them.
public struct ArrowPanelShape: InsettableShape {
    public static let arrowHeight: CGFloat = 9
    public static let arrowWidth: CGFloat = 24
    public var cornerRadius: CGFloat
    /// The tip, from the leading edge (top/bottom arrows) or the top edge (leading/trailing
    /// arrows); kept clear of the rounded corners.
    public var arrowX: CGFloat
    public var edge: Edge
    private var insetAmount: CGFloat = 0

    public init(cornerRadius: CGFloat, arrowX: CGFloat, edge: Edge = .top) {
        self.cornerRadius = cornerRadius
        self.arrowX = arrowX
        self.edge = edge
    }

    public func path(in rect: CGRect) -> Path {
        // Other edges reuse the top-arrow path, flipped or transposed into place.
        let transposed = CGRect(x: 0, y: 0, width: rect.height, height: rect.width)
        switch edge {
        case .top:
            return topArrowPath(in: rect)
        case .bottom:
            return topArrowPath(in: rect)
                .applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.minY + rect.maxY))
        case .leading:
            return topArrowPath(in: transposed)
                .applying(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: rect.minX, ty: rect.minY))
        case .trailing:
            return topArrowPath(in: transposed)
                .applying(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: rect.maxX, ty: rect.minY))
        }
    }

    private func topArrowPath(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let h = Self.arrowHeight, w = Self.arrowWidth
        let top = r.minY + h
        let radius = max(0, cornerRadius - insetAmount)
        let body = Path(roundedRect: CGRect(x: r.minX, y: top, width: r.width, height: max(0, r.maxY - top)),
                        cornerRadius: radius, style: .continuous)
        let x = min(max(arrowX, r.minX + radius + w / 2), r.maxX - radius - w / 2)
        // Concave flanks into a rounded tip, the shape of the system popover arrow.
        var arrow = Path()
        arrow.move(to: CGPoint(x: x - w / 2, y: top + 1))
        arrow.addCurve(to: CGPoint(x: x - 2.2, y: r.minY + 1.2),
                       control1: CGPoint(x: x - w / 2 + 6, y: top), control2: CGPoint(x: x - 4.6, y: r.minY + 3.2))
        arrow.addQuadCurve(to: CGPoint(x: x + 2.2, y: r.minY + 1.2), control: CGPoint(x: x, y: r.minY - 0.4))
        arrow.addCurve(to: CGPoint(x: x + w / 2, y: top + 1),
                       control1: CGPoint(x: x + 4.6, y: r.minY + 3.2), control2: CGPoint(x: x + w / 2 - 6, y: top))
        arrow.closeSubpath()
        return body.union(arrow)
    }

    public func inset(by amount: CGFloat) -> ArrowPanelShape {
        var shape = self
        shape.insetAmount += amount
        return shape
    }
}

/// The system glass behind the tint: Liquid Glass on macOS 26+, the popover material before.
private struct GlassMaterial: View {
    var cornerRadius: CGFloat

    var body: some View {
        if #available(macOS 26.0, *) {
            LiquidGlassView(cornerRadius: cornerRadius)
        } else {
            VisualEffectMaterial(material: .popover)
        }
    }
}

@available(macOS 26.0, *)
private struct LiquidGlassView: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = cornerRadius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        view.cornerRadius = cornerRadius
    }
}

/// `NSVisualEffectView` blending with whatever is behind the window.
public struct VisualEffectMaterial: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    /// Forces light or dark blending, for surfaces that never follow the system appearance.
    public var appearance: NSAppearance.Name?

    public init(material: NSVisualEffectView.Material, appearance: NSAppearance.Name? = nil) {
        self.material = material
        self.appearance = appearance
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = appearance.flatMap(NSAppearance.init(named:))
        return view
    }

    public func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.appearance = appearance.flatMap(NSAppearance.init(named:))
    }
}

/// Secondary and tertiary text colours with tested contrast. SwiftUI on macOS draws the
/// hierarchical `.secondary` / `.tertiary` as the primary colour at low opacity (about 3:1 on
/// white, worse on glass), so panels use these instead.
public extension ShapeStyle where Self == Color {
    static var glassSecondary: Color { TransToolsSurface.glassSecondaryText.color }
    static var glassTertiary: Color { TransToolsSurface.glassTertiaryText.color }
}

public extension View {
    /// Glass background plus the text colours that are proven readable on it. Inside the panel
    /// use `.glassSecondary` / `.glassTertiary` for lesser text (see above).
    /// With `arrowX`, the panel gets a popover arrow on top (`ArrowPanelShape`); pad the content
    /// down by `ArrowPanelShape.arrowHeight` first.
    func glassPanelStyle(cornerRadius: CGFloat = 14, arrowX: CGFloat? = nil) -> some View {
        self
            .foregroundStyle(TransToolsSurface.glassText.color, TransToolsSurface.glassSecondaryText.color,
                             TransToolsSurface.glassTertiaryText.color)
            .background(GlassPanelBackground(cornerRadius: cornerRadius, arrowX: arrowX))
            .clipShape(arrowX.map { AnyShape(ArrowPanelShape(cornerRadius: cornerRadius, arrowX: $0)) }
                       ?? AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }
}

/// A soft separator for glass panels; the system `Divider` reads too dark over the tint.
public struct PanelHairline: View {
    public init() {}
    public var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}
