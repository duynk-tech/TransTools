import AppKit
import SwiftUI
import SharedCore

/// Old name, kept so existing call sites read naturally.
typealias MascotMiniToolsController = ToolPanelController

/// The shared floating tool panel (FR-022c, research R14, contracts/shell-ui.md §3). One panel
/// shows one tool at a time: compact (the mini views) or expanded (the full view of the former
/// dashboard tab). It opens beside the menu bar panel or beside the mascot.
@MainActor final class ToolPanelController {
    let state = MascotMiniToolsState()
    private var panel: NSPanel?
    private weak var model: MeetingModel?
    private var geometryObservers: [NSObjectProtocol] = []
    private var placementRefreshWorkItem: DispatchWorkItem?
    private var placementStableAfter = Date.distantPast
    private var panelTool: MascotMiniTool?
    private var heightBeforeConversation: CGFloat?
    private var preferredPanelSize: CGSize?
    private var applyingProgrammaticFrame = false
    private var lastProgrammaticFrameSize: CGSize?
    private var anchor: ToolPanelAnchor = .mascot
    private let preferences = ToolPanelPreferences()
    var isVisible: Bool { panel?.isVisible == true }
    var mascotFacingTowardPanel: MascotFacing? {
        guard panel?.isVisible == true, anchor == .mascot, !state.expanded else { return nil }
        switch state.arrowEdge {
        case .left: return .frontRight
        case .right: return .frontLeft
        case .top, .bottom: return .front
        }
    }
    /// 1-click from Mascot: opens the compact translation panel beside Chip Chip and
    /// immediately translates the current clipboard text without manual paste.
    func showClipboardTranslation(model: MeetingModel) {
        show(.translation, model: model)
        state.translation.mode = .translate
        if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !clip.isEmpty {
            state.translation.text = clip
            state.translation.submit(model: model)
        } else {
            state.translation.status = "Clipboard trống — hãy gõ hoặc dán đoạn cần dịch."
        }
    }

    func show(_ tool: MascotMiniTool, model: MeetingModel, anchor: ToolPanelAnchor = .mascot, expanded: Bool? = nil) {
        // Quick settings has no full view of its own: expanding it is the Settings window.
        if tool == .settings, expanded == true {
            PanelRouter.open(.settings())
            return
        }
        PopupPresentation.beginAction()
        observeMascotGeometry(for: model)
        self.model = model
        // Without a mascot on screen there is nothing to sit beside but the menu bar panel.
        self.anchor = (anchor == .mascot && model.mascotWindow?.isVisible == true) ? .mascot : .menuBar
        state.expanded = expanded ?? (preferences.size(for: tool) == .expanded)
        if tool == .settings { state.expanded = false }
        state.translation.cancel()
        state.tool = tool
        model.mascotQuickSubtitle.hideCompact()
        model.hideOverlay()
        ConversationMiniChat.shared.hide()
        if panel == nil {
            preferredPanelSize = tool.defaultPanelSize
            let placement = MascotMiniToolPlacement.resolve(
                mascotFrame: placementAnchor(for: model),
                screen: anchorScreen(for: model)?.visibleFrame ?? .zero,
                preferredSize: preferredPanelSize ?? tool.defaultPanelSize, gap: 12, showArrow: false)
            let window = MascotToolPanel(contentRect: placement.frame,
                styleMask: [.titled, .closable, .resizable, .utilityWindow, .fullSizeContentView], backing: .buffered, defer: false)
            window.onClose = { [weak self] in self?.hide() }
            window.title = "Công cụ · Trans Tools"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.titlebarSeparatorStyle = .none
            window.standardWindowButton(.closeButton)?.isHidden = true
            window.standardWindowButton(.miniaturizeButton)?.isHidden = true
            window.standardWindowButton(.zoomButton)?.isHidden = true
            window.identifier = NSUserInterfaceItemIdentifier("mascot-mini-tools")
            window.isReleasedWhenClosed = false; window.hidesOnDeactivate = false
            window.level = .floating
            window.minSize = NSSize(width: min(380, placement.frame.width), height: min(280, placement.frame.height))
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.contentView = NSHostingView(rootView: MascotMiniToolsView(model: model, state: state,
                hide: { [weak self] in self?.hide() },
                openFull: { [weak self] in self?.openFull() }))
            panel = window
            panelTool = tool
            if tool == .conversation { heightBeforeConversation = 300 }
        }
        // Apply the selected tool's preferred height before revealing a reused
        // panel. Waiting for SwiftUI's onChange can briefly show the previous
        // tool's size, especially when switching from the taller conversation.
        if let panel { PopupPresentation.registerAction(panel, onHide: { [weak self] in self?.hide() }) }
        applyCurrentSize(for: tool)
        // Selecting a tool closes the orbit and resizes the transparent mascot
        // window. Ignore intermediate geometry notifications until SwiftUI has
        // committed the compact layout, then place the panel once against the
        // settled mascot bounds. This prevents the panel jumping vertically.
        placementStableAfter = Date().addingTimeInterval(0.14)
        updatePlacement(display: false)
        // The label follows the tool shown, since the panel is reused (contracts/shell-ui.md §7).
        let name = "\(tool.title), panel công cụ"
        panel?.setAccessibilityLabel(name)
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        PanelAnnouncer.announce(name)
        schedulePlacementRefresh(after: 0.14)
    }
    /// Compact size beside the anchor, or the saved expanded frame.
    private func applyCurrentSize(for tool: MascotMiniTool) {
        if state.expanded { applyExpandedFrame(for: tool) } else { updatePanelSize(for: tool) }
    }

