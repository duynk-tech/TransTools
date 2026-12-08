import AppKit
import SwiftUI
import SharedCore

/// The only window of the app (FR-022a): section list on the left, the section on the right,
/// plus About and Update. Opened from the menu bar panel, the right-click menu, the mascot wheel
/// and ⌘, (contracts/shell-ui.md §1).
struct SettingsWindowView: View {
    @ObservedObject var model: MeetingModel
    @ObservedObject private var updater = AppUpdater.shared

    private var selection: Binding<Int?> {
        Binding(get: { model.activeSettingsSection },
                set: { if let section = $0 { model.activeSettingsSection = section } })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                ForEach(SettingsSection.sidebarOrder) { section in
                    // Taller rows and a wider icon gap than the default sidebar, so
                    // the badges don't touch and each row reads on its own.
                    Label {
                        Text(section.title)
                            .padding(.leading, 3)
                    } icon: {
                        SettingsIconBadge(symbol: section.icon, color: section.badgeColor, size: 22)
                    }
                    .padding(.vertical, 5)
                    .tag(section.rawValue)
                    .help(section.subtitle)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 270)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 1) {
                    SettingsSidebarFooterButton(title: "Giới thiệu Trans Tools", symbol: "info.circle") {
                        model.showAboutSheet = true
                    }
                    SettingsSidebarFooterButton(title: "Kiểm tra bản cập nhật", symbol: "arrow.down.circle") {
                        updater.showUpdateSheet = true
                        updater.checkForUpdates(userInitiated: true)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 12)
            }
        } detail: {
            SettingsDashboardView(model: model)
                .navigationTitle((SettingsSection(rawValue: model.activeSettingsSection) ?? .translation).title)
        }
        .frame(minWidth: 820, minHeight: 560)
        .tint(TransToolsTheme.accent)
        .sheet(isPresented: $model.showAboutSheet) {
            AboutAppPopoverView(isPresented: $model.showAboutSheet)
        }
        .sheet(isPresented: $updater.showUpdateSheet) {
            UpdateSheetView(isPresented: $updater.showUpdateSheet)
        }
    }
}

/// Owns the Settings window. The app is a menu bar (`.accessory`) app; it becomes a regular app
/// with a Dock icon and menus only while this window is open (research R12).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    var isOpen: Bool { window?.isVisible == true }

    func show(model: MeetingModel) {
        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            window.title = "Cài đặt Trans Tools"
            window.identifier = NSUserInterfaceItemIdentifier("transtools-settings")
            window.isReleasedWhenClosed = false
            window.toolbarStyle = .unified
            // No separate title bar fill: the page and the sidebar run up under the title, as in
            // System Settings. The fill began a few points left of the sidebar edge and was
            // lighter than the page, so it showed as a step beside the sidebar.
            window.titlebarAppearsTransparent = true
            window.contentViewController = NSHostingController(rootView: SettingsWindowView(model: model))
            window.setFrameAutosaveName("TransTools.SettingsWindow")
            if !window.setFrameUsingName("TransTools.SettingsWindow") { window.center() }
            window.delegate = self
            self.window = window
        }
        AppActivation.becomeRegularApp()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        // Drop the hosted settings view and go back to a menu bar app.
        window?.contentViewController = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
