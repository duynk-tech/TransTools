import AppKit
import Combine
import ScreenCaptureKit
import SharedCore
import SwiftUI

// MARK: - MacTools App State

@MainActor
final class MacToolsAppState: ObservableObject {
    static let shared = MacToolsAppState()

    @Published var selectedDashboardTab: Int = 7 {
        didSet {
            if selectedDashboardTab == 7 && oldValue != 7 {
                MacUtilitiesManager.shared.syncFromFinder()
            }
        }
    }
    @Published var activeSettingsSection: Int = 0
    @Published var isEcoModeEnabled: Bool = UserDefaults.standard.bool(forKey: "MacTools_EcoMode") {
        didSet { UserDefaults.standard.set(isEcoModeEnabled, forKey: "MacTools_EcoMode") }
    }
    @Published var showAboutSheet: Bool = false
    weak var mainWindow: NSWindow?
    private(set) var hasRequestedMainWindow: Bool = false

    private var normalWindowFrame: NSRect?

    private init() {}

    func showMainWindow() {
        hasRequestedMainWindow = true
        AppActivation.becomeRegularApp()
        if let win = mainWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            if let win = self?.mainWindow ?? NSApp.windows.first(where: { $0.canBecomeMain }) {
                self?.mainWindow = win
                win.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    func toggleWindowFit() {
        guard let window = mainWindow, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let isNearFull = abs(window.frame.width - visible.width) < 40 && abs(window.frame.height - visible.height) < 40
        if isNearFull, let saved = normalWindowFrame {
            window.setFrame(saved, display: true, animate: true)
        } else {
            normalWindowFrame = window.frame
            window.setFrame(visible, display: true, animate: true)
        }
    }

    func fitWindowForEditing(_ editing: Bool) {
        guard let window = mainWindow, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        if editing {
            if normalWindowFrame == nil { normalWindowFrame = window.frame }
            let target = NSRect(
                x: visible.minX + 20,
                y: visible.minY + 16,
                width: max(1120, visible.width - 40),
                height: max(700, visible.height - 32)
            )
            window.setFrame(target, display: true, animate: true)
        } else if let saved = normalWindowFrame {
            window.setFrame(saved, display: true, animate: true)
            normalWindowFrame = nil
        }
    }
}

// MARK: - App Delegate & Lifecycle

@MainActor
final class MacToolsAppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: MacToolsAppDelegate?
    private static var suppressReopenUntil: Date = .distantPast

    static func suppressReopen(for seconds: TimeInterval) {
        suppressReopenUntil = max(suppressReopenUntil, Date().addingTimeInterval(seconds))
    }

    private var terminationPending = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        MacToolsAppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)

