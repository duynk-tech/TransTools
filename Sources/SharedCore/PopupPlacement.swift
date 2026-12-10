import AppKit
import SwiftUI

/// All geometry is in AppKit global coordinates, including displays with negative origins.
public enum PopupPlacementResolver {
    public static func fit(_ proposed: CGRect, in visible: CGRect, margin: CGFloat = 12) -> CGRect {
        let area = visible.insetBy(dx: margin, dy: margin)
        let size = CGSize(width: min(proposed.width, max(1, area.width)),
                          height: min(proposed.height, max(1, area.height)))
        return CGRect(x: min(max(proposed.minX, area.minX), area.maxX - size.width),
                      y: min(max(proposed.minY, area.minY), area.maxY - size.height),
                      width: size.width, height: size.height)
    }

    public static func below(_ anchor: CGRect, size: CGSize, in visible: CGRect) -> CGRect {
        fit(CGRect(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 6,
                   width: size.width, height: size.height), in: visible)
    }

    /// Anchors directly below a menubar status item so the top arrow tip sits flush against the bottom edge of the menu bar without any gap.
    /// Falls back cleanly to the top-right corner under the menu bar if `anchor` is unpositioned or off-screen (e.g. at launch or hidden behind a MacBook notch).
    public static func menubar(anchor: CGRect, size: CGSize, in visible: CGRect) -> CGRect {
        let margin: CGFloat = 12
        let hasValidY = anchor.width > 1 && anchor.height > 1 && anchor.minY >= visible.maxY - 40 && anchor.minY <= visible.maxY + 80
        let hasValidX = anchor.width > 1 && anchor.midX >= visible.minX - 40 && anchor.midX <= visible.maxX + 40
        let topEdge = hasValidY ? min(anchor.minY, visible.maxY) : visible.maxY
        let clampedSize = CGSize(
            width: min(max(1, size.width), max(1, visible.width - 2 * margin)),
            height: min(max(1, size.height), max(1, topEdge - visible.minY - margin))
        )
        let proposedX = (hasValidY && hasValidX)
            ? (anchor.midX - clampedSize.width / 2)
            : (visible.maxX - clampedSize.width - margin)
        let x = min(max(proposedX, visible.minX + margin), visible.maxX - clampedSize.width - margin)
        // topEdge is the bottom edge of the status bar item (or visible.maxY fallback).
        // Placing frame.maxY flush at topEdge ensures the top arrow tip touches the menubar border directly.
        let targetY = topEdge - clampedSize.height
        let y = max(visible.minY + margin, targetY)
        return CGRect(x: x, y: y, width: clampedSize.width, height: clampedSize.height)
    }

    public static func finder(anchor: CGRect, size: CGSize, in visible: CGRect) -> CGRect {
        let area = visible.insetBy(dx: 12, dy: 12)
        let size = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let candidates = [
            CGRect(x: anchor.maxX - size.width, y: anchor.maxY + 8, width: size.width, height: size.height),
            CGRect(x: anchor.maxX + 8, y: anchor.maxY - size.height, width: size.width, height: size.height),
            CGRect(x: anchor.minX - size.width - 8, y: anchor.maxY - size.height, width: size.width, height: size.height)
        ]
        if let outside = candidates.first(where: { area.contains($0) }) { return outside }
        // Leave the title bar and traffic lights unobstructed when Finder fills the display.
        return fit(CGRect(x: anchor.maxX - size.width - 12, y: anchor.maxY - size.height - 76,
                          width: size.width, height: size.height), in: visible)
    }

    /// Which side of a popover its arrow is drawn on (the side facing the anchor).
    public enum ArrowEdge: Equatable, Sendable { case top, bottom, leading, trailing }

    public struct AnchoredPlacement: Equatable, Sendable {
        public let frame: CGRect
        public let arrowEdge: ArrowEdge
        /// Distance of the arrow tip from the popover's minX (top/bottom) or minY (leading/trailing).
        public let arrowOffset: CGFloat
    }

