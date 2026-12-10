import AppKit
import ApplicationServices
import Combine
import SwiftUI
import SharedCore

// MARK: - Popover window

/// Borderless panel that takes keys without activating Trans Tools, so the source app keeps its
/// selection while the popover is open (research R4).
final class WritingPopoverPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Where the arrow sits, updated by the controller after each placement.
@MainActor
final class WritingPopoverLayout: ObservableObject {
    @Published var edge: Edge = .top
    /// Arrow tip from the leading edge (top/bottom) or the top edge (leading/trailing).
    @Published var arrowOffset: CGFloat = 40
}

/// The popover's glass with an arrow facing the selected text.
private struct WritingPopoverChrome: View {
    @ObservedObject var layout: WritingPopoverLayout
    @ObservedObject var session: WritingCheckSession
    let coordinator: WritingAssistantCoordinator

    var body: some View {
        let arrow = ArrowPanelShape.arrowHeight
        WritingPopoverView(session: session, coordinator: coordinator)
            .padding(.top, layout.edge == .top ? arrow : 0)
            .padding(.bottom, layout.edge == .bottom ? arrow : 0)
            .padding(.leading, layout.edge == .leading ? arrow : 0)
            .padding(.trailing, layout.edge == .trailing ? arrow : 0)
            .background(GlassPanelBackground(cornerRadius: TransToolsRadius.large,
                                             arrowX: layout.arrowOffset, arrowEdge: layout.edge))
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Gợi ý sửa bài viết")
    }
}

// MARK: - Underlines on the original text

/// Click-through window over the source app that draws the underlines (FR-007, research R5).
final class WritingUnderlinePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct WritingUnderlineOverlay: View {
    @ObservedObject var session: WritingCheckSession
    let frame: CGRect
    let coordinator: WritingAssistantCoordinator

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(session.set.pending) { suggestion in
                ForEach(Array(rects(for: suggestion).enumerated()), id: \.offset) { _, rect in
                    mark(suggestion, in: rect)
                }
            }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
    }

    private func mark(_ suggestion: Suggestion, in rect: CGRect) -> some View {
        let color = suggestion.kind.color
        let highlighted = suggestion.id == session.highlightedID
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2).fill(color.opacity(highlighted ? 0.25 : 0.001))
            Rectangle().fill(color).frame(height: highlighted ? 2.5 : 2)
        }
        .frame(width: rect.width, height: rect.height)
        .contentShape(Rectangle())
        .onTapGesture { coordinator.focus(suggestion.id) }
        .offset(x: rect.minX, y: rect.minY)
    }

    /// Screen rects (AppKit, y up) moved into this flipped view.
    private func rects(for suggestion: Suggestion) -> [CGRect] {
        (session.anchor.issueBounds[suggestion.id] ?? []).map {
            CGRect(x: $0.minX - frame.minX, y: frame.maxY - $0.maxY, width: $0.width, height: $0.height)
        }
    }
}

// MARK: - Controller

/// Shows the popover and the underlines, keeps them placed, and closes them when the text,
/// window or app around them changes (T017–T019, contracts/ui-entry-points.md).
@MainActor
final class WritingPopoverController {
    private weak var coordinator: WritingAssistantCoordinator?
    private var session: WritingCheckSession?
    private var panel: WritingPopoverPanel?
    private var hosting: NSHostingView<WritingPopoverChrome>?
    private var overlay: WritingUnderlinePanel?
    private let layout = WritingPopoverLayout()
    private var cancellables: Set<AnyCancellable> = []
    private var monitors: [Any] = []
    private var workspaceObserver: NSObjectProtocol?
    private var axObserver: AXObserver?
    private var axElements: [(AXUIElement, String)] = []
    private var hoverTimer: Timer?
    private var shownAt = Date.distantPast
    private var relayoutPending = false

    /// The mouse is over the popover (keeps the "no mistakes" card from closing under it).
    var isPointerInside: Bool { panel?.frame.contains(NSEvent.mouseLocation) ?? false }

