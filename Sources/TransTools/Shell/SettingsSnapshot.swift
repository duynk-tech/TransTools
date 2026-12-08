import AppKit
import SharedCore
import SwiftUI

/// Developer check of the Settings window: launched with `TRANS_TOOLS_SETTINGS_SNAPSHOT_DIR=<folder>`,
/// the app opens Settings and writes a PNG of every sidebar page, in light and dark appearance,
/// at the default window size and at a tall size that shows the whole page, then quits.
/// Does nothing without the variable.
@MainActor
enum SettingsSnapshot {
    static func runIfRequested(model: MeetingModel?) {
        if let dir = ProcessInfo.processInfo.environment["TRANS_TOOLS_SNOW_PILE_SNAPSHOT_DIR"], !dir.isEmpty {
            renderSnowPile(to: URL(fileURLWithPath: dir, isDirectory: true))
            return
        }
        if let dir = ProcessInfo.processInfo.environment["TRANS_TOOLS_MEETING_PANEL_SNAPSHOT_DIR"], !dir.isEmpty, let model {
            renderMeetingPanel(model: model, to: URL(fileURLWithPath: dir, isDirectory: true))
            return
        }
        if let dir = ProcessInfo.processInfo.environment["TRANS_TOOLS_TTS_PANEL_SNAPSHOT_DIR"], !dir.isEmpty, let model {
            renderTTSPanel(model: model, to: URL(fileURLWithPath: dir, isDirectory: true))
            return
        }
        guard let dir = ProcessInfo.processInfo.environment["TRANS_TOOLS_SETTINGS_SNAPSHOT_DIR"], !dir.isEmpty,
              let model else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let only = ProcessInfo.processInfo.environment["TRANS_TOOLS_SETTINGS_SNAPSHOT_ONLY"]
            .map { Set($0.split(separator: ",").compactMap { Int($0) }) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            SettingsWindowController.shared.show(model: model)
            try? await Task.sleep(for: .seconds(1))
            guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "transtools-settings" }) else { return }
            let tallHeight = Double(ProcessInfo.processInfo.environment["TRANS_TOOLS_SETTINGS_SNAPSHOT_HEIGHT"] ?? "") ?? 1500
            for (appearanceName, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                for section in SettingsSection.sidebarOrder where only?.contains(section.rawValue) ?? true {
                    model.activeSettingsSection = section.rawValue
                    // An update check finishing during the run opens a sheet that dims the window.
                    AppUpdater.shared.showUpdateSheet = false
                    model.showAboutSheet = false
                    window.setFrame(NSRect(x: 40, y: 40, width: 980, height: 680), display: true)
                    try? await Task.sleep(for: .seconds(0.9))
                    write(window, to: folder, name: "settings-\(section.rawValue)-\(appearanceName)")
                    if ProcessInfo.processInfo.environment["TRANS_TOOLS_SETTINGS_SNAPSHOT_REAL"] != nil {
                        writeComposited(window, to: folder, name: "settings-\(section.rawValue)-\(appearanceName)-real")
                    }
                    if ProcessInfo.processInfo.environment["TRANS_TOOLS_SETTINGS_SNAPSHOT_TREE"] != nil, let frameView = window.contentView?.superview {
                        var lines: [String] = []
                        func dump(_ v: NSView, _ depth: Int) {
                            guard depth < 9 else { return }
                            let f = v.convert(v.bounds, to: nil)
                            lines.append(String(repeating: "  ", count: depth) + "\(type(of: v)) x=\(Int(f.minX)) y=\(Int(f.minY)) w=\(Int(f.width)) h=\(Int(f.height))" + (v.isHidden ? " hidden" : ""))
                            v.subviews.forEach { dump($0, depth + 1) }
                        }
                        dump(frameView, 0)
                        try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("tree-\(section.rawValue)-\(appearanceName).txt"), atomically: true, encoding: .utf8)
                    }
                    if ProcessInfo.processInfo.environment["TRANS_TOOLS_SETTINGS_SNAPSHOT_DEBUG"] != nil {
                        write(window, view: window.contentView, to: folder, name: "settings-\(section.rawValue)-\(appearanceName)-cv")
                    }
                    AppUpdater.shared.showUpdateSheet = false
                    window.setFrame(NSRect(x: 40, y: 40, width: 980, height: tallHeight), display: true)
                    try? await Task.sleep(for: .seconds(0.9))
                    write(window, to: folder, name: "settings-\(section.rawValue)-\(appearanceName)-full")
                }
            }
            try? Data("done".utf8).write(to: folder.appendingPathComponent("done.txt"))
            exit(0)
        }
    }

    /// Writes the snow pile on a stand-in Dock (light and dark bar) at 2x, using the real Dock
    /// width when it can be read, then quits.
    private static func renderSnowPile(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dock = SnowfallOverlay.dockFrame() ?? CGRect(x: 33, y: 10, width: 1446, height: 51)
        let canvas = CGSize(width: dock.width + 48, height: dock.height + 60)
        let local = CGRect(x: 24, y: 10, width: dock.width, height: dock.height)
        for (name, bar) in [("light", NSColor(white: 0.93, alpha: 0.85)), ("dark", NSColor(white: 0.18, alpha: 0.85))] {
            let root = CALayer()
            root.frame = CGRect(origin: .zero, size: canvas)
            let wallpaper = CAGradientLayer()
            wallpaper.frame = root.bounds
            wallpaper.colors = [NSColor(red: 0.35, green: 0.32, blue: 0.5, alpha: 1).cgColor, NSColor(red: 0.2, green: 0.25, blue: 0.42, alpha: 1).cgColor]
            root.addSublayer(wallpaper)
            let platter = CALayer()
            platter.frame = local
            platter.cornerRadius = 20
            platter.backgroundColor = bar.cgColor
            root.addSublayer(platter)
            root.addSublayer(SnowfallOverlay.makeSnowPile(on: local, age: 999))
            let scale: CGFloat = 2
            guard let ctx = CGContext(data: nil, width: Int(canvas.width * scale), height: Int(canvas.height * scale), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.scaleBy(x: scale, y: scale)
            root.render(in: ctx)
            guard let image = ctx.makeImage() else { continue }
            let rep = NSBitmapImageRep(cgImage: image)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("snow-pile-\(name).png"))
        }
        try? Data("done".utf8).write(to: folder.appendingPathComponent("done.txt"))
        exit(0)
    }

    /// Writes the menu bar Meeting panel in light and dark, then quits. The glass does not render
    /// offscreen, so the panel is drawn over the window background colour.
    private static func renderMeetingPanel(model: MeetingModel, to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                let host = NSHostingView(rootView: MenuBarMeetingPanelView(model: model, onClose: {})
                    .environment(\.colorScheme, name == "dark" ? .dark : .light))
                host.appearance = NSAppearance(named: appearance)
                let size = host.fittingSize
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: appearance)
                window.isOpaque = false
                window.backgroundColor = .clear
                window.contentView = host
                window.orderFront(nil)
                try? await Task.sleep(for: .seconds(1.2))
                writeTransparent(host, to: folder, name: "meeting-panel-\(name)")
                window.orderOut(nil)
            }
            try? Data("done".utf8).write(to: folder.appendingPathComponent("done.txt"))
            exit(0)
        }
    }

    /// The window as the window server draws it, glass included. A window's own pixels need no
    /// screen recording permission. Looked up at run time: the call is marked unavailable in
    /// the current SDK.
    private static func writeComposited(_ window: NSWindow, to folder: URL, name: String) {
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let handle = dlopen(nil, RTLD_NOW), let symbol = dlsym(handle, "CGWindowListCreateImage") else { return }
        let create = unsafeBitCast(symbol, to: CreateImage.self)
        // .optionIncludingWindow = 1 << 3; .boundsIgnoreFraming = 1 << 0, .bestResolution = 1 << 3
        guard let image = create(.null, 1 << 3, UInt32(window.windowNumber), (1 << 0) | (1 << 3))?.takeRetainedValue() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// The view alone, keeping its transparent corners (and arrow), for compositing.
    private static func writeTransparent(_ view: NSView, to folder: URL, name: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// Writes the headphone reading panel (the meeting bar popover) in light and dark, then quits.
    private static func renderTTSPanel(model: MeetingModel, to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            // Pick the longest voice name, so the render shows how a long one fits.
            let tts = TTSService.shared
            let voices = tts.availableVoices(for: model.targetLanguage.speechLocale)
            if let longest = voices.max(by: { $0.displayName.count < $1.displayName.count }) {
                tts.selectedVoiceID = longest.id
            }
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                let host = NSHostingView(rootView: EarphoneTTSPanel(model: model, openVoiceSettings: {})
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, name == "dark" ? .dark : .light))
                host.appearance = NSAppearance(named: appearance)
                let size = host.fittingSize
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: appearance)
                window.contentView = host
                window.orderFront(nil)
                try? await Task.sleep(for: .seconds(0.8))
                write(window, view: host, to: folder, name: "tts-panel-\(name)")
                window.orderOut(nil)
            }
            try? Data("done".utf8).write(to: folder.appendingPathComponent("done.txt"))
            exit(0)
        }
    }

    /// Draws the window content over the window background, then the titlebar (traffic lights,
    /// sidebar button and page title) on top. The frame view itself is not drawn: its glass
    /// backdrop renders offscreen as a grey veil over everything.
    private static func write(_ window: NSWindow, view: NSView? = nil, to folder: URL, name: String) {
        guard let content = view ?? window.contentView, content.bounds.width > 0,
              let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return }
        content.cacheDisplay(in: content.bounds, to: rep)
        let size = content.bounds.size
        let image = NSImage(size: size)
        image.lockFocus()
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: size).fill()
        }
        rep.draw(in: NSRect(origin: .zero, size: size))
        if view == nil, let frameView = content.superview {
            for titlebar in frameView.subviews where String(describing: type(of: titlebar)).contains("Titlebar") {
                guard titlebar.bounds.width > 0,
                      let barRep = titlebar.bitmapImageRepForCachingDisplay(in: titlebar.bounds) else { continue }
                titlebar.cacheDisplay(in: titlebar.bounds, to: barRep)
                clearOpaqueBlack(barRep)
                let rect = frameView.convert(titlebar.bounds, from: titlebar)
                let flipped = frameView.isFlipped ? NSRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height) : rect
                barRep.draw(in: flipped)
            }
        }
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// The sidebar's glass in the titlebar renders offscreen as solid black; let the content
    /// drawn underneath show through instead.
    private static func clearOpaqueBlack(_ rep: NSBitmapImageRep) {
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.99,
                      color.redComponent < 0.004, color.greenComponent < 0.004, color.blueComponent < 0.004 else { continue }
                rep.setColor(.clear, atX: x, y: y)
            }
        }
    }
}