        AppHostBridge.mainWindowProvider = { MacToolsAppState.shared.mainWindow }
        AppHostBridge.isEcoModeProvider = { MacToolsAppState.shared.isEcoModeEnabled }
        AppHostBridge.suppressReopenHandler = { MacToolsAppDelegate.suppressReopen(for: $0) }
        AppHostBridge.closeMenuBarPanelHandler = { MacToolsMenuBarManager.shared.closePanel() }
        AppHostBridge.suspendFinderToolbarHandler = { FloatingFinderToolbarController.shared.suspendForAction() }
        AppHostBridge.resumeFinderToolbarHandler = { FloatingFinderToolbarController.shared.resumeFromAction() }
        AppHostBridge.syncFinderToolbarHandler = { FloatingFinderToolbarController.shared.syncAndTrack() }
        AppHostBridge.notifyHandler = { message, isError in
            MacUtilitiesManager.shared.notify(message, isError: isError)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { FinderActions.handle(url) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier {
            let myPID = ProcessInfo.processInfo.processIdentifier
            for other in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where other.processIdentifier != myPID {
                other.terminate()
            }
        }
        NSApp.servicesProvider = MacFinderServicesProvider.shared
        Self.suppressReopen(for: 1.5)

        MacToolsMenuBarManager.shared.setup()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            if !MacToolsAppState.shared.hasRequestedMainWindow {
                MacToolsAppState.shared.mainWindow?.orderOut(nil)
                NSApp.setActivationPolicy(.accessory)
            }
            // Launch quietly into the menu bar; the quick panel opens only from the icon.
            if MacUtilitiesManager.shared.notesEdgeEnabled {
                QuickNotePanelController.shared.showHandle()
                MacUtilitiesManager.shared.setDockPeeking(true)
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let demo = DemoRecordingController.shared
        if demo.busy {
            guard !terminationPending else { return .terminateLater }
            let alert = NSAlert()
            alert.messageText = "Đang quay video"
            alert.informativeText = "Kết thúc và lưu bản ghi trước khi thoát?"
            alert.addButton(withTitle: "Tiếp tục quay")
            alert.addButton(withTitle: "Lưu và thoát")
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            terminationPending = true
            Task {
                if demo.phase == .countdown { demo.cancelCountdown() } else { await demo.finish() }
                terminationPending = false
                sender.reply(toApplicationShouldTerminate: demo.phase != .failed)
            }
            return .terminateLater
        }
        guard demo.confirmTermination() else { return .terminateCancel }
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if Date() >= Self.suppressReopenUntil {
            if MacToolsAppState.shared.mainWindow?.isVisible == true {
                MacToolsAppState.shared.showMainWindow()
            } else {
                MacToolsMenuBarManager.shared.openQuickPanel()
            }
        }
        return true
    }
}

// MARK: - Menu Bar Manager

@MainActor
final class MacToolsMenuBarPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        MacToolsMenuBarManager.shared.closePanel()
    }
}

@MainActor
final class MacToolsMenuBarManager: NSObject, NSMenuDelegate {
    static let shared = MacToolsMenuBarManager()
    private var statusItem: NSStatusItem?
    private var panel: MacToolsMenuBarPanel?
    private var hostingController: NSHostingController<MacToolsMenuBarPopoverView>?
    private var contentSizeObservation: NSKeyValueObservation?
    private var globalDismissMonitor: Any?
    private var localDismissMonitor: Any?
    private let contextMenu = NSMenu()
    private var cancellables = Set<AnyCancellable>()

    var isPanelVisible: Bool { panel?.isVisible == true }

    func setup() {
        cancellables.removeAll()
        let autosaveName = "MacToolsStatusItem"
        Self.placeNextToTransTools(autosaveName: autosaveName)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = autosaveName
        if let button = item.button {
            let img = NSImage(systemSymbolName: "wrench.and.screwdriver.fill", accessibilityDescription: "MacTools")
            img?.isTemplate = true
            button.image = img
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item
        contextMenu.delegate = self

        makePanel()

        Publishers.CombineLatest(
            MacUtilitiesManager.shared.$menuBarPanelWidth,
            MacUtilitiesManager.shared.$menuBarPanelHeight
        )
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in
                guard let self, self.isPanelVisible else { return }
                self.placePanel()
            }
            .store(in: &cancellables)
    }

    /// Seeds where macOS first places our menu bar icon: directly left of Trans Tools.
    /// The value is an ordering key (larger = further left), not a pixel offset, so one point
    /// past Trans Tools is enough. On macOS 26+ this only applies until the system has its own
    /// record: MenuBarAgent then stores positions in
    /// ~/Library/Group Containers/com.apple.MenuBar (keys "status:<app>::<autosaveName>"),
    /// which wins over app defaults and is only changed by ⌘-dragging the icon.
    private static func placeNextToTransTools(autosaveName: String) {
        let positionKey = "NSStatusItem Preferred Position \(autosaveName)"
        let transToolsKey = "NSStatusItem Preferred Position TransTools.MainStatusItem" as CFString
        let transToolsDomain = "local.mactools.transtools" as CFString
        CFPreferencesAppSynchronize(transToolsDomain)
        let transToolsPosition = (CFPreferencesCopyAppValue(transToolsKey, transToolsDomain) as? NSNumber)?.doubleValue
            // Trans Tools seeds 240 on first launch; mirror that so the pair lines up either way.
            ?? 240
        UserDefaults.standard.set(transToolsPosition + 1, forKey: positionKey)
    }

    func openQuickPanel() {
        guard !isPanelVisible, let button = statusItem?.button else { return }
        showPanel(relativeTo: button)
    }

