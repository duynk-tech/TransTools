import AppKit
import Foundation

/// Where the tool panel was opened from; decides its placement (contracts/shell-ui.md §3).
enum ToolPanelAnchor: Equatable {
    case menuBar, mascot
}

/// data-model.md ToolPanelState: size and expanded frame per tool, kept in UserDefaults.
struct ToolPanelPreferences {
    enum Size: String { case compact, expanded }

    static let minimumExpandedSize = CGSize(width: 720, height: 560)
    static let defaultExpandedSize = CGSize(width: 920, height: 680)

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func sizeKey(_ tool: ToolKind) -> String { "ToolPanel.size.\(tool.rawValue)" }
    private func frameKey(_ tool: ToolKind) -> String { "ToolPanel.expandedFrame.\(tool.rawValue)" }

    func size(for tool: ToolKind) -> Size {
        defaults.string(forKey: sizeKey(tool)).flatMap(Size.init(rawValue:)) ?? .compact
    }

    func setSize(_ size: Size, for tool: ToolKind) {
        defaults.set(size.rawValue, forKey: sizeKey(tool))
    }

    /// The saved expanded frame, never smaller than the minimum; nil until the user has one.
    func expandedFrame(for tool: ToolKind) -> CGRect? {
        guard let string = defaults.string(forKey: frameKey(tool)) else { return nil }
        let rect = NSRectFromString(string)
        guard rect.width > 0, rect.height > 0 else { return nil }
        return CGRect(origin: rect.origin, size: Self.enforcingMinimum(rect.size))
    }

    func setExpandedFrame(_ frame: CGRect, for tool: ToolKind) {
        let fixed = CGRect(origin: frame.origin, size: Self.enforcingMinimum(frame.size))
        defaults.set(NSStringFromRect(fixed), forKey: frameKey(tool))
    }

    static func enforcingMinimum(_ size: CGSize) -> CGSize {
        CGSize(width: max(size.width, minimumExpandedSize.width),
               height: max(size.height, minimumExpandedSize.height))
    }

    /// Fits a frame inside the visible screen area: shrinks it if the screen is smaller, then
    /// moves it fully on screen.
    static func clamp(_ frame: CGRect, to visible: CGRect, margin: CGFloat = 12) -> CGRect {
        let area = visible.insetBy(dx: margin, dy: margin)
        guard area.width > 0, area.height > 0 else { return frame }
        let size = CGSize(width: min(frame.width, area.width), height: min(frame.height, area.height))
        let x = min(max(frame.minX, area.minX), area.maxX - size.width)
        let y = min(max(frame.minY, area.minY), area.maxY - size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// Frame for the expanded panel: the saved one, or a default centred on the screen.
    func expandedFrame(for tool: ToolKind, in visible: CGRect) -> CGRect {
        let base = expandedFrame(for: tool) ?? CGRect(
            x: visible.midX - Self.defaultExpandedSize.width / 2,
            y: visible.midY - Self.defaultExpandedSize.height / 2,
            width: Self.defaultExpandedSize.width, height: Self.defaultExpandedSize.height)
        return Self.clamp(base, to: visible)
    }
}

/// data-model.md MenuBarPanelPreferences.
struct MenuBarPanelPreferences {
    /// Latest captions drawn in the Meeting panel; older ones stay in the notebook.
    static let transcriptRowLimit = 200
    static let pinnedKey = "MenuBarPanel.pinned"
    static let openPanelHotkeyKey = GlobalHotkeyKind.openPanel.rawValue
    /// Mascot visibility keeps the key the floating mascot already writes.
    static let mascotVisibleKey = "FloatingMascotEnabled"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var pinned: Bool {
        get { defaults.bool(forKey: Self.pinnedKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.pinnedKey) }
    }

    var openPanelHotkeyEnabled: Bool {
        get { defaults.object(forKey: Self.openPanelHotkeyKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.openPanelHotkeyKey) }
    }

    var mascotVisible: Bool {
        get { defaults.object(forKey: Self.mascotVisibleKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.mascotVisibleKey) }
    }

    /// The captions the panel draws: the most recent `transcriptRowLimit`.
    static func visibleTranscript<T>(_ captions: [T]) -> ArraySlice<T> {
        captions.suffix(transcriptRowLimit)
    }
}