    /// Places a popover with an arrow next to `anchor` (for example selected text in another app).
    /// Tries below, above, right, then left; the first side with room wins, so the popover stays
    /// fully inside `visible` and never covers the anchor. When no side has room, the side with
    /// the most space is used and the frame is clamped onto the screen.
    public static func anchored(to anchor: CGRect, size: CGSize, in visible: CGRect,
                                gap: CGFloat = 8, margin: CGFloat = 8) -> AnchoredPlacement {
        let area = visible.insetBy(dx: margin, dy: margin)
        let size = CGSize(width: min(size.width, max(1, area.width)), height: min(size.height, max(1, area.height)))
        func clampX(_ x: CGFloat) -> CGFloat { min(max(x, area.minX), area.maxX - size.width) }
        func clampY(_ y: CGFloat) -> CGFloat { min(max(y, area.minY), area.maxY - size.height) }

        let below = CGRect(x: clampX(anchor.midX - size.width / 2), y: anchor.minY - gap - size.height,
                           width: size.width, height: size.height)
        let above = CGRect(x: clampX(anchor.midX - size.width / 2), y: anchor.maxY + gap,
                           width: size.width, height: size.height)
        let right = CGRect(x: anchor.maxX + gap, y: clampY(anchor.midY - size.height / 2),
                           width: size.width, height: size.height)
        let left = CGRect(x: anchor.minX - gap - size.width, y: clampY(anchor.midY - size.height / 2),
                          width: size.width, height: size.height)
        let options: [(CGRect, ArrowEdge, CGFloat)] = [
            (below, .top, anchor.minY - area.minY),
            (above, .bottom, area.maxY - anchor.maxY),
            (right, .leading, area.maxX - anchor.maxX),
            (left, .trailing, anchor.minX - area.minX),
        ]
        let fitting = options.first { area.contains($0.0) }
        let (raw, edge, _) = fitting ?? options.max { $0.2 < $1.2 }!
        let frame = fitting == nil
            ? CGRect(x: clampX(raw.minX), y: clampY(raw.minY), width: size.width, height: size.height)
            : raw

        let inset: CGFloat = 16
        let offset: CGFloat
        switch edge {
        case .top, .bottom:
            offset = min(max(anchor.midX - frame.minX, inset), frame.width - inset)
        case .leading, .trailing:
            offset = min(max(anchor.midY - frame.minY, inset), frame.height - inset)
        }
        return AnchoredPlacement(frame: frame, arrowEdge: edge, arrowOffset: offset)
    }

    public static func avoiding(_ proposed: CGRect, in visible: CGRect, obstacles: [CGRect]) -> CGRect {
        let initial = fit(proposed, in: visible)
        guard obstacles.contains(where: { $0.intersects(initial) }) else { return initial }
        let candidates = obstacles.flatMap { obstacle in
            [CGRect(x: obstacle.minX - initial.width - 12, y: initial.minY, width: initial.width, height: initial.height),
             CGRect(x: obstacle.maxX + 12, y: initial.minY, width: initial.width, height: initial.height),
             CGRect(x: initial.minX, y: obstacle.minY - initial.height - 12, width: initial.width, height: initial.height),
             CGRect(x: initial.minX, y: obstacle.maxY + 12, width: initial.width, height: initial.height)]
        }.map { fit($0, in: visible) }
        return ([initial] + candidates).min { a, b in
            func overlap(_ rect: CGRect) -> CGFloat {
                obstacles.reduce(0) { total, obstacle in
                    let intersection = rect.intersection(obstacle)
                    return total + (intersection.isNull ? 0 : intersection.width * intersection.height)
                }
            }
            return overlap(a) < overlap(b)
        } ?? initial
    }
}

@MainActor
public enum PopupPresentation {
    private static weak var actionWindow: NSWindow?
    private static var onHideAction: (() -> Void)?
    private static var screenObserver: NSObjectProtocol?

    public static func registerAction(_ window: NSWindow, onHide: (() -> Void)? = nil) {
        actionWindow = window
        onHideAction = onHide
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                object: nil, queue: .main) { _ in
                Task { @MainActor in
                    for window in NSApp.windows where window.isVisible && window.frame.width > 280 {
                        constrain(window)
                    }
                    AppHostBridge.syncFinderToolbarHandler?()
                }
            }
        }
    }
    public static func screen(for anchor: CGRect? = nil) -> NSScreen? {
        if let anchor, let screen = NSScreen.screens.max(by: {
            area($0.frame.intersection(anchor)) < area($1.frame.intersection(anchor))
        }), screen.frame.intersects(anchor) { return screen }
        return NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
    }
    private static func area(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }

    public static func beginAction() {
        // Retain each controller and its draft; switching tools only hides its window.
        dismissAction()
        AppHostBridge.closeMenuBarPanelHandler?()
        AppHostBridge.suspendFinderToolbarHandler?()
    }

    public static func dismissAction(runCallback: Bool = true) {
        actionWindow?.orderOut(nil)
        let callback = onHideAction
        onHideAction = nil
        actionWindow = nil
        AppHostBridge.resumeFinderToolbarHandler?()
        if runCallback { callback?() }
    }

    public static func constrain(_ window: NSWindow, anchor: CGRect? = nil, avoidOthers: Bool = false) {
        guard let screen = screen(for: anchor ?? window.frame) else { return }
        let obstacles = avoidOthers ? NSApp.windows.filter {
            $0 !== window && $0.isVisible && $0.level == .floating && $0.frame.width > 280
        }.map(\.frame) : []
        let frame = PopupPlacementResolver.avoiding(window.frame, in: screen.visibleFrame, obstacles: obstacles)
        if frame != window.frame { window.setFrame(frame, display: true) }
    }
}