    func toggleQuickPanel() {
        if isPanelVisible {
            closePanel()
        } else if let button = statusItem?.button {
            showPanel(relativeTo: button)
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            closePanel()
            rebuildContextMenu()
            statusItem?.menu = contextMenu
            statusItem?.button?.performClick(nil)
            statusItem?.menu = nil
        } else {
            toggleQuickPanel()
        }
    }

    private func makePanel() {
        let manager = MacUtilitiesManager.shared
        let panelWindow = MacToolsMenuBarPanel(
            contentRect: NSRect(x: 0, y: 0, width: manager.menuBarPanelWidth, height: manager.menuBarPanelHeight)
        )
        let hosting = NSHostingController(
            rootView: MacToolsMenuBarPopoverView { [weak self] in
                self?.closePanel()
            }
        )
        // Do not let NSHostingController auto-resize the NSPanel from its bottom-left origin;
        // placePanel() explicitly sizes and anchors the top edge flush under the menu bar.
        hosting.sizingOptions = []
        panelWindow.contentViewController = hosting
        contentSizeObservation = hosting.observe(\.preferredContentSize) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.isPanelVisible else { return }
                self.placePanel()
            }
        }
        self.hostingController = hosting
        self.panel = panelWindow
    }

    func showPanel(relativeTo sender: NSStatusBarButton) {
        MacUtilitiesManager.shared.refreshSystemSnapshot()
        sender.highlight(true)
        if panel == nil { makePanel() }
        guard let panel = self.panel else { return }
        placePanel()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        startDismissalMonitors()
        // Re-anchor once after SwiftUI's first layout pass so dynamic height never shifts the top edge.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPanelVisible else { return }
            self.placePanel()
        }
    }

    private func placePanel() {
        guard let panel, let hosting = hostingController else { return }
        let button = statusItem?.button
        let buttonWindow = button?.window
        let rawAnchor: CGRect = if let button, let buttonWindow {
            buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        } else {
            .zero
        }

        let candidateScreen = buttonWindow?.screen
            ?? PopupPresentation.screen(for: rawAnchor.width > 1 ? rawAnchor : nil)
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen = candidateScreen else { return }

        let visible = screen.visibleFrame
        let isValidAnchor = rawAnchor.width > 1
            && rawAnchor.height > 1
            && rawAnchor.minY >= visible.maxY - 40
            && rawAnchor.minY <= visible.maxY + 80
            && rawAnchor.midX >= visible.minX - 40
            && rawAnchor.midX <= visible.maxX + 40

        let anchor: CGRect
        if isValidAnchor {
            anchor = rawAnchor
        } else {
            // If status item is not yet positioned or is hidden behind the notch, anchor near the mouse X
            // when clicked from the menu bar, or fall back cleanly to the top-right under the menu bar.
            let mouse = NSEvent.mouseLocation
            let mouseInMenuBar = mouse.y >= visible.maxY - 12 && mouse.x >= visible.minX && mouse.x <= visible.maxX
            let fallbackX = mouseInMenuBar ? mouse.x : (visible.maxX - 36)
            anchor = CGRect(x: fallbackX - 14, y: visible.maxY, width: 28, height: 22)
        }

        let manager = MacUtilitiesManager.shared
        let width = min(manager.menuBarPanelWidth, max(1, visible.width - 24))
        let topEdge = min(anchor.minY, visible.maxY)
        let maxHeight = max(200, topEdge - visible.minY - 12)
        let fitted = hosting.sizeThatFits(in: CGSize(width: width, height: maxHeight))
        let height = min(max(fitted.height.rounded(.up), 200), maxHeight)
        let frame = PopupPlacementResolver.menubar(anchor: anchor, size: CGSize(width: width, height: height), in: visible)
        manager.panelArrowX = max(24, min(frame.width - 24, anchor.midX - frame.minX))
        if panel.frame != frame { panel.setFrame(frame, display: true, animate: false) }
    }

    func closePanel() {
        stopDismissalMonitors()
        statusItem?.button?.highlight(false)
        panel?.orderOut(nil)
        if MacToolsAppState.shared.mainWindow?.isVisible != true, !NotesManagerWindowController.shared.isVisible {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func startDismissalMonitors() {
        stopDismissalMonitors()
        globalDismissMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPanelVisible else { return }
                self.closePanel()
            }
        }
        localDismissMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.isPanelVisible else { return event }
            if let window = event.window, window != self.panel, window != self.statusItem?.button?.window {
                self.closePanel()
            }
            return event
        }
    }

    private func stopDismissalMonitors() {
        if let globalDismissMonitor { NSEvent.removeMonitor(globalDismissMonitor); self.globalDismissMonitor = nil }
        if let localDismissMonitor { NSEvent.removeMonitor(localDismissMonitor); self.localDismissMonitor = nil }
    }

    private func rebuildContextMenu() {
        contextMenu.removeAllItems()
        let macUtil = MacUtilitiesManager.shared

        let openItem = NSMenuItem(title: "Mở MacTools", action: #selector(openMainAction), keyEquivalent: "")
        openItem.target = self
        contextMenu.addItem(openItem)

        contextMenu.addItem(NSMenuItem.separator())

        let finderItem = NSMenuItem(title: "Finder nổi", action: #selector(toggleFinderToolbarAction), keyEquivalent: "")
        finderItem.target = self
        finderItem.state = macUtil.isFloatingFinderToolbarVisible ? .on : .off
        contextMenu.addItem(finderItem)

        let trayItem = NSMenuItem(title: "Khay gom file nổi", action: #selector(toggleDropTrayAction), keyEquivalent: "")
        trayItem.target = self
        trayItem.state = macUtil.isFloatingDropTrayVisible ? .on : .off
        contextMenu.addItem(trayItem)

        let awakeItem = NSMenuItem(title: "Chống ngủ máy (Keep Awake)", action: #selector(toggleKeepAwakeAction), keyEquivalent: "")
        awakeItem.target = self
        awakeItem.state = macUtil.isKeepAwakeActive ? .on : .off
        contextMenu.addItem(awakeItem)

        contextMenu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(title: "Cài đặt…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        contextMenu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "Thoát MacTools", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        contextMenu.addItem(quitItem)
    }

    @objc private func openMainAction() { MacToolsAppState.shared.showMainWindow() }
    @objc private func toggleFinderToolbarAction() {
        AppHostBridge.suppressReopen(for: 2.5)
        MacUtilitiesManager.shared.toggleFloatingFinderToolbar()
    }
    @objc private func toggleDropTrayAction() { MacUtilitiesManager.shared.toggleFloatingDropTray() }
    @objc private func toggleKeepAwakeAction() { MacUtilitiesManager.shared.toggleKeepAwake() }
    @objc private func openSettingsAction() {
        MacToolsAppState.shared.selectedDashboardTab = 4
        MacToolsAppState.shared.showMainWindow()
    }
    @objc private func quitAction() { NSApp.terminate(nil) }
}

// MARK: - Main Dashboard View

struct MacToolsDashboardView: View {
    @ObservedObject private var appState = MacToolsAppState.shared
    @ObservedObject private var macManager = MacUtilitiesManager.shared
    @ObservedObject private var videoController = DemoRecordingController.shared
    @ObservedObject private var studioChrome = StudioChrome.shared
    @ObservedObject private var updater = AppUpdater.shared

    @AppStorage("MacTools_SidebarCollapsed") private var isSidebarCollapsed: Bool = false
    @State private var previousMainTab: Int = 7
    @State private var visitedTabs: Set<Int> = [7]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func switchStudioTab(_ mode: DemoStudioMode) {
        withAnimation(.easeInOut(duration: 0.16)) {
            appState.selectedDashboardTab = mode == .record ? 8 : 9
        }
    }

    private var currentTabTitle: String {
        switch appState.selectedDashboardTab {
        case 7: return "Tiện ích Mac"
        case 8: return "Quay màn hình"
        case 9: return "Biên tập video"
        case 10: return "Ảnh"
        case 11: return "Tạo Reel"
        case 4: return "Cài đặt"
        default: return "MacTools"
        }
    }

    private var currentTabSubtitle: String {
        switch appState.selectedDashboardTab {
        case 7: return macManager.selectedTool.subtitle
        case 8: return "Quay màn hình, cửa sổ hoặc một vùng ở 30fps, kèm âm thanh và con trỏ"
        case 9: return "Cắt nhiều đoạn, đổi tốc độ, crop, chỉnh màu, thêm chữ và lồng nhạc"
        case 10: return "Mọi ảnh chụp tự lưu ở đây; mở lại để sửa chú thích bất cứ lúc nào"
        case 11: return "Ghép video, ảnh và nhạc thành video dọc cho TikTok, Reels và Shorts"
        case 4: return "Cài đặt hệ thống, quyền truy cập, Finder Extension và cập nhật"
        default: return ""
        }
    }

    private var currentTabIcon: String {
        switch appState.selectedDashboardTab {
        case 7: return "wrench.and.screwdriver.fill"
        case 8: return "record.circle"
        case 9: return "film.stack"
        case 10: return "photo.on.rectangle.angled"
        case 11: return "play.rectangle.on.rectangle"
        case 4: return "gearshape.fill"
        default: return "wrench.and.screwdriver.fill"
        }
    }

    @ViewBuilder
    private func dashboardTab<Content: View>(_ tab: Int, @ViewBuilder content: () -> Content) -> some View {
        let selected = appState.selectedDashboardTab == tab
        if visitedTabs.contains(tab) || selected {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(selected ? 1 : 0)
                .allowsHitTesting(selected)
                .accessibilityHidden(!selected)
                .animation(TransToolsMotion.respecting(reduceMotion, TransToolsMotion.fade), value: selected)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            if !studioChrome.immersiveTabs.contains(appState.selectedDashboardTab) {
                sidebarView
                    .zIndex(50)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            VStack(spacing: 0) {
                if !studioChrome.immersiveTabs.contains(appState.selectedDashboardTab) {
                    HStack(spacing: 12) {
                        HStack(spacing: 9) {
                            FeatureIcon(symbol: currentTabIcon, color: .forTab(appState.selectedDashboardTab), size: 28)
                            if appState.selectedDashboardTab == 7 {
                                HStack(spacing: 8) {
                                    Text("Tiện ích Mac")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                    Text(macManager.selectedTool.title)
                                        .fontWeight(.bold)
                                }
                                .font(.system(size: 14.5, design: .rounded))
                                .lineLimit(1)
                            } else {
                                Text(currentTabTitle)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .lineLimit(1)
                            }
                            Image(systemName: "info.circle")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary.opacity(0.75))
                        }
                        .help(currentTabSubtitle)
                        .layoutPriority(1)

                        Spacer(minLength: 12)

                        headerActions
                    }
                    .frame(height: 52)
                    .padding(.horizontal, TransToolsLayout.page)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.85))
                    .overlay(Rectangle().fill(TransToolsTheme.accent.opacity(0.12)).frame(height: 1), alignment: .bottom)
                }

                ZStack {
                    dashboardTab(7) { MacUtilitiesDashboardView() }
                    dashboardTab(8) { DemoStudioView(controller: videoController, mode: .record, onSwitchMode: switchStudioTab) }
                    dashboardTab(9) { DemoStudioView(controller: videoController, mode: .edit, onSwitchMode: switchStudioTab) }
                    dashboardTab(10) { ScreenshotLibraryView() }
                    dashboardTab(11) { ReelStudioView() }
                    dashboardTab(4) { MacToolsSettingsView() }
                }
                .onAppear { visitedTabs.insert(appState.selectedDashboardTab) }
                .onChange(of: studioChrome.immersiveTabs.contains(appState.selectedDashboardTab)) { _, editing in
                    appState.fitWindowForEditing(editing)
                }
                .onChange(of: appState.selectedDashboardTab) { old, tab in
                    visitedTabs.insert(tab)
                    if tab != 4 { previousMainTab = old }
                }
                .onChange(of: videoController.phase) { _, phase in
                    if phase == .editing && appState.selectedDashboardTab == 8 { switchStudioTab(.edit) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: min(1120, (NSScreen.main?.visibleFrame.width ?? 1200) - 32), minHeight: 620)
        .ignoresSafeArea(.container, edges: .top)
        .background { DashboardBackground() }
        .tint(TransToolsTheme.accent)
        .sheet(isPresented: $updater.showUpdateSheet) {
            UpdateSheetView(isPresented: $updater.showUpdateSheet)
        }
        .background(WindowAccessor { win in
            if appState.mainWindow !== win {
                appState.mainWindow = win
                win.title = "MacTools"
                win.titleVisibility = .hidden
                win.titlebarAppearsTransparent = true
                win.styleMask.insert(.fullSizeContentView)
                if !appState.hasRequestedMainWindow {
                    win.orderOut(nil)
                }
            }
        })
    }

    private var headerActions: some View {
        HStack(spacing: 7) {
            if appState.selectedDashboardTab == 7 {
                HStack(spacing: 6) {
                    Button {
                        FloatingFinderToolbarController.shared.toggle()
                    } label: {
                        Label(
                            "Finder nổi",
                            systemImage: macManager.isFloatingFinderToolbarVisible ? "macwindow.badge.plus" : "macwindow"
                        )
                    }
                    .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30, prominent: macManager.isFloatingFinderToolbarVisible))

                    Button {
                        NotesManagerWindowController.shared.show()
                    } label: {
                        Label("Tất cả ghi chú", systemImage: "note.text")
                    }
                    .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30))

                    Button {
                        macManager.toggleFloatingDropTray()
                    } label: {
                        Label(
                            macManager.dropTrayItems.isEmpty ? "Khay thả" : "Khay thả (\(macManager.dropTrayItems.count))",
                            systemImage: macManager.isFloatingDropTrayVisible ? "tray.full.fill" : "tray.and.arrow.down"
                        )
                    }
                    .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30, prominent: macManager.isFloatingDropTrayVisible))
                }
                Divider().frame(height: 18)
            }

            if appState.selectedDashboardTab == 8 || appState.selectedDashboardTab == 9 {
                Button {
                    DemoRecordingController.shared.show()
                } label: {
                    Label("Mở cửa sổ rời", systemImage: "macwindow.on.rectangle")
                }
                .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30))
            }

            DashboardAppearanceMenu()
        }
    }

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 74, height: 1)
                Spacer(minLength: 0)
                if !isSidebarCollapsed {
                    sidebarToggle.padding(.trailing, 10)
                }
            }
            .frame(height: isSidebarCollapsed ? 34 : 52)

            if isSidebarCollapsed {
                sidebarToggle.frame(maxWidth: .infinity).padding(.bottom, 8)
            }

            Rectangle()
                .fill(TransToolsTheme.accent.opacity(0.12))
                .frame(height: 1)

            if appState.selectedDashboardTab == 7 {
                utilitiesSidebar
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        sidebarGroup(title: "TIỆN ÍCH MAC") {
                            navButton(
                                title: "Tiện ích Mac",
                                icon: "wrench.and.screwdriver.fill",
                                badge: macManager.dropTrayItems.isEmpty ? nil : "\(macManager.dropTrayItems.count)",
                                selected: appState.selectedDashboardTab == 7,
                                color: .forTab(7)
                            ) {
                                withAnimation(.easeInOut(duration: 0.16)) { appState.selectedDashboardTab = 7 }
                            }
                        }

                        sidebarGroup(title: "STUDIO & MEDIA") {
                            navButton(
                                title: "Quay màn hình",
                                icon: "record.circle",
                                badge: videoController.phase == .recording ? "REC" : nil,
                                selected: appState.selectedDashboardTab == 8,
                                color: .forTab(8)
                            ) {
                                withAnimation(.easeInOut(duration: 0.16)) { appState.selectedDashboardTab = 8 }
                            }

                            navButton(
                                title: "Biên tập video",
                                icon: "film.stack",
                                badge: videoController.dirty && videoController.phase == .editing ? "•" : nil,
                                selected: appState.selectedDashboardTab == 9,
                                color: .forTab(9)
                            ) {
                                withAnimation(.easeInOut(duration: 0.16)) { appState.selectedDashboardTab = 9 }
                            }

                            navButton(
                                title: "Tạo Reel",
                                icon: "play.rectangle.on.rectangle",
                                badge: nil,
                                selected: appState.selectedDashboardTab == 11,
                                color: .forTab(11)
                            ) {
                                withAnimation(.easeInOut(duration: 0.16)) { appState.selectedDashboardTab = 11 }
                            }

                            navButton(
                                title: "Ảnh",
                                icon: "photo.on.rectangle.angled",
                                badge: nil,
                                selected: appState.selectedDashboardTab == 10,
                                color: .forTab(10)
                            ) {
                                withAnimation(.easeInOut(duration: 0.16)) { appState.selectedDashboardTab = 10 }
                            }
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, isSidebarCollapsed ? 8 : 10)
                }
            }

            Spacer(minLength: 4)
            Rectangle().fill(TransToolsTheme.accent.opacity(0.12)).frame(height: 1)

            VStack(spacing: 4) {
                navButton(
                    title: "Cài đặt",
                    icon: "gearshape.fill",
                    badge: nil,
                    selected: appState.selectedDashboardTab == 4,
                    color: .forTab(4)
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) { appState.selectedDashboardTab = 4 }
                }
            }
            .padding(.horizontal, isSidebarCollapsed ? 8 : 10)
            .padding(.vertical, 10)
        }
        .frame(width: isSidebarCollapsed ? 68 : 244)
        .frame(maxHeight: .infinity)
        .background(
            ZStack {
                Color(nsColor: .windowBackgroundColor).opacity(0.82)
                TransToolsTheme.accent.opacity(0.025)
            }
        )
        .overlay(
            Rectangle().fill(TransToolsTheme.accent.opacity(0.12)).frame(width: 1),
            alignment: .trailing
        )
    }

    private var utilitiesSidebar: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    appState.selectedDashboardTab = 8
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(TransToolsTheme.accent)
                        .frame(width: isSidebarCollapsed ? 30 : 16)
                    if !isSidebarCollapsed {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Chuyển sang")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("Studio & Media")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, isSidebarCollapsed ? 0 : 10)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: isSidebarCollapsed ? .center : .leading)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, isSidebarCollapsed ? 8 : 10)
            .padding(.top, 10)
            .padding(.bottom, 4)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(MacUtilityTool.Group.allCases) { group in
                        sidebarGroup(title: group.rawValue) {
                            ForEach(MacUtilityTool.allCases.filter { $0.group == group }) { tool in
                                navButton(
                                    title: tool.title,
                                    icon: tool.icon,
                                    badge: utilityBadge(tool),
                                    selected: macManager.selectedTool == tool,
                                    color: tool.featureColor
                                ) {
                                    withAnimation(TransToolsMotion.snappy) { macManager.selectedTool = tool }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, isSidebarCollapsed ? 8 : 10)
            }
        }
    }

    private func utilityBadge(_ tool: MacUtilityTool) -> String? {
        switch tool {
        case .rename: return macManager.renameFiles.isEmpty ? nil : "\(macManager.renameFiles.count)"
        case .dropTray: return macManager.dropTrayItems.isEmpty ? nil : "\(macManager.dropTrayItems.count)"
        case .controls: return macManager.isKeepAwakeActive ? "Bật" : nil
        case .activity: return macManager.activityTodayCount > 0 ? "\(macManager.activityTodayCount)" : nil
        default: return nil
        }
    }

    private var sidebarToggle: some View {
        Button {
            withAnimation(TransToolsMotion.snappy) { isSidebarCollapsed.toggle() }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(isSidebarCollapsed ? "Mở rộng menu bên" : "Thu gọn menu bên")
    }

    private func sidebarGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !isSidebarCollapsed {
                Text(title)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary.opacity(0.85))
                    .padding(.horizontal, 10)
            }
            VStack(spacing: 3) { content() }
        }
    }

    private func navButton(title: String, icon: String, badge: String?, selected: Bool, color: FeatureColor, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                FeatureIcon(symbol: icon, color: color, size: 24)
                if !isSidebarCollapsed {
                    Text(title)
                        .font(.system(size: 12.5, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(color.tint.opacity(0.15), in: Capsule())
                            .foregroundStyle(color.tint)
                    }
                }
            }
            .padding(.horizontal, isSidebarCollapsed ? 0 : 8)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: isSidebarCollapsed ? .center : .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? TransToolsTheme.accent.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }
}

