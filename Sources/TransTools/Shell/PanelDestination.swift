import AppKit
import SwiftUI

/// The tools that open in the shared tool panel. Raw values are the old dashboard tab indexes.
typealias ToolKind = MascotMiniTool

/// Where something in the app opens now that there is no main window (FR-022a, research R12).
enum PanelDestination: Equatable {
    /// The Meeting panel under the menu bar icon.
    case meeting
    /// One of the tools in the shared tool panel.
    case tool(ToolKind, expanded: Bool = false)
    /// The Settings window, optionally scrolled to a `SettingsSection` raw value.
    case settings(section: Int? = nil)

    /// The surface a destination appears on. There is deliberately no main-window surface.
    enum Surface: CaseIterable {
        case menuBarPanel, toolPanel, settingsWindow
    }

    var surface: Surface {
        switch self {
        case .meeting: return .menuBarPanel
        case .tool: return .toolPanel
        case .settings: return .settingsWindow
        }
    }

    /// Maps an old dashboard tab index (data-model.md PanelDestination). Unknown indexes open the
    /// Meeting panel, the old default tab. Tabs other than Meeting and Settings open expanded,
    /// because callers used them to reach the full view.
    init(legacyTab: Int, settingsSection: Int? = nil) {
        switch legacyTab {
        case 4: self = .settings(section: settingsSection)
        case 1, 2, 3, 5, 6: self = .tool(ToolKind(rawValue: legacyTab)!, expanded: true)
        default: self = .meeting
        }
    }
}

/// Opens destinations. Every former `showMainWindow()` path goes through here.
@MainActor
enum PanelRouter {
    /// Set by the app delegate at launch: opens the Settings window.
    static var openSettingsWindow: (() -> Void)?
    /// Set when the app finishes launching; lets launch-time scene restoration be told apart.
    static var launchedAt: Date?

    static func open(_ destination: PanelDestination, from anchor: ToolPanelAnchor = .menuBar) {
        guard let model = MeetingModel.shared else { return }
        switch destination {
        case .meeting:
            model.miniTools.hide()
            MenuBarManager.shared.showPanelFromAnywhere()
        case let .tool(tool, expanded):
            model.miniTools.show(tool, model: model, anchor: anchor, expanded: expanded)
        case let .settings(section):
            if let section { model.selectedSettingsSection = section; model.activeSettingsSection = section }
            MenuBarManager.shared.closePanel()
            openSettingsWindow?()
        }
    }
}

/// Speaks a panel's name when it opens, for VoiceOver (contracts/shell-ui.md §7). Borderless
/// panels have no title bar for VoiceOver to read, so the name is announced explicitly.
@MainActor
enum PanelAnnouncer {
    static func announce(_ name: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: name,
            .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }
}