    private func applyExpandedFrame(for tool: MascotMiniTool) {
        guard let panel, let model, let screen = anchorScreen(for: model) else { return }
        panelTool = tool
        panel.minSize = ToolPanelPreferences.minimumExpandedSize
        applyProgrammaticFrame(preferences.expandedFrame(for: tool, in: screen.visibleFrame), display: true)
    }

    /// "Mở rộng" / "Thu gọn" in the panel header. The choice is remembered per tool.
    func toggleExpanded() {
        let tool = state.tool
        if tool == .settings { PanelRouter.open(.settings()); return }
        state.expanded.toggle()
        preferences.setSize(state.expanded ? .expanded : .compact, for: tool)
        guard let panel else { return }
        if state.expanded {
            applyExpandedFrame(for: tool)
        } else {
            panel.minSize = NSSize(width: 380, height: 280)
            preferredPanelSize = tool.defaultPanelSize
            panelTool = nil
            updatePanelSize(for: tool)
            updatePlacement(display: true)
        }
    }

    func updatePanelSize(for tool: MascotMiniTool) {
        if state.expanded { applyExpandedFrame(for: tool); return }
        guard let panel, let model, let screen = anchorScreen(for: model) else {
            panelTool = tool
            return
        }
        let previousTool = panelTool ?? tool
        let transition = MascotMiniToolSizeTransition.applying(
            currentSize: panel.frame.size, from: previousTool, to: tool,
            restoreHeight: heightBeforeConversation)
        let size: CGSize
        if previousTool == tool {
            size = preferredPanelSize ?? panel.frame.size
        } else {
            size = transition.size
            preferredPanelSize = size
        }
        heightBeforeConversation = transition.conversationRestoreHeight
        panelTool = tool
        guard size != panel.frame.size else { return }
        let placement = MascotMiniToolPlacement.resolve(
            mascotFrame: placementAnchor(for: model), screen: screen.visibleFrame,
            preferredSize: size, gap: 12, showArrow: false)
        state.arrowEdge = placement.arrowEdge
        state.arrowOffset = placement.arrowOffset
        applyProgrammaticFrame(placement.frame, display: true)
    }
    private func observeMascotGeometry(for model: MeetingModel) {
        guard self.model !== model || geometryObservers.isEmpty else { return }
        geometryObservers.forEach(NotificationCenter.default.removeObserver)
        geometryObservers.removeAll()
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
            geometryObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self, weak model] event in
                MainActor.assumeIsolated {
                    guard let self, let movedWindow = event.object as? NSWindow else { return }
                    if movedWindow === self.panel {
                        if self.state.expanded {
                            // The user moved or resized the expanded panel: remember it per tool.
                            if !self.applyingProgrammaticFrame, event.name != NSWindow.didChangeScreenNotification {
                                self.preferences.setExpandedFrame(movedWindow.frame, for: self.state.tool)
                            }
                            return
                        }
                        guard event.name == NSWindow.didResizeNotification else { return }
                        let size = movedWindow.frame.size
                        if self.applyingProgrammaticFrame || size == self.lastProgrammaticFrameSize {
                            if size == self.lastProgrammaticFrameSize { self.lastProgrammaticFrameSize = nil }
                            return
                        }
                        self.preferredPanelSize = movedWindow.frame.size
                        self.lastProgrammaticFrameSize = nil
                        return
                    }
                    guard let model, let mascot = model.mascotWindow, self.anchor == .mascot,
                          movedWindow === mascot, self.panel?.isVisible == true else { return }
                    self.refreshPlacement()
                }
            })
        }
    }
    private func updatePlacement(display: Bool) {
        guard !state.expanded, let panel, let model, let screen = anchorScreen(for: model) else { return }
        let placement = MascotMiniToolPlacement.resolve(
            mascotFrame: placementAnchor(for: model), screen: screen.visibleFrame,
            preferredSize: preferredPanelSize ?? panel.frame.size, gap: 12, showArrow: false)
        state.arrowEdge = placement.arrowEdge
        state.arrowOffset = placement.arrowOffset
        if panel.frame != placement.frame { applyProgrammaticFrame(placement.frame, display: display) }
    }
    private func applyProgrammaticFrame(_ frame: CGRect, display: Bool) {
        guard let panel else { return }
        lastProgrammaticFrameSize = frame.size
        applyingProgrammaticFrame = true
        defer { applyingProgrammaticFrame = false }
        panel.setFrame(frame, display: display)
    }
    func refreshPlacement() {
        guard panel?.isVisible == true else { return }
        schedulePlacementRefresh(after: 0.06)
    }
    private func schedulePlacementRefresh(after delay: TimeInterval) {
        placementRefreshWorkItem?.cancel()
        let stableDelay = max(0, placementStableAfter.timeIntervalSinceNow)
        let scheduledDelay = max(delay, stableDelay)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.panel?.isVisible == true else { return }
            self.updatePlacement(display: true)
        }
        placementRefreshWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + scheduledDelay, execute: work)
    }
    private func placementAnchor(for model: MeetingModel?) -> CGRect {
        if anchor == .menuBar { return MenuBarManager.shared.anchorFrameForToolPanel ?? .zero }
        guard let model, let mascot = model.mascotWindow else { return .zero }
        return MascotMiniToolPlacement.visualAnchor(windowFrame: mascot.frame, localBounds: model.mascotHeadBounds)
    }

    private func anchorScreen(for model: MeetingModel) -> NSScreen? {
        if anchor == .mascot, let screen = model.mascotWindow?.screen { return screen }
        return MenuBarManager.shared.anchorScreen ?? NSScreen.main ?? NSScreen.screens.first
    }
    func hide(stopMiniReader: Bool = true) {
        placementRefreshWorkItem?.cancel()
        placementRefreshWorkItem = nil
        state.translation.cancel()
        if stopMiniReader, TTSService.shared.currentlySpeakingCaptionID == state.readerPlaybackID { TTSService.shared.stop() }
        panel?.orderOut(nil)
        // Release the hosted view so a closed panel holds no full tool view (Constitution II).
        panel?.contentView = nil
        panel = nil
        panelTool = nil
    }
    /// The mini views' "open full" now expands the panel in place.
    func openFull() {
        guard let model else { return }
        if state.tool == .notebook, let id = state.notebookSelection { model.selectedSessionID = id }
        if !state.expanded { toggleExpanded() }
    }
}