// MARK: - Window Accessor

private struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let win = view.window { onWindow(win) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let win = nsView.window { onWindow(win) }
        }
    }
}

// MARK: - MacTools Settings View

struct MacToolsSettingsView: View {
    @ObservedObject private var appState = MacToolsAppState.shared
    @State private var screenGranted = CGPreflightScreenCaptureAccess()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TransToolsSectionHeader(
                    title: "Cài đặt MacTools",
                    subtitle: "Quản lý hiệu năng, quyền hệ thống và Finder Extension",
                    icon: "gearshape.fill"
                )

                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Chế độ tiết kiệm tài nguyên (Eco Mode)", isOn: $appState.isEcoModeEnabled)
                    Text("Giảm tần suất đồng bộ Finder nổi và các hoạt cảnh nền khi dùng pin.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .transToolsLuxuryCard()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Quyền hệ thống")
                        .font(.system(size: 13.5, weight: .bold))

                    TransToolsSettingsRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ghi màn hình (Screen Recording)").font(.system(size: 12.5, weight: .semibold))
                            Text("Cần để quay video màn hình và chụp vùng ảnh.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } actions: {
                        Button(screenGranted ? "Đã cấp" : "Cấp quyền") {
                            _ = CGRequestScreenCaptureAccess()
                            screenGranted = CGPreflightScreenCaptureAccess()
                        }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: !screenGranted, height: 30))
                    }

                    Divider()

                    TransToolsSettingsRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Menu chuột phải trong Finder").font(.system(size: 12.5, weight: .semibold))
                            Text("Mở Terminal, tạo file, copy đường dẫn, đổi tên hàng loạt, chỉnh ảnh.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } actions: {
                        Button(FinderActions.isEnabled ? "Đang bật · Mở Cài đặt" : "Bật trong Cài đặt") {
                            FinderActions.openExtensionSettings()
                        }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: !FinderActions.isEnabled, height: 30))
                    }
                }
                .padding(16)
                .transToolsLuxuryCard()

                SettingsUpdateTabView()
                    .padding(16)
                    .transToolsLuxuryCard()
            }
            .padding(TransToolsLayout.page)
        }
    }
}

