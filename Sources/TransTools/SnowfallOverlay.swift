import AppKit
import ApplicationServices
import QuartzCore
import SharedCore

/// Decorative snow falling over the whole screen ("Tuyết rơi").
///
/// One see-through window per display shows a Core Animation particle emitter. The window
/// ignores the mouse, never becomes key, sits on every Space, and is left out of OCR
/// captures, so it changes nothing about how the app or other apps work. The particles are
/// animated by the window server, so the app itself does no per-frame work. Off by default,
/// and never shown while Reduce Motion is on.
@MainActor
final class SnowfallOverlay {
    static let shared = SnowfallOverlay()
    static let settingKey = "SnowfallEnabled"

    private var windows: [NSWindow] = []
    private var observers: [NSObjectProtocol] = []
    /// The strip over the Dock: flakes falling across it and snow piling up on its top edge.
    private var dockWindow: NSWindow?
    private var dockRect: CGRect?
    private var dockTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    /// When the snow started, so the pile keeps its depth when the Dock changes size.
    private var pileStart: CFTimeInterval?

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.settingKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.settingKey)
            refresh()
        }
    }

    /// Call once at launch: shows the snow if it was left on and follows display and
    /// Reduce Motion changes.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SnowfallOverlay.shared.rebuild() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SnowfallOverlay.shared.refresh() }
        })
        refresh()
    }

    /// Developer check: `TRANS_TOOLS_SNOW_PREVIEW=1` shows the snow and lets screenshots see it.
    private static let isPreview = ProcessInfo.processInfo.environment["TRANS_TOOLS_SNOW_PREVIEW"] == "1"

    private var shouldShow: Bool {
        Self.isPreview || (isEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func refresh() {
        if shouldShow {
            if windows.isEmpty { rebuild() }
        } else {
            tearDown()
        }
    }

    private func rebuild() {
        tearDown()
        guard shouldShow else { return }
        windows = NSScreen.screens.map(Self.makeWindow)
        windows.forEach { $0.orderFrontRegardless() }
        if pileStart == nil { pileStart = CACurrentMediaTime() }
        updateDock()
        // The Dock grows and shrinks as apps open and quit; follow it, cheaply.
        dockTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated { SnowfallOverlay.shared.updateDock() }
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                // The Dock animates the change; read it once it has settled.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    MainActor.assumeIsolated { SnowfallOverlay.shared.updateDock() }
                }
            })
        }
    }

    private func tearDown() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        dockWindow?.orderOut(nil)
        dockWindow = nil
        dockRect = nil
        dockTimer?.invalidate()
        dockTimer = nil
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        if !shouldShow { pileStart = nil }
    }

    // MARK: Snow on the Dock

    /// Puts the Dock strip where the Dock is now, or takes it away when the Dock is hidden
    /// or on the side of the screen.
    private func updateDock() {
        guard shouldShow else { return }
        let rect = Self.dockFrame()
        guard let rect else {
            dockWindow?.orderOut(nil)
            dockWindow = nil
            dockRect = nil
            return
        }
        if let dockRect, dockWindow != nil,
           abs(dockRect.minX - rect.minX) < 1, abs(dockRect.width - rect.width) < 1, abs(dockRect.maxY - rect.maxY) < 1 {
            return
        }
        dockRect = rect
        dockWindow?.orderOut(nil)
        let window = Self.makeDockWindow(dock: rect, pileAge: CACurrentMediaTime() - (pileStart ?? CACurrentMediaTime()))
        window.orderFrontRegardless()
        dockWindow = window
    }

    /// The Dock's bar in screen coordinates, when it sits along the bottom and is showing.
    /// Read through Accessibility when the app has it; otherwise estimated from the Dock's
    /// settings and the space it takes from the screen.
    static func dockFrame() -> CGRect? {
        guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.minY - $0.frame.minY > 8 }) else { return nil }
        let band = screen.visibleFrame.minY - screen.frame.minY
        if AXIsProcessTrusted(), let rect = accessibilityDockFrame(), rect.width > rect.height,
           screen.frame.intersects(rect), rect.maxY <= screen.visibleFrame.minY + 12 {
            return rect
        }
        // Estimate: one tile per Dock item, centred along the bottom.
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let tile = CGFloat(dock?.double(forKey: "tilesize") ?? 0).clamped(to: 16...128, default: 48)
        let pinned = (dock?.array(forKey: "persistent-apps")?.count ?? 0) + (dock?.array(forKey: "persistent-others")?.count ?? 0)
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.count
        let items = max(pinned, running) + 4
        let width = min(screen.frame.width - 40, CGFloat(items) * (tile + 9) + 16)
        let height = min(band - 4, tile + 14)
        return CGRect(x: screen.frame.midX - width / 2, y: screen.frame.minY + band - height - 2, width: width, height: height)
    }

    private static func accessibilityDockFrame() -> CGRect? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &children) == .success,
              let list = (children as? [AXUIElement])?.first else { return nil }
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        // Accessibility measures from the top of the main screen, downwards.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: origin.x, y: top - origin.y - size.height, width: size.width, height: size.height)
    }

    /// Height of the strip above the Dock that the falling flakes cross before they reach it.
    private static let dockFallHeight: CGFloat = 70

    /// A strip just above the Dock's level, so flakes fall over the Dock and snow settles on
    /// it. It ignores the mouse, so the Dock works as usual underneath.
    static func makeDockWindow(dock: CGRect, pileAge: CFTimeInterval) -> NSWindow {
        let frame = CGRect(x: dock.minX - 24, y: dock.minY - 6, width: dock.width + 48,
                           height: dock.height + 6 + dockFallHeight)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.title = ScreenRegionCapture.decorativeWindowTitle
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.sharingType = isPreview ? .readOnly : .none
        window.isExcludedFromWindowsMenu = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        // Not on full-screen Spaces: the Dock is hidden there.
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        let local = CGRect(x: dock.minX - frame.minX, y: dock.minY - frame.minY, width: dock.width, height: dock.height)
        view.layer?.addSublayer(makeDockFlakes(size: frame.size))
        view.layer?.addSublayer(makeSnowPile(on: local, age: pileAge))
        window.contentView = view
        window.setFrame(frame, display: false)
        return window
    }

    /// Flakes that enter at the top of the strip and melt away as they cross the Dock.
    private static func makeDockFlakes(size: CGSize) -> CAEmitterLayer {
        let emitter = CAEmitterLayer()
        emitter.frame = CGRect(origin: .zero, size: size)
        emitter.emitterPosition = CGPoint(x: size.width / 2, y: size.height + 8)
        emitter.emitterSize = CGSize(width: size.width, height: 1)
        emitter.emitterShape = .line
        emitter.renderMode = .unordered
        emitter.beginTime = CACurrentMediaTime() - 8
        // Same density as the screen-wide snow (it has 12 flakes a second per 1440 pt).
        let density = Float(size.width / 1440)
        emitter.emitterCells = [
            dockCell(image: softFlake, birthRate: 9 * density, scale: 0.5, speed: 46, height: size.height),
            dockCell(image: crystalFlake, birthRate: 3 * density, scale: 0.42, speed: 34, height: size.height),
        ]
        return emitter
    }

    private static func dockCell(image: CGImage?, birthRate: Float, scale: CGFloat, speed: CGFloat, height: CGFloat) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = image
        cell.birthRate = birthRate
        let lifetime = Float((height + 8) / speed)
        cell.lifetime = lifetime
        cell.velocity = speed
        cell.velocityRange = speed * 0.25
        cell.emissionLongitude = -.pi / 2
        cell.emissionRange = .pi / 12
        cell.xAcceleration = 4
        cell.scale = scale
        cell.scaleRange = 0.2
        cell.spin = 0.4
        cell.spinRange = 1.2
        cell.alphaRange = 0.3
        // Fade out over the last part of the fall, as if landing on the Dock.
        cell.alphaSpeed = -0.85 / lifetime
        cell.color = NSColor.white.withAlphaComponent(0.9).cgColor
        return cell
    }

    /// Snow lying along the Dock's top edge: an uneven ridge with a few drips over the front,
    /// shaded so it reads on light and dark wallpapers. It builds up over the first two minutes.
    static func makeSnowPile(on dock: CGRect, age: CFTimeInterval) -> CALayer {
        let maxDepth: CGFloat = 11
        let base = dock.maxY - 2
        let inset = min(14, dock.height * 0.3)
        let left = dock.minX + inset, right = dock.maxX - inset
        var rng = SeededRandom(seed: UInt64(max(1, dock.width.rounded())))

        // The ridge: depth tapers to nothing at the ends, with soft lumps along the way.
        let phases = (0..<3).map { _ in CGFloat(rng.next()) * .pi * 2 }
        func depth(_ x: CGFloat) -> CGFloat {
            let t = (x - left) / max(1, right - left)
            let edge = min(1, min(x - left, right - x) / 26)
            let ends = edge * edge * (3 - 2 * edge)
            let lumps = 0.64 + 0.2 * sin(t * 23 + phases[0]) + 0.11 * sin(t * 61 + phases[1]) + 0.05 * sin(t * 149 + phases[2])
            return maxDepth * ends * lumps
        }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: base))
        var x = left
        var previous = CGPoint(x: left, y: base)
        while x < right {
            x = min(right, x + 5)
            let point = CGPoint(x: x, y: base + depth(x))
            let mid = CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2)
            path.addQuadCurve(to: mid, control: previous)
            previous = point
        }
        path.addLine(to: CGPoint(x: right, y: base))
        // The underside follows the Dock's edge, with a few drips hanging over it.
        var dripX = right - CGFloat(40 + rng.next() * 60)
        while dripX > left + 30 {
            let w = CGFloat(5 + rng.next() * 5), h = CGFloat(2.5 + rng.next() * 3.5)
            path.addLine(to: CGPoint(x: dripX + w / 2, y: base))
            path.addCurve(to: CGPoint(x: dripX - w / 2, y: base),
                          control1: CGPoint(x: dripX + w / 2, y: base - h * 1.3), control2: CGPoint(x: dripX - w / 2, y: base - h * 1.3))
            dripX -= CGFloat(70 + rng.next() * 130)
        }
        path.closeSubpath()

        let bounds = CGRect(x: dock.minX, y: base - 8, width: dock.width, height: maxDepth + 12)
        let container = CALayer()
        container.frame = bounds
        // Grows from the Dock's edge upwards.
        container.anchorPoint = CGPoint(x: 0.5, y: (base - bounds.minY) / bounds.height)
        container.position = CGPoint(x: bounds.midX, y: base)

        var shift = CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY)
        let localPath = path.copy(using: &shift) ?? path
        let shape = CAShapeLayer()
        shape.frame = container.bounds
        shape.path = localPath

        let fill = CAGradientLayer()
        fill.frame = container.bounds
        fill.colors = [NSColor(red: 0.80, green: 0.86, blue: 0.95, alpha: 1).cgColor,
                       NSColor(white: 0.97, alpha: 1).cgColor, NSColor.white.cgColor]
        fill.locations = [0, 0.55, 1]
        fill.startPoint = CGPoint(x: 0.5, y: 0)
        fill.endPoint = CGPoint(x: 0.5, y: 1)
        fill.mask = shape

        let shadow = CAShapeLayer()
        shadow.frame = container.bounds
        shadow.path = localPath
        shadow.fillColor = NSColor.white.cgColor
        shadow.shadowColor = NSColor(red: 0.1, green: 0.15, blue: 0.3, alpha: 1).cgColor
        shadow.shadowOpacity = 0.35
        shadow.shadowRadius = 2
        shadow.shadowOffset = CGSize(width: 0, height: -1)

        container.addSublayer(shadow)
        container.addSublayer(fill)

        let grow = CABasicAnimation(keyPath: "transform.scale.y")
        grow.fromValue = 0.08
        grow.toValue = 1
        grow.duration = 120
        grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
        grow.beginTime = CACurrentMediaTime() - min(age, 120)
        grow.fillMode = .both
        grow.isRemovedOnCompletion = false
        container.add(grow, forKey: "grow")
        return container
    }

    private static func makeWindow(for screen: NSScreen) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.title = ScreenRegionCapture.decorativeWindowTitle
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.sharingType = isPreview ? .readOnly : .none
        window.isExcludedFromWindowsMenu = true
        // Above ordinary windows, below the mascot, panels and menus.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer?.addSublayer(makeEmitter(size: screen.frame.size))
        window.contentView = view
        window.setFrame(screen.frame, display: false)
        return window
    }

    private static func makeEmitter(size: CGSize) -> CAEmitterLayer {
        let emitter = CAEmitterLayer()
        emitter.frame = CGRect(origin: .zero, size: size)
        // Layer coordinates here start at the bottom: emit along a line just above the top.
        emitter.emitterPosition = CGPoint(x: size.width / 2, y: size.height + 24)
        emitter.emitterSize = CGSize(width: size.width * 1.2, height: 1)
        emitter.emitterShape = .line
        emitter.renderMode = .unordered
        // Start part-way through so the screen is not empty for the first seconds.
        emitter.beginTime = CACurrentMediaTime() - 20
        let density = Float(size.width / 1440)
        emitter.emitterCells = [
            cell(image: softFlake, birthRate: 9 * density, scale: 0.5, scaleRange: 0.3, speed: 46, size: size),
            cell(image: crystalFlake, birthRate: 3 * density, scale: 0.42, scaleRange: 0.18, speed: 34, size: size),
        ]
        return emitter
    }

    private static func cell(image: CGImage?, birthRate: Float, scale: CGFloat, scaleRange: CGFloat,
                             speed: CGFloat, size: CGSize) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = image
        cell.birthRate = birthRate
        cell.lifetime = Float((size.height + 80) / (speed * 0.6))
        cell.velocity = speed
        cell.velocityRange = speed * 0.4
        cell.emissionLongitude = -.pi / 2
        cell.emissionRange = .pi / 10
        cell.xAcceleration = 4
        cell.yAcceleration = -3
        cell.scale = scale
        cell.scaleRange = scaleRange
        cell.spin = 0.4
        cell.spinRange = 1.2
        cell.alphaRange = 0.35
        cell.color = NSColor.white.withAlphaComponent(0.85).cgColor
        return cell
    }

    /// A soft round flake.
    private static let softFlake: CGImage? = render(size: 24) { ctx, s in
        let colors = [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0.55).cgColor, NSColor.white.withAlphaComponent(0).cgColor]
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.45, 1]) else { return }
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: s / 2, options: [])
    }

    /// A six-armed crystal with a faint blue edge so it also shows on white.
    private static let crystalFlake: CGImage? = render(size: 32) { ctx, s in
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.setLineCap(.round)
        for (width, color) in [(3.2, NSColor(red: 0.55, green: 0.72, blue: 0.95, alpha: 0.55)), (1.6, NSColor.white)] {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            for k in 0..<6 {
                let a = Double(k) * .pi / 3
                let tip = CGPoint(x: c.x + CGFloat(cos(a)) * s * 0.42, y: c.y + CGFloat(sin(a)) * s * 0.42)
                ctx.move(to: c)
                ctx.addLine(to: tip)
                for side in [-1.0, 1.0] {
                    let base = CGPoint(x: c.x + CGFloat(cos(a)) * s * 0.26, y: c.y + CGFloat(sin(a)) * s * 0.26)
                    let b = a + side * .pi / 4
                    ctx.move(to: base)
                    ctx.addLine(to: CGPoint(x: base.x + CGFloat(cos(b)) * s * 0.12, y: base.y + CGFloat(sin(b)) * s * 0.12))
                }
            }
            ctx.strokePath()
        }
    }

    private static func render(size: Int, _ draw: (CGContext, CGFloat) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(ctx, CGFloat(size))
        return ctx.makeImage()
    }
}

/// A small fixed-seed generator, so the pile keeps its shape while the Dock stays the same width.
private struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
    /// 0..<1
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>, default value: CGFloat) -> CGFloat {
        self == 0 ? value : Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