public enum TransToolsLayout {
    public static let page: CGFloat = 20
    public static let card: CGFloat = 16
    public static let mini: CGFloat = 12
    public static let control: CGFloat = TransToolsControlSize.regular.height
    public static let compact: CGFloat = 32
}

/// Wrap toolbar groups rather than squeezing labels into vertical columns.
public struct TransToolsFlowLayout: Layout {
    public var spacing: CGFloat = 8
    public init(spacing: CGFloat = 8) { self.spacing = spacing }
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? 1000, subviews: subviews).size
    }
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                                  anchor: .topLeading, proposal: ProposedViewSize(result.sizes[index]))
        }
    }
    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, points: [CGPoint], sizes: [CGSize]) {
        let width = max(1, width)
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        var points: [CGPoint] = [], sizes: [CGSize] = [], rows: [Int] = []
        var rowHeights: [CGFloat] = []
        for view in subviews {
            let ideal = view.sizeThatFits(.unspecified)
            let size = view.sizeThatFits(ProposedViewSize(width: min(width, ideal.width), height: nil))
            if x > 0 && x + size.width > width {
                rowHeights.append(rowHeight)
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y)); sizes.append(size); rows.append(rowHeights.count)
            x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
        rowHeights.append(rowHeight)
        // Centre each item vertically in its row so chips, menus and buttons of different
        // heights line up instead of hanging from the top edge.
        for index in points.indices {
            points[index].y += (rowHeights[rows[index]] - sizes[index].height) / 2
        }
        return (CGSize(width: width, height: y + rowHeight), points, sizes)
    }
}

/// Labels retain readable width; narrow inspectors stack their actions below the description.
public struct TransToolsSettingsRow<Description: View, Actions: View>: View {
    @ViewBuilder public var description: () -> Description
    @ViewBuilder public var actions: () -> Actions
    public init(@ViewBuilder description: @escaping () -> Description, @ViewBuilder actions: @escaping () -> Actions) {
        self.description = description; self.actions = actions
    }
    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                description().frame(minWidth: 240, maxWidth: .infinity, alignment: .leading)
                actions().fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 12) {
                description().frame(maxWidth: .infinity, alignment: .leading)
                actions().frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}


public extension View {
    /// Fit sheets to the screen that initiated the interaction rather than the primary display.
    @MainActor func transToolsSheetSize(width: CGFloat, height: CGFloat? = nil) -> some View {
        let visible = PopupPresentation.screen()?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        return frame(width: min(width, max(1, visible.width - 48)),
                     height: height.map { min($0, max(1, visible.height - 64)) })
    }
}


/// A note expanding horizontally must not reflow the neighbouring edge tabs.
public enum StickyDockGeometry {
    public static let edgeInset: CGFloat = 0
    public static let tabHeight: CGFloat = 86
    public static let rowSpacing: CGFloat = 4
    /// Hover peek card (MFinder "NotesPeekCard"): overlays the tab column
    /// without changing its layout, so sibling tabs never move or widen.
    public static let peekCardWidth: CGFloat = 232
    public static let peekCardHeight: CGFloat = 184
    public static let tabWidth: CGFloat = 28
    public static let editorWidth: CGFloat = 340
    public static let editorHeight: CGFloat = 380
    /// Room around floating cards so their drop shadows are not cut by the panel.
    public static let shadowMargin: CGFloat = 16
    /// How far a hovered tab pops out of the column.
    public static let hoverLift: CGFloat = 3
    public static func frame(screen: CGRect, count: Int, expanded: Bool, preview: Bool, editor: Bool, left: Bool) -> CGRect {
        let count = max(1, count)
        let width: CGFloat = editor ? editorWidth + shadowMargin
            : preview ? peekCardWidth + shadowMargin
            : expanded ? tabWidth + hoverLift + 5 : 10
        let rows = CGFloat(count) * (tabHeight + rowSpacing) + 34
        // Reserve the same vertical workspace in every state. Opening a card only
        // changes width, so neither tabs nor their centre anchor jump.
        let height = min(max(1, screen.height - 40), max(rows + 294, editorHeight + 2 * shadowMargin))
        let x = left ? screen.minX : (screen.maxX - width)
        return CGRect(x: x,
                      y: screen.midY - height / 2,
                      width: min(width, screen.width), height: height)
    }
    public static func topInset(count: Int, availableHeight: CGFloat, expanded: Bool = true) -> CGFloat {
        let rows = CGFloat(max(1, count)) * (expanded ? tabHeight + rowSpacing : 22) + (expanded ? 34 : 8)
        return max(4, (availableHeight - rows) / 2)
    }
    /// Editor is centred on its tab and lifted when the tab sits near the bottom.
    public static func editorTop(tabFrame: CGRect, containerHeight: CGFloat) -> CGFloat {
        let maxTop = max(shadowMargin, containerHeight - editorHeight - shadowMargin)
        return min(max(tabFrame.midY - editorHeight / 2, shadowMargin), maxTop)
    }
}