// MARK: - App Entry Point

@main
struct MacToolsApp: App {
    @NSApplicationDelegateAdaptor(MacToolsAppDelegate.self) var appDelegate
    @ObservedObject private var appState = MacToolsAppState.shared

    var body: some Scene {
        WindowGroup {
            MacToolsDashboardView()
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandMenu("Tiện ích Mac") {
                Button("Bảng truy cập nhanh trên menu bar") { MacToolsMenuBarManager.shared.toggleQuickPanel() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Tất cả ghi chú") { NotesManagerWindowController.shared.show() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Finder nổi") {
                    AppHostBridge.suppressReopen(for: 2.5)
                    FloatingFinderToolbarController.shared.toggle()
                }
                Divider()
                Button("Mở Video Studio") {
                    DemoRecordingController.shared.show()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Bật/Tắt Khay thả file nổi (Drop Tray)") {
                    MacUtilitiesManager.shared.toggleFloatingDropTray()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                Button("Bật/Tắt Chống ngủ máy (Keep Awake)") {
                    MacUtilitiesManager.shared.toggleKeepAwake()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                Divider()
                Button("Tạo file mới tại Finder hiện tại") {
                    MacUtilitiesManager.shared.syncFromFinder()
                    MacUtilitiesManager.shared.createNewFile()
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
                Button("Sao chép đường dẫn Finder (Copy Path)") {
                    MacUtilitiesManager.shared.copyFinderPaths()
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                Button("Mở Terminal tại Finder hiện tại") {
                    MacUtilitiesManager.shared.syncFromFinder()
                    MacUtilitiesManager.shared.openTerminal()
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
            }
        }
    }
}
