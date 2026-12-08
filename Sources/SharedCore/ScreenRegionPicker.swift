import AppKit
import Combine
import ScreenCaptureKit
import SwiftUI

// MARK: - Region Picker Model

public enum RegionPickerIntent {
    case screenshot, record, ocr

    public var actionTitle: String {
        switch self {
        case .screenshot: return "Chụp"
        case .record: return "Quay"
        case .ocr: return "Dịch chữ"
        }
    }

    var actionIcon: String {
        switch self {
        case .screenshot: return "camera.fill"
        case .record: return "record.circle"
        case .ocr: return "text.viewfinder"
        }
    }
}

public enum RegionPickerMode: Int, CaseIterable, Identifiable {
    case area, window, screen

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .area: return "Vùng"
        case .window: return "Cửa sổ"
        case .screen: return "Màn hình"
        }
    }

    var icon: String {
        switch self {
        case .area: return "rectangle.dashed"
        case .window: return "macwindow"
        case .screen: return "display"
        }
    }

    var hint: String {
        switch self {
        case .area: return "Kéo để chọn vùng · Tab đổi chế độ · Esc hủy"
        case .window: return "Bấm vào cửa sổ cần chọn · Esc hủy"
        case .screen: return "Bấm vào màn hình cần chọn · Esc hủy"
        }
    }
}

/// What the user picked. `rect` is in global points with a top-left origin, the same
/// space as `SCDisplay.frame`, `SCWindow.frame` and `CGDisplayBounds`.
public struct ScreenSelection: Equatable {
    public let displayID: CGDirectDisplayID
    public let rect: CGRect
    public let windowID: CGWindowID?
    public init(displayID: CGDirectDisplayID, rect: CGRect, windowID: CGWindowID? = nil) {
        self.displayID = displayID; self.rect = rect; self.windowID = windowID
    }
}

/// Pure geometry for the picker, kept separate so it can be unit tested.
public enum ScreenRegionGeometry {
    public enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    /// Rectangle spanned by two points, clamped to `bounds`.
    public static func rect(from a: CGPoint, to b: CGPoint, in bounds: CGRect) -> CGRect {
        let p = clamp(a, to: bounds), q = clamp(b, to: bounds)
        return CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
    }

    /// Moves `rect` by `delta` without leaving `bounds`.
    static func moved(_ rect: CGRect, by delta: CGSize, in bounds: CGRect) -> CGRect {
        var result = rect.offsetBy(dx: delta.width, dy: delta.height)
        result.origin.x = min(max(result.minX, bounds.minX), bounds.maxX - result.width)
        result.origin.y = min(max(result.minY, bounds.minY), bounds.maxY - result.height)
        return result
    }

    /// Drags one handle to `point`, keeping the opposite edges fixed. Edges never cross
    /// and the rectangle stays inside `bounds` and at least `minimum` points wide.
    static func resized(_ rect: CGRect, handle: Handle, to point: CGPoint, in bounds: CGRect, minimum: CGFloat = 8) -> CGRect {
        let p = clamp(point, to: bounds)
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        switch handle {
        case .topLeft, .left, .bottomLeft: minX = min(p.x, maxX - minimum)
        case .topRight, .right, .bottomRight: maxX = max(p.x, minX + minimum)
        case .top, .bottom: break
        }
        switch handle {
        case .topLeft, .top, .topRight: minY = min(p.y, maxY - minimum)
        case .bottomLeft, .bottom, .bottomRight: maxY = max(p.y, minY + minimum)
        case .left, .right: break
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Centre of each handle in the same space as `rect` (top-left origin).
    static func handlePoint(_ handle: Handle, of rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .top: return CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .right: return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .left: return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    static func handle(at point: CGPoint, of rect: CGRect, tolerance: CGFloat = 8) -> Handle? {
        Handle.allCases.first { handle in
            let c = handlePoint(handle, of: rect)
            return abs(c.x - point.x) <= tolerance && abs(c.y - point.y) <= tolerance
        }
    }

    /// `SCStreamConfiguration.sourceRect` is relative to the captured display.
    public static func sourceRect(for selection: CGRect, displayFrame: CGRect) -> CGRect {
        selection.offsetBy(dx: -displayFrame.minX, dy: -displayFrame.minY)
    }

    /// Pixel size for a capture, rounded to even numbers so H.264 accepts it.
    public static func pixelSize(for size: CGSize, scale: CGFloat) -> CGSize {
        CGSize(width: max(2, (size.width * scale / 2).rounded() * 2),
               height: max(2, (size.height * scale / 2).rounded() * 2))
    }

    private static func clamp(_ p: CGPoint, to bounds: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, bounds.minX), bounds.maxX), y: min(max(p.y, bounds.minY), bounds.maxY))
    }
}

