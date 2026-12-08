import AppKit
import SwiftUI

/// Developer check of the panel layouts: launched with `TRANS_TOOLS_SNAPSHOT_DIR=<folder>`,
/// the app opens the Meeting panel and each tool (compact, then expanded) and writes a PNG
/// of each into that folder. Does nothing without the variable.
@MainActor
enum PanelSnapshot {
    static func runIfRequested(model: MeetingModel?) {
        guard let dir = ProcessInfo.processInfo.environment["TRANS_TOOLS_SNAPSHOT_DIR"], !dir.isEmpty,
              let model else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            PanelRouter.open(.meeting)
            try? await Task.sleep(for: .seconds(1.2))
            write(NSApp.windows.first { $0 is TransToolsMenuBarPanel && $0.isVisible }, to: folder, name: "meeting-panel")
            for tool in [ToolKind.translation, .notebook, .learning, .conversation, .reader] {
                PanelRouter.open(.tool(tool, expanded: false), from: .menuBar)
                try? await Task.sleep(for: .seconds(1.2))
                write(toolWindow, to: folder, name: "tool-\(tool.rawValue)-compact")
                model.miniTools.toggleExpanded()
                try? await Task.sleep(for: .seconds(1.5))
                write(toolWindow, to: folder, name: "tool-\(tool.rawValue)-expanded")
                // The smallest expanded size (research.md R14); the user's saved frame is restored.
                let prefs = ToolPanelPreferences()
                let saved = prefs.expandedFrame(for: tool)
                toolWindow?.setContentSize(ToolPanelPreferences.minimumExpandedSize)
                try? await Task.sleep(for: .seconds(1))
                write(toolWindow, to: folder, name: "tool-\(tool.rawValue)-minimum")
                if let saved { prefs.setExpandedFrame(saved, for: tool) }
                model.miniTools.toggleExpanded()
                model.miniTools.hide()
                try? await Task.sleep(for: .seconds(0.4))
            }
            try? Data("done".utf8).write(to: folder.appendingPathComponent("done.txt"))
        }
    }

    private static var toolWindow: NSWindow? {
        NSApp.windows.first { $0 is MascotToolPanel && $0.isVisible }
    }

    /// Draws the window's content over white (the material does not render offscreen).
    private static func write(_ window: NSWindow?, to folder: URL, name: String) {
        guard let view = window?.contentView, view.bounds.width > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: view.bounds.size).fill()
        rep.draw(in: NSRect(origin: .zero, size: view.bounds.size))
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: folder.appendingPathComponent("\(name).png"))
    }
}
