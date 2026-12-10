import AppKit
import SwiftUI
import SharedCore

/// A small round Trans Tools button that appears next to text selected in another app, like
/// Grammarly's. English in a field you type in opens the writing check (Option + G); anything
/// else (read-only text, Vietnamese) opens "Dịch". It reads the selection through
/// Accessibility only, never the clipboard; when an app does not expose it, a mouse drag or
/// double click still shows the button at the mouse, and the text is read only on click.
/// Hidden for password fields, Trans Tools itself and while the popover is open.
@MainActor
final class WritingSelectionButton {
    static let shared = WritingSelectionButton()
    static let enabledKey = "Writing_SelectionIcon"

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private var panel: NSPanel?
    private var monitors: [Any] = []
    private var workspaceObserver: NSObjectProtocol?
    private var pending: Task<Void, Never>?
    private var shownFor: (pid: pid_t, text: String)?
    private var hideTimer: Timer?
    private var mouseDownPoint: CGPoint?
    private static let size: CGFloat = 26
    /// Apps where a drag is rarely a text selection.
    private static let skippedBundleIDs: Set<String> = ["com.apple.finder", "com.apple.dock"]

    private init() {}

    // MARK: Start / stop

    func refresh() { Self.isEnabled ? start() : stop() }

    func start() {
        guard monitors.isEmpty else { return }
        // A selection ends on mouse-up (drag, double or triple click) or on a shift / ⌘A key-up.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp], handler: { [weak self] event in
            let mouse = NSEvent.mouseLocation
            let clicks = event.clickCount
            MainActor.assumeIsolated {
                guard let self else { return }
                let dragged = self.mouseDownPoint.map { hypot($0.x - mouse.x, $0.y - mouse.y) > 6 } ?? false
                self.scheduleCheck(mouse: mouse, byMouse: dragged || clicks >= 2)
            }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] _ in
            let mouse = NSEvent.mouseLocation
            MainActor.assumeIsolated { self?.mouseDownPoint = mouse }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyUp], handler: { [weak self] event in
            let flags = event.modifierFlags
            let selecting = flags.contains(.shift) || (flags.contains(.command) && event.keyCode == 0)
            let mouse = NSEvent.mouseLocation
            MainActor.assumeIsolated { selecting ? self?.scheduleCheck(mouse: mouse, byMouse: false) : () }
        }) { monitors.append(monitor) }
        // Typing, clicking elsewhere or scrolling hides it.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }) { monitors.append(monitor) }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        workspaceObserver = nil
        hide()
    }

    // MARK: Showing

    private func scheduleCheck(mouse: CGPoint, byMouse: Bool) {
        pending?.cancel()
        pending = Task { [weak self] in
            // Let the app finish updating its selection first.
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self?.check(mouse: mouse, byMouse: byMouse)
        }
    }

    private func check(mouse: CGPoint, byMouse: Bool) {
        guard Self.isEnabled,
              WritingAssistantCoordinator.shared.session == nil,
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !Self.skippedBundleIDs.contains(app.bundleIdentifier ?? "") else { hide(); return }
        if let selection = TextAnchorLocator.peekSelection(in: app) {
            let text = selection.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.filter(\.isLetter).count >= 1, text.count <= 20_000 else { hide(); return }
            let entry: WritingAssistantCoordinator.Entry =
                selection.editable && !WritingTextSplitter.isVietnamese(text) ? .check : .translate(nil)
            if let shownFor, shownFor.pid == app.processIdentifier, shownFor.text == text, panel?.isVisible == true { return }
            show(entry, at: origin(start: selection.start, end: selection.end, mouse: mouse, byMouse: byMouse))
            shownFor = (app.processIdentifier, text)
        } else if byMouse, AXIsProcessTrusted(), !TextAnchorLocator.isSecureFieldFocused(in: app) {
            // The app does not expose its selection: a drag or double click probably selected
            // text, so offer the button at the mouse and read the text only if it is clicked.
            show(.auto, at: origin(start: nil, end: nil, mouse: mouse, byMouse: true), hideAfter: 6)
            shownFor = nil
        } else {
            hide()
        }
    }

    /// Left of the first selected character, like Grammarly. Without its position, the start
    /// of the mouse drag stands in for it (whichever end comes first in reading order).
    private func origin(start: CGRect?, end: CGRect?, mouse: CGPoint, byMouse: Bool) -> CGPoint {
        let size = Self.size
        var first: CGPoint
        if let start {
            first = CGPoint(x: start.minX, y: start.midY)
        } else {
            let down = byMouse ? (mouseDownPoint ?? mouse) : mouse
            // AppKit y grows upward: the higher point is the earlier line.
            let sameLine = abs(down.y - mouse.y) < 8
            first = sameLine ? (down.x <= mouse.x ? down : mouse) : (down.y > mouse.y ? down : mouse)
        }
        let screen = NSScreen.screens.first { $0.frame.contains(first) }?.visibleFrame
            ?? NSScreen.main?.visibleFrame ?? .zero
        var point = CGPoint(x: first.x - size - 6, y: first.y - size / 2)
        if point.x < screen.minX + 2, let end { point = CGPoint(x: end.maxX + 6, y: end.midY - size / 2) }
        point.x = min(max(point.x, screen.minX + 2), screen.maxX - size - 2)
        point.y = min(max(point.y, screen.minY + 2), screen.maxY - size - 2)
        return point
    }

    private func show(_ entry: WritingAssistantCoordinator.Entry, at origin: CGPoint, hideAfter: TimeInterval = 12) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = FirstClickHostingView(rootView: SelectionButtonView(entry: entry) { [weak self] in
            self?.hide()
            Task { await WritingAssistantCoordinator.shared.trigger(entry) }
        })
        panel.setFrame(CGRect(origin: origin, size: CGSize(width: Self.size, height: Self.size)), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            panel.animator().alphaValue = 1
        }
        // Grammarly-style buttons fade away if left alone.
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: hideAfter, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    func hide() {
        pending?.cancel()
        hideTimer?.invalidate()
        hideTimer = nil
        shownFor = nil
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: Self.size, height: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.setAccessibilityLabel("Trans Tools")
        return panel
    }
}