@MainActor
final class RegionPickerState: ObservableObject {
    let intent: RegionPickerIntent
    @Published var mode: RegionPickerMode
    @Published var selection: CGRect?
    @Published var selectionDisplay: CGDirectDisplayID?
    @Published var selectionWindowID: CGWindowID?
    /// Window or screen under the cursor in the window and screen modes.
    @Published var hover: CGRect?
    @Published var hoverWindowID: CGWindowID?
    @Published var isDragging = false
    /// Screen whose panel shows the toolbar while nothing is selected.
    @Published var activeDisplay: CGDirectDisplayID?
    @Published var delay: Int

    init(intent: RegionPickerIntent, mode: RegionPickerMode, delay: Int) {
        self.intent = intent
        self.mode = mode
        self.delay = delay
    }

    var canConfirm: Bool { selection != nil && selectionDisplay != nil }
}

// MARK: - Picker Controller

/// Full-screen overlay for choosing an area, a window or a whole screen. One panel per
/// display; all of them share one `RegionPickerState`.
@MainActor
public final class ScreenRegionPicker {
    public static let shared = ScreenRegionPicker()
    public static let delayKey = "TransTools_CaptureDelaySeconds"

    struct OnScreenWindow {
        let id: CGWindowID
        let frame: CGRect
    }

    private var panels: [RegionPickerPanel] = []
    private var continuation: CheckedContinuation<ScreenSelection?, Never>?
    private var state: RegionPickerState?
    private(set) var windows: [OnScreenWindow] = []
    public var isActive: Bool { continuation != nil }

    private init() {}

    /// Shows the overlay and waits for a choice. Returns nil when cancelled. For
    /// screenshots and OCR the chosen timer runs before this returns.
    public func pick(intent: RegionPickerIntent, mode: RegionPickerMode = .area) async -> ScreenSelection? {
        guard !isActive else { return nil }
        let savedDelay = intent == .record ? 0 : UserDefaults.standard.integer(forKey: Self.delayKey)
        let state = RegionPickerState(intent: intent, mode: mode, delay: savedDelay)
        self.state = state
        windows = Self.onScreenWindows()
        let mouse = NSEvent.mouseLocation
        state.activeDisplay = NSScreen.screens.first { $0.frame.contains(mouse) }?.displayID ?? NSScreen.main?.displayID

        let selection: ScreenSelection? = await withCheckedContinuation { continuation in
            self.continuation = continuation
            showPanels(state: state)
        }
        if intent != .record {
            UserDefaults.standard.set(state.delay, forKey: Self.delayKey)
        }
        guard let selection else { return nil }
        // Still captures (OCR, screenshots) leave the overlay out by its window title, so
        // they need no wait. A recording does not, so give the window server a moment there.
        if intent == .record {
            try? await Task.sleep(for: .milliseconds(120))
        }
        if intent != .record, state.delay > 0 {
            await RegionCountdownPanel.run(seconds: state.delay, on: selection)
        }
        return selection
    }

