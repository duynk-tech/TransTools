import AppKit
import FinderSync

/// Runs the Finder right-click menu actions sent by the Finder Sync extension as
/// `transtools://finder?action=…&path=…`. Every action is harmless on its own (open, copy,
/// scan, add to a list, create an empty file), since any app could open such a link.
@MainActor
enum FinderActions {
    static let extensionID = "local.mactools.mactools.findersync"

    /// Whether the user has turned the Finder menu on in System Settings.
    static var isEnabled: Bool { FIFinderSyncController.isExtensionEnabled }

    static func openExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    @discardableResult
    static func handle(_ url: URL) -> Bool {
        guard url.scheme == "mactools", url.host == "finder",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let action = items.first(where: { $0.name == "action" })?.value else { return false }
        let urls = items.filter { $0.name == "path" }.compactMap(\.value)
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard let first = urls.first else { return true }
        let manager = MacUtilitiesManager.shared

        switch action {
        case "terminal":
            let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
            NSWorkspace.shared.open([first], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        case "copyPath":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
            manager.notify(urls.count == 1 ? "Đã copy đường dẫn" : "Đã copy \(urls.count) đường dẫn")
        case "newFile":
            let type = items.first(where: { $0.name == "type" })?.value ?? "txt"
            _ = manager.createNewFile(template: NewFileTemplate(rawValue: type) ?? .txt, in: first, revealInFinder: true)
        case "analyze":
            showUtility(.diskUsage)
            Task { await MacDiskAndDuplicateAnalyzer.shared.analyzeFolderSpace(at: first) }
        case "duplicates":
            showUtility(.duplicates)
            Task { await MacDiskAndDuplicateAnalyzer.shared.scanForDuplicates(in: first) }
        case "rename":
            manager.renameFiles.append(contentsOf: urls.filter { !manager.renameFiles.contains($0) })
            showUtility(.rename)
        case "tray":
            manager.addDropTrayItems(urls)
            if !manager.isFloatingDropTrayVisible { manager.toggleFloatingDropTray() }
        case "editImage":
            let imported = urls.compactMap { ScreenshotLibrary.shared.importImage(at: $0) }
            guard let item = imported.first else { return true }
            let appState = MacToolsAppState.shared
            appState.selectedDashboardTab = 10
            appState.showMainWindow()
            ScreenshotAnnotationPanelController.shared.show(item: item)
        default:
            return false
        }
        return true
    }

    private static func showUtility(_ tool: MacUtilityTool) {
        MacUtilitiesManager.shared.selectedTool = tool
        let appState = MacToolsAppState.shared
        appState.selectedDashboardTab = 7
        appState.showMainWindow()
    }
}