/// The writing assistant's icon, in the app's feature-icon style: a glossy rounded square
/// in the feature's gradient with a white glyph. One per job, so the selection button and
/// the popover header always agree.
struct WritingIcon: View {
    enum Kind {
        case fix, rewrite, translate, reply, auto

        var symbol: String {
            switch self {
            case .fix: return "pencil.and.scribble"
            case .rewrite: return "wand.and.stars"
            case .translate: return "character.bubble.fill"
            case .reply: return "arrowshape.turn.up.left.fill"
            case .auto: return "sparkles"
            }
        }

        var color: FeatureColor {
            switch self {
            case .fix: return .learning
            case .rewrite: return .reader
            case .translate: return .translate
            case .reply: return .chat
            case .auto: return .brand
            }
        }
    }

    let kind: Kind
    var size: CGFloat = 24
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.48, weight: .bold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.2), radius: 0.5, y: 0.5)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size, height: size)
            .background(kind.color.gradient(dark: colorScheme == .dark), in: shape)
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .center))
                .allowsHitTesting(false))
            .overlay(shape.strokeBorder(.white.opacity(colorScheme == .dark ? 0.16 : 0.32), lineWidth: 0.6))
            .accessibilityHidden(true)
    }
}

private struct SelectionButtonView: View {
    let entry: WritingAssistantCoordinator.Entry
    let action: () -> Void

    private var kind: WritingIcon.Kind {
        switch entry {
        case .check: return .fix
        case .polish: return .rewrite
        case .translate: return .translate
        case .auto: return .auto
        }
    }

    private var label: String {
        switch entry {
        case .check: return "Kiểm tra bài viết (Option + G)"
        case .polish: return "Sửa & làm mượt (Option + F)"
        case .translate: return "Dịch (Option + D)"
        case .auto: return "Dịch hoặc kiểm tra đoạn đang chọn"
        }
    }
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            WritingIcon(kind: kind, size: 22)
                .shadow(color: .black.opacity(hovering ? 0.3 : 0.2), radius: hovering ? 5 : 2.5, y: hovering ? 2 : 1)
                .scaleEffect(hovering ? 1.12 : 1)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(TransToolsMotion.snappy) { hovering = inside } }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The panel never becomes key, so the first click must reach the button directly.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