    func confirm() {
        guard let state, let rect = state.selection, let display = state.selectionDisplay else { return }
        finish(ScreenSelection(displayID: display, rect: rect.integral, windowID: state.selectionWindowID))
    }

    func cancel() { finish(nil) }

    private func finish(_ selection: ScreenSelection?) {
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(returning: selection)
    }

    private func showPanels(state: RegionPickerState) {
        NSApp.activate(ignoringOtherApps: true)
        for screen in NSScreen.screens {
            guard let displayID = screen.displayID else { continue }
            let panel = RegionPickerPanel(screen: screen)
            let canvas = RegionPickerCanvasView(state: state, displayID: displayID, displayFrame: CGDisplayBounds(displayID), picker: self)
            panel.contentView = canvas
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
            if displayID == state.activeDisplay {
                panel.makeKey()
                panel.makeFirstResponder(canvas)
            }
        }
    }

    /// Topmost normal window (front to back) that contains `point`, ignoring our own.
    func window(at point: CGPoint) -> OnScreenWindow? {
        windows.first { $0.frame.contains(point) }
    }

    private static func onScreenWindows() -> [OnScreenWindow] {
        let pid = ProcessInfo.processInfo.processIdentifier
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return info.compactMap { entry in
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  (entry[kCGWindowOwnerPID as String] as? Int32) != pid,
                  (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let number = entry[kCGWindowNumber as String] as? CGWindowID,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 40, bounds.height > 40 else { return nil }
            return OnScreenWindow(id: number, frame: bounds)
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

// MARK: - Capture

public enum ScreenRegionCapture {
    /// Title of purely decorative windows (such as the snowfall) left out of captures.
    public static let decorativeWindowTitle = "TransToolsDecoration"
    /// Title of the region picker's own windows, left out so a capture can start the moment
    /// the selection ends, even if the window server has not removed them yet.
    public static let overlayWindowTitle = "TransToolsCaptureOverlay"
    static let excludedWindowTitles: Set<String> = [decorativeWindowTitle, overlayWindowTitle]

    /// Captures the selection as an image at the display's native resolution.
    public static func image(for selection: ScreenSelection) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let scale = await MainActor.run {
            NSScreen.screens.first { $0.displayID == selection.displayID }?.backingScaleFactor ?? 2
        }
        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.capturesAudio = false
        let filter: SCContentFilter
        if let windowID = selection.windowID, let window = content.windows.first(where: { $0.windowID == windowID }) {
            filter = SCContentFilter(desktopIndependentWindow: window)
            let size = ScreenRegionGeometry.pixelSize(for: window.frame.size, scale: scale)
            config.width = Int(size.width); config.height = Int(size.height)
        } else if let display = content.displays.first(where: { $0.displayID == selection.displayID }) {
            filter = SCContentFilter(display: display, excludingWindows: content.windows.filter { excludedWindowTitles.contains($0.title ?? "") })
            config.sourceRect = ScreenRegionGeometry.sourceRect(for: selection.rect, displayFrame: display.frame)
            let size = ScreenRegionGeometry.pixelSize(for: selection.rect.size, scale: scale)
            config.width = Int(size.width); config.height = Int(size.height)
        } else {
            throw NSError(domain: "ScreenRegionCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: "Màn hình hoặc cửa sổ đã chọn không còn khả dụng."])
        }
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

// MARK: - Overlay Window & Canvas

final class RegionPickerPanel: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = ScreenRegionCapture.overlayWindowTitle
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class RegionPickerCanvasView: NSView {
    private enum Drag {
        case create(anchor: CGPoint)
        case move(start: CGPoint, original: CGRect)
        case resize(ScreenRegionGeometry.Handle)
    }

    private let state: RegionPickerState
    private let displayID: CGDirectDisplayID
    /// This screen in global top-left points.
    private let displayFrame: CGRect
    private weak var picker: ScreenRegionPicker?
    private var drag: Drag?
    private var cancellables: Set<AnyCancellable> = []
    private let toolbar: NSHostingView<RegionPickerToolbar>

    init(state: RegionPickerState, displayID: CGDirectDisplayID, displayFrame: CGRect, picker: ScreenRegionPicker) {
        self.state = state
        self.displayID = displayID
        self.displayFrame = displayFrame
        self.picker = picker
        toolbar = NSHostingView(rootView: RegionPickerToolbar(
            state: state,
            onConfirm: { [weak picker] in picker?.confirm() },
            onCancel: { [weak picker] in picker?.cancel() }
        ))
        super.init(frame: NSRect(origin: .zero, size: displayFrame.size))
        addSubview(toolbar)
        state.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.needsDisplay = true
                self?.layoutToolbar()
            }
            .store(in: &cancellables)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        layoutToolbar()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate, .mouseEnteredAndExited], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    // MARK: Coordinates

    private func global(_ local: CGPoint) -> CGPoint {
        CGPoint(x: local.x + displayFrame.minX, y: local.y + displayFrame.minY)
    }

    private func local(_ rect: CGRect) -> CGRect {
        rect.offsetBy(dx: -displayFrame.minX, dy: -displayFrame.minY)
    }

    private func point(of event: NSEvent) -> CGPoint {
        global(convert(event.locationInWindow, from: nil))
    }

    private var selectionHere: CGRect? {
        guard state.selectionDisplay == displayID, let rect = state.selection else { return nil }
        return rect
    }

    // MARK: Mouse

    override func mouseEntered(with event: NSEvent) {
        if state.selection == nil, state.activeDisplay != displayID { state.activeDisplay = displayID }
        window?.makeKey()
        window?.makeFirstResponder(self)
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
        let p = point(of: event)
        switch state.mode {
        case .area:
            if state.hover != nil { state.hover = nil }
        case .window:
            let target = picker?.window(at: p)
            if state.hover != target?.frame { state.hover = target?.frame; state.hoverWindowID = target?.id }
        case .screen:
            if state.hover != displayFrame { state.hover = displayFrame }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = point(of: event)
        switch state.mode {
        case .window:
            guard let target = picker?.window(at: p) else { return }
            select(target.frame, windowID: target.id, display: displayContaining(target.frame))
            picker?.confirm()
        case .screen:
            select(displayFrame, windowID: nil, display: displayID)
            picker?.confirm()
        case .area:
            if let rect = selectionHere {
                if event.clickCount == 2, rect.contains(p) { picker?.confirm(); return }
                if let handle = ScreenRegionGeometry.handle(at: p, of: rect) {
                    drag = .resize(handle)
                } else if rect.contains(p) {
                    drag = .move(start: p, original: rect)
                } else {
                    drag = .create(anchor: p)
                }
            } else {
                drag = .create(anchor: p)
            }
            state.isDragging = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard state.mode == .area, let drag else { return }
        let p = point(of: event)
        switch drag {
        case .create(let anchor):
            select(ScreenRegionGeometry.rect(from: anchor, to: p, in: displayFrame), windowID: nil, display: displayID)
        case .move(let start, let original):
            let delta = CGSize(width: p.x - start.x, height: p.y - start.y)
            state.selection = ScreenRegionGeometry.moved(original, by: delta, in: displayFrame)
        case .resize(let handle):
            if let rect = selectionHere {
                state.selection = ScreenRegionGeometry.resized(rect, handle: handle, to: p, in: displayFrame)
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        drag = nil
        state.isDragging = false
        if let rect = selectionHere, rect.width < 6 || rect.height < 6 {
            select(nil, windowID: nil, display: nil)
        }
    }

    override func rightMouseDown(with event: NSEvent) { picker?.cancel() }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: picker?.cancel() // Esc
        case 36, 76: picker?.confirm() // Return, Enter
        case 48: // Tab
            let all = RegionPickerMode.allCases
            state.mode = all[(state.mode.rawValue + 1) % all.count]
            state.hover = nil
            if state.mode != .area { select(nil, windowID: nil, display: nil) }
        case 123, 124, 125, 126: // Arrows nudge the area
            guard state.mode == .area, let rect = selectionHere else { return }
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            let delta: CGSize = [123: CGSize(width: -step, height: 0), 124: CGSize(width: step, height: 0),
                                 125: CGSize(width: 0, height: step), 126: CGSize(width: 0, height: -step)][event.keyCode] ?? .zero
            state.selection = ScreenRegionGeometry.moved(rect, by: delta, in: displayFrame)
        default:
            super.keyDown(with: event)
        }
    }

    private func select(_ rect: CGRect?, windowID: CGWindowID?, display: CGDirectDisplayID?) {
        state.selection = rect
        state.selectionWindowID = windowID
        state.selectionDisplay = display
        if let display { state.activeDisplay = display }
    }

    /// Display holding the largest part of `rect`.
    private func displayContaining(_ rect: CGRect) -> CGDirectDisplayID {
        let ids = NSScreen.screens.compactMap(\.displayID)
        return ids.max { a, b in
            let ia = CGDisplayBounds(a).intersection(rect), ib = CGDisplayBounds(b).intersection(rect)
            return ia.width * ia.height < ib.width * ib.height
        } ?? displayID
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let highlight: CGRect? = {
            if let rect = selectionHere { return local(rect) }
            if let hover = state.hover, hover.intersects(displayFrame) { return local(hover) }
            return nil
        }()

        // Dim everything except the highlighted rectangle.
        context.saveGState()
        context.addRect(bounds)
        if let highlight { context.addRect(highlight) }
        context.setFillColor(NSColor.black.withAlphaComponent(0.38).cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()

        guard let highlight else { return }
        let isArea = state.mode == .area && selectionHere != nil
        let accent = NSColor(TransToolsTheme.accent)

        if isArea {
            NSColor.white.withAlphaComponent(0.95).setStroke()
            let border = NSBezierPath(rect: highlight.insetBy(dx: -0.5, dy: -0.5))
            border.lineWidth = 1
            border.stroke()
            if state.isDragging { drawThirds(in: highlight) }
            for handle in ScreenRegionGeometry.Handle.allCases {
                let c = ScreenRegionGeometry.handlePoint(handle, of: highlight)
                let dot = NSBezierPath(ovalIn: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9))
                context.saveGState()
                context.setShadow(offset: .zero, blur: 3, color: NSColor.black.withAlphaComponent(0.45).cgColor)
                NSColor.white.setFill()
                dot.fill()
                context.restoreGState()
                accent.setStroke()
                dot.lineWidth = 1.5
                dot.stroke()
            }
            drawSizeLabel(for: highlight)
        } else {
            accent.withAlphaComponent(0.14).setFill()
            NSBezierPath(rect: highlight).fill()
            accent.setStroke()
            let border = NSBezierPath(rect: highlight.insetBy(dx: 1.5, dy: 1.5))
            border.lineWidth = 3
            border.stroke()
        }
    }

    private func drawThirds(in rect: CGRect) {
        NSColor.white.withAlphaComponent(0.28).setStroke()
        let path = NSBezierPath()
        for i in 1...2 {
            let x = rect.minX + rect.width * CGFloat(i) / 3
            let y = rect.minY + rect.height * CGFloat(i) / 3
            path.move(to: CGPoint(x: x, y: rect.minY)); path.line(to: CGPoint(x: x, y: rect.maxY))
            path.move(to: CGPoint(x: rect.minX, y: y)); path.line(to: CGPoint(x: rect.maxX, y: y))
        }
        path.lineWidth = 0.5
        path.stroke()
    }

    private func drawSizeLabel(for rect: CGRect) {
        let text = "\(Int(rect.width)) × \(Int(rect.height))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attributes)
        var pill = CGRect(x: rect.minX, y: rect.minY - size.height - 12, width: size.width + 14, height: size.height + 6)
        if pill.minY < 4 { pill.origin.y = rect.minY + 6; pill.origin.x = rect.minX + 6 }
        NSColor(calibratedWhite: 0.08, alpha: 0.88).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(at: CGPoint(x: pill.minX + 7, y: pill.minY + 3), withAttributes: attributes)
    }

    // MARK: Toolbar

    private func layoutToolbar() {
        let showsHere = (state.selectionDisplay ?? state.activeDisplay) == displayID && !state.isDragging
        toolbar.isHidden = !showsHere
        guard showsHere else { return }
        let size = toolbar.fittingSize
        var origin: CGPoint
        if let rect = selectionHere.map(local), state.mode == .area {
            origin = CGPoint(x: rect.midX - size.width / 2, y: rect.maxY + 12)
            if origin.y + size.height > bounds.height - 12 { origin.y = rect.minY - size.height - 12 }
            if origin.y < 12 { origin.y = rect.maxY - size.height - 12 }
        } else {
            origin = CGPoint(x: bounds.midX - size.width / 2, y: 64)
        }
        origin.x = min(max(origin.x, 12), bounds.width - size.width - 12)
        toolbar.frame = CGRect(origin: origin, size: size)
    }
}

// MARK: - Toolbar

struct RegionPickerToolbar: View {
    @ObservedObject var state: RegionPickerState
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(RegionPickerMode.allCases) { mode in
                        let selected = state.mode == mode
                        Button {
                            state.mode = mode
                            state.hover = nil
                            if mode != .area {
                                state.selection = nil
                                state.selectionDisplay = nil
                                state.selectionWindowID = nil
                            }
                        } label: {
                            Label(mode.title, systemImage: mode.icon)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.68))
                                .padding(.horizontal, 9)
                                .frame(height: 26)
                                .background(selected ? Color.white.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                if state.intent != .record {
                    Menu {
                        ForEach([0, 3, 5, 10], id: \.self) { seconds in
                            Button(seconds == 0 ? "Không hẹn giờ" : "Hẹn giờ \(seconds) giây") { state.delay = seconds }
                        }
                    } label: {
                        Label(state.delay == 0 ? "Hẹn giờ" : "\(state.delay)s", systemImage: "timer")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(state.delay == 0 ? Color.white.opacity(0.68) : Color.white)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }

                Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: 18)

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Hủy (Esc)")

                if state.mode == .area {
                    Button(action: onConfirm) {
                        Label(state.intent.actionTitle, systemImage: state.intent.actionIcon)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(
                                (state.intent == .record ? Color.red : TransToolsTheme.accent).opacity(state.canConfirm ? 1 : 0.35),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!state.canConfirm)
                    .help("\(state.intent.actionTitle) (Enter)")
                }
            }
            if state.selection == nil {
                Text(state.mode.hint)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(red: 0.08, green: 0.10, blue: 0.13).opacity(0.94), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }
}

// MARK: - Countdown

@MainActor
enum RegionCountdownPanel {
    /// Shows a large countdown over the selection, then removes it before returning.
    static func run(seconds: Int, on selection: ScreenSelection) async {
        guard let screen = NSScreen.screens.first(where: { $0.displayID == selection.displayID }) else { return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        // Convert the top-left selection centre to AppKit's bottom-left space.
        let center = CGPoint(x: selection.rect.midX, y: primaryHeight - selection.rect.midY)
        let size: CGFloat = 96
        let panel = NSPanel(contentRect: CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = ScreenRegionCapture.overlayWindowTitle
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        for remaining in stride(from: seconds, through: 1, by: -1) {
            panel.contentView = NSHostingView(rootView:
                Text("\(remaining)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Color.black.opacity(0.62), in: Circle())
            )
            panel.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(1))
        }
        // Left out of captures by its title, so no wait for the window server here.
        panel.orderOut(nil)
    }
}