    // MARK: Show / close

    func show(_ session: WritingCheckSession, coordinator: WritingAssistantCoordinator) {
        close()
        self.session = session
        self.coordinator = coordinator
        shownAt = Date()

        let panel = WritingPopoverPanel(contentRect: NSRect(x: 0, y: 0, width: WritingPopoverView.width, height: 120),
                                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.setAccessibilityLabel("Kiểm tra bài viết")
        panel.onCancel = { [weak coordinator] in coordinator?.dismiss() }
        let hosting = NSHostingView(rootView: WritingPopoverChrome(layout: layout, session: session, coordinator: coordinator))
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentView = hosting
        self.panel = panel
        self.hosting = hosting

        relayout()
        panel.orderFrontRegardless()
        panel.makeKey()
        PanelAnnouncer.announce("Kiểm tra bài viết")

        session.objectWillChange
            .sink { [weak self] _ in self?.scheduleRelayout() }
            .store(in: &cancellables)
        installMonitors(for: session)
    }

    func close() {
        cancellables.removeAll()
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        workspaceObserver = nil
        removeAXObserver()
        hoverTimer?.invalidate()
        hoverTimer = nil
        overlay?.orderOut(nil)
        overlay?.contentView = nil
        overlay = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        hosting = nil
        session = nil
    }

    // MARK: Placement

    private func scheduleRelayout() {
        guard !relayoutPending else { return }
        relayoutPending = true
        // objectWillChange fires before the new values land; measure on the next turn.
        DispatchQueue.main.async { [weak self] in
            self?.relayoutPending = false
            self?.relayout()
        }
    }

    private func relayout() {
        guard let panel, let hosting, let session else { return }
        let arrow = ArrowPanelShape.arrowHeight
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let vertical = layout.edge == .top || layout.edge == .bottom
        let content = CGSize(width: WritingPopoverView.width,
                             height: min(max(fitting.height - (vertical ? arrow : 0), 60), WritingPopoverView.maxHeight))
        let anchor = session.anchor
        var placement = PopupPlacementResolver.anchored(
            to: anchor.pointingRect, size: CGSize(width: content.width, height: content.height + arrow),
            in: anchor.screenFrame, gap: 2)
        if placement.arrowEdge == .leading || placement.arrowEdge == .trailing {
            let sideways = PopupPlacementResolver.anchored(
                to: anchor.pointingRect, size: CGSize(width: content.width + arrow, height: content.height),
                in: anchor.screenFrame, gap: 2)
            if sideways.arrowEdge == .leading || sideways.arrowEdge == .trailing { placement = sideways }
        }

        var edge: Edge
        var offset: CGFloat
        var frame = placement.frame
        switch placement.arrowEdge {
        case .top: edge = .top; offset = placement.arrowOffset
        case .bottom: edge = .bottom; offset = placement.arrowOffset
        // The resolver measures from minY (AppKit, y up); the shape measures from the top.
        case .leading: edge = .leading; offset = placement.frame.height - placement.arrowOffset
        case .trailing: edge = .trailing; offset = placement.frame.height - placement.arrowOffset
        }
        // Above the text, centred on it, whenever there is room; else wherever it fits.
        if let above = Self.above(anchor.pointingRect, size: CGSize(width: content.width, height: content.height + arrow),
                                  in: anchor.screenFrame) {
            (frame, edge, offset) = (above.frame, .bottom, above.offset)
        }
        if layout.edge != edge { layout.edge = edge }
        if abs(layout.arrowOffset - offset) > 0.5 { layout.arrowOffset = offset }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        updateOverlay()
    }

    /// The popover above `anchor`, centred on it, pointing down; nil when it does not fit there.
    private static func above(_ anchor: CGRect, size: CGSize, in visible: CGRect, margin: CGFloat = 8) -> (frame: CGRect, offset: CGFloat)? {
        let area = visible.insetBy(dx: margin, dy: margin)
        guard size.width <= area.width, anchor.maxY + 2 + size.height <= area.maxY else { return nil }
        let x = min(max(anchor.midX - size.width / 2, area.minX), area.maxX - size.width)
        let frame = CGRect(x: x, y: anchor.maxY + 2, width: size.width, height: size.height)
        let offset = min(max(anchor.midX - frame.minX, 16), frame.width - 16)
        return (frame, offset)
    }

    // MARK: Underlines

    private func updateOverlay() {
        guard let session, let coordinator, session.anchor.drawsOnOriginal else {
            overlay?.orderOut(nil)
            return
        }
        if overlay == nil {
            let screen = NSScreen.screens.first { $0.frame.intersects(session.anchor.pointingRect) } ?? NSScreen.main
            guard let frame = screen?.frame else { return }
            let overlay = WritingUnderlinePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                                backing: .buffered, defer: false)
            overlay.isOpaque = false
            overlay.backgroundColor = .clear
            overlay.hasShadow = false
            overlay.level = .popUpMenu
            overlay.ignoresMouseEvents = true
            overlay.isReleasedWhenClosed = false
            overlay.hidesOnDeactivate = false
            overlay.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            overlay.contentView = NSHostingView(rootView: WritingUnderlineOverlay(session: session, frame: frame, coordinator: coordinator))
            overlay.setFrame(frame, display: false)
            self.overlay = overlay
            // Click-through except over an underline, so the text below stays usable.
            hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateOverlayHitTesting() }
            }
        }
        if overlay?.isVisible != true, let panel {
            overlay?.order(.below, relativeTo: panel.windowNumber)
        }
    }

    private func updateOverlayHitTesting() {
        guard let overlay, let session else { return }
        let mouse = NSEvent.mouseLocation
        let over = session.set.pending.contains { suggestion in
            (session.anchor.issueBounds[suggestion.id] ?? []).contains { $0.insetBy(dx: -1, dy: -2).contains(mouse) }
        }
        if overlay.ignoresMouseEvents == over { overlay.ignoresMouseEvents = !over }
    }

    // MARK: Dismissal (T019)

    private func installMonitors(for session: WritingCheckSession) {
        // Keys while the popover is key.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handleKey(event) ? nil : event
        }) { monitors.append(monitor) }
        // Esc even if another window kept the keyboard.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.coordinator?.dismiss() }
        }) { monitors.append(monitor) }
        // A click or scroll anywhere outside Trans Tools closes the popover.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.coordinator?.dismiss() }
        }) { monitors.append(monitor) }

        let sourcePID = session.selection.app.processIdentifier
        let ownPID = ProcessInfo.processInfo.processIdentifier
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let pid = app?.processIdentifier, pid != sourcePID, pid != ownPID else { return }
            MainActor.assumeIsolated { self?.coordinator?.dismiss() }
        }
        installAXObserver(pid: sourcePID, element: session.anchor.element)
    }

    /// ↑/↓ move between cards, Return accepts, ⌘Return applies, Delete ignores, ⌘A accepts all,
    /// Esc closes (contracts/ui-entry-points.md "Keyboard").
    private func handleKey(_ event: NSEvent) -> Bool {
        guard let coordinator, let session else { return false }
        let command = event.modifierFlags.contains(.command)
        if session.tab == .reply {
            // Typing goes to the intent field; only these keys are taken.
            if command, event.keyCode == 18 { coordinator.selectTab(.fix); return true }
            if command, event.keyCode == 19 { coordinator.selectTab(.rewrite); return true }
            if command, event.keyCode == 20 { coordinator.selectTab(.translate); return true }
            if command, event.keyCode == 36 || event.keyCode == 76 {
                if case .ready = session.reply, !event.modifierFlags.contains(.shift) { coordinator.copyReply() }
                else { coordinator.composeReply() }
                return true
            }
            if event.keyCode == 53 { coordinator.dismiss(); return true }
            return false
        }
        if event.keyCode == 48 { coordinator.toggleTab(); return true }   // Tab
        if command, event.keyCode == 21 { coordinator.selectTab(.reply); return true }     // ⌘4
        if command, event.keyCode == 18 { coordinator.selectTab(.fix); return true }       // ⌘1
        if command, event.keyCode == 19 { coordinator.selectTab(.rewrite); return true }   // ⌘2
        if command, event.keyCode == 20 { coordinator.selectTab(.translate); return true } // ⌘3
        if session.tab == .translate {
            switch event.keyCode {
            case 36, 76:
                if session.canReplace { coordinator.useTranslation() } else { coordinator.copyTranslation() }
                return true
            case 53:
                coordinator.dismiss()
                return true
            default:
                return false
            }
        }
        if session.tab == .rewrite {
            // 1–4 pick a style while the picker is showing.
            let styleKeys: [UInt16: RewriteTarget] = [18: .formal, 19: .friendly, 20: .concise, 21: .clearer]
            if !command, let target = styleKeys[event.keyCode] {
                if case .loading = session.rewrite { return true }
                coordinator.rewrite(target)
                return true
            }
            switch event.keyCode {
            case 36, 76:
                if case .ready = session.rewrite { coordinator.useRewrite() }
                return true
            case 53:
                if session.rewrite == .idle { coordinator.dismiss() } else { coordinator.backFromRewrite() }
                return true
            default:
                return false
            }
        }
        switch event.keyCode {
        case 126: coordinator.moveFocus(by: -1); return true
        case 125: coordinator.moveFocus(by: 1); return true
        case 36, 76:
            if command { coordinator.applyToText() }
            else if let id = session.focusedID, session.set.pending.contains(where: { $0.id == id }) { coordinator.accept(id) }
            else if session.set.pendingCount == 0 && session.set.acceptedCount > 0 { coordinator.applyToText() }
            return true
        case 51, 117:
            if let id = session.focusedID { coordinator.ignore(id) }
            return true
        case 53: coordinator.dismiss(); return true
        case 0 where command: coordinator.acceptAll(); return true
        default: return false
        }
    }

    private func installAXObserver(pid: pid_t, element: AXUIElement?) {
        var observer: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let controller = Unmanaged<WritingPopoverController>.fromOpaque(refcon).takeUnretainedValue()
            let name = notification as String
            MainActor.assumeIsolated { controller.handleAXNotification(name) }
        }
        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let app = AXUIElementCreateApplication(pid)
        var targets: [(AXUIElement, String)] = [
            (app, kAXWindowMovedNotification), (app, kAXWindowResizedNotification),
            (app, kAXFocusedWindowChangedNotification),
        ]
        if let element {
            targets += [(element, kAXValueChangedNotification), (element, kAXSelectedTextChangedNotification),
                        (element, kAXUIElementDestroyedNotification)]
        }
        for (target, name) in targets where AXObserverAddNotification(observer, target, name as CFString, refcon) == .success {
            axElements.append((target, name))
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        axObserver = observer
    }

    private func removeAXObserver() {
        guard let axObserver else { return }
        for (element, name) in axElements { AXObserverRemoveNotification(axObserver, element, name as CFString) }
        axElements.removeAll()
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(axObserver), .defaultMode)
        self.axObserver = nil
    }

    private func handleAXNotification(_ name: String) {
        guard let session, let coordinator else { return }
        // Becoming key can make some apps re-announce their selection; give it a moment.
        guard Date().timeIntervalSince(shownAt) > 0.4 else { return }
        if name == kAXSelectedTextChangedNotification {
            // Only a real change of selection closes the popover (FR-011).
            if TextAnchorLocator.stillSelected(session.selection.text, in: session.anchor) == false { coordinator.dismiss() }
            return
        }
        coordinator.dismiss()
    }
}
