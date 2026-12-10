import CoreGraphics
import Foundation

/// How the mascot's tools open when it is clicked, picked in Settings.
enum MascotMenuStyle: String, CaseIterable, Identifiable {
    /// Round chips in a ring around the mascot (`MascotWheelLayout`).
    case ring
    /// Round chips shaped like a lowercase "d": a bowl round the mascot and a stem rising
    /// beside it (`MascotShapeLayout.letterD`). Stored as "column", its earlier name.
    case letterD = "column"
    /// Round chips in a half-moon over the mascot's head (`MascotShapeLayout.halfMoon`).
    case halfMoon
    /// One glass card with group headings, like a macOS menu (`MascotCardLayout`).
    case card
    /// A glass card with a grid of icons and names, like Control Center (`MascotPanelLayout`).
    case grid
    /// A glass bar of icons under the mascot, like the Dock (`MascotPanelLayout`).
    case dock
    /// Rounded icons fanning out beside the mascot like a Dock stack (`MascotFanLayout`).
    case fan

    static let defaultsKey = "Mascot_MenuStyle"

    static var current: MascotMenuStyle {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(MascotMenuStyle.init(rawValue:)) ?? .ring
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ring: return "Vòng tròn"
        case .letterD: return "Chữ d"
        case .halfMoon: return "Bán nguyệt"
        case .card: return "Thẻ kính"
        case .grid: return "Lưới"
        case .dock: return "Thanh Dock"
        case .fan: return "Quạt Stack"
        }
    }

    var detail: String {
        switch self {
        case .ring: return "Nút tròn quanh mascot"
        case .letterD: return "Bụng tròn dưới, nét thẳng lên trên"
        case .halfMoon: return "Vòm cung trên đầu mascot"
        case .card: return "Một khối gộp nhóm, dễ đọc nhất"
        case .grid: return "Ô icon và tên, như Control Center"
        case .dock: return "Thanh icon ngang như Dock"
        case .fan: return "Icon cong lên như Stack trên Dock"
        }
    }

    var symbol: String {
        switch self {
        case .ring: return "circle.dotted"
        case .letterD: return "character"
        case .halfMoon: return "rainbow"
        case .card: return "list.bullet.rectangle.portrait"
        case .grid: return "square.grid.3x3.fill"
        case .dock: return "dock.rectangle"
        case .fan: return "rectangle.stack"
        }
    }

    /// Styles drawn as round chips with the hovered one's name above the mascot.
    var usesRoundChips: Bool { self == .ring || self == .letterD || self == .halfMoon }
}

/// The open menu's geometry for one style, centred on the mascot.
struct MascotMenuGeometry: Equatable {
    var style: MascotMenuStyle
    /// Round chips (ring, letter d, half-moon).
    var chips: MascotWheelLayout?
    var card: MascotCardLayout?
    /// The grid card or the Dock bar.
    var panel: MascotPanelLayout?
    var fan: MascotFanLayout?
    /// Side of the square canvas, centred on the mascot, that holds the whole menu.
    var canvasSize: CGFloat
    /// True when nothing fitted on screen: the window should be pushed back onto it.
    var needsClamp: Bool

    static func make(style: MascotMenuStyle = .current, groups: [Int], center: CGPoint, screen: CGRect?) -> MascotMenuGeometry {
        let count = groups.reduce(0, +)
        switch style {
        case .ring, .letterD, .halfMoon:
            var l: MascotWheelLayout
            switch style {
            case .letterD: l = MascotShapeLayout.letterD(count: count, center: center, screen: screen)
            case .halfMoon: l = MascotShapeLayout.halfMoon(count: count, center: center, screen: screen)
            default: l = MascotWheelLayout.make(groups: groups, center: center, screen: screen)
            }
            // Too close to an edge for the shape: the ring's fan, which opens into the screen.
            if l.needsClamp, style != .ring { l = MascotWheelLayout.make(groups: groups, center: center, screen: screen) }
            return MascotMenuGeometry(style: style, chips: l, canvasSize: l.canvasSize, needsClamp: l.needsClamp)
        case .card:
            let l = MascotCardLayout.make(groups: groups, center: center, screen: screen)
            return MascotMenuGeometry(style: style, card: l, canvasSize: l.canvasSize, needsClamp: l.needsClamp)
        case .grid:
            let l = MascotPanelLayout.grid(count: count, center: center, screen: screen)
            return MascotMenuGeometry(style: style, panel: l, canvasSize: l.canvasSize, needsClamp: l.needsClamp)
        case .dock:
            let l = MascotPanelLayout.dock(count: count, center: center, screen: screen)
            return MascotMenuGeometry(style: style, panel: l, canvasSize: l.canvasSize, needsClamp: l.needsClamp)
        case .fan:
            let l = MascotFanLayout.make(count: count, center: center, screen: screen)
            return MascotMenuGeometry(style: style, fan: l, canvasSize: l.canvasSize, needsClamp: l.needsClamp)
        }
    }
}

/// Round-chip shapes other than the full ring. Offsets are from the mascot's centre in view
/// points (y grows downward); the centre and screen are AppKit screen points (y grows upward).
enum MascotShapeLayout {
    static let chipSize = MascotWheelLayout.chipSize

    /// A lowercase "d": the first tools down a straight stem right of the mascot, from above
    /// its head to below its middle, then the rest round a bowl that holds the mascot (bottom,
    /// left, top). Mirrored to a "b" near the right edge, flipped to a "q" under the menu bar;
    /// `needsClamp` when it still does not fit (the menu then falls back to the ring).
    static func letterD(count: Int, center: CGPoint, screen: CGRect?) -> MascotWheelLayout {
        // The bowl is a ring of `bowl + 1` even steps with the last step left open for the
        // stem; the stem rises from the bowl's rightmost chip at that same step, so every
        // pair of neighbours, round the bowl or up the stem, is the same distance apart.
        let radius: CGFloat = 96
        let bowl = min(count, max(3, count - 3))
        let stem = count - bowl
        let step = 2 * CGFloat.pi / CGFloat(bowl + 1)
        let pitch = 2 * radius * sin(step / 2)
        let area = screen?.insetBy(dx: 8, dy: 8)
        let half = chipSize / 2

        // Stem from the top down to just above the bowl's rightmost chip.
        var points = (0..<stem).map { k in CGPoint(x: radius, y: -CGFloat(stem - k) * pitch) }
        // Bowl: from the rightmost chip round the bottom, left and top.
        points += (0..<bowl).map { j in
            let theta = CGFloat(j) * step
            return CGPoint(x: cos(theta) * radius, y: sin(theta) * radius)
        }

        var needsClamp = false
        if let area {
            func fits(_ list: [CGPoint]) -> (x: Bool, y: Bool) {
                let x = list.allSatisfy { center.x + $0.x - half >= area.minX && center.x + $0.x + half <= area.maxX }
                let y = list.allSatisfy { center.y - $0.y - half >= area.minY && center.y - $0.y + half <= area.maxY }
                return (x, y)
            }
            if !fits(points).x { points = points.map { CGPoint(x: -$0.x, y: $0.y) } }
            if !fits(points).y { points = points.map { CGPoint(x: $0.x, y: -$0.y) } }
            let final = fits(points)
            needsClamp = !(final.x && final.y)
        }
        return finish(points, power: .zero, hidePowerInside: true, needsClamp: needsClamp)
    }

    /// A half-moon over the mascot's head, evenly spaced from left to right; under it when
    /// the menu bar is too close.
    static func halfMoon(count: Int, center: CGPoint, screen: CGRect?) -> MascotWheelLayout {
        let radius: CGFloat = 162
        let n = max(count, 1)
        var points = (0..<count).map { i -> CGPoint in
            let t = n > 1 ? CGFloat(i) / CGFloat(n - 1) : 0.5
            let theta = CGFloat.pi + CGFloat.pi * t  // left, over the top, right
            return CGPoint(x: cos(theta) * radius, y: sin(theta) * radius - 10)
        }
        var needsClamp = false
        if let area = screen?.insetBy(dx: 8, dy: 8) {
            let half = chipSize / 2
            if center.y + radius + 10 + half > area.maxY { points = points.map { CGPoint(x: $0.x, y: -$0.y) } }
            if center.x - radius - half < area.minX || center.x + radius + half > area.maxX { needsClamp = true }
        }
        let below = (points.first?.y ?? 0) > 0
        return finish(points, power: CGPoint(x: 0, y: below ? -64 : 66), hidePowerInside: false, needsClamp: needsClamp)
    }

    /// `hidePowerInside`: the hide button goes under the mascot inside the bowl, so it is
    /// placed at `power` only when that is clear of every chip, else under the mascot.
    private static func finish(_ points: [CGPoint], power: CGPoint, hidePowerInside: Bool, needsClamp: Bool) -> MascotWheelLayout {
        let clear: (CGPoint) -> Bool = { p in
            points.allSatisfy { hypot($0.x - p.x, $0.y - p.y) >= (chipSize + MascotWheelLayout.powerSize) / 2 + 6 }
        }
        // Inside the d's bowl the mascot fills the middle: the hide button goes outside it,
        // at the foot of the stem.
        let foot = points.max { abs($0.x) < abs($1.x) }?.x ?? 96
        let candidates = hidePowerInside
            ? [CGPoint(x: foot + 44, y: 56), CGPoint(x: -(foot + 44), y: 56), CGPoint(x: 0, y: 150)]
            : [power, CGPoint(x: 64, y: 32), CGPoint(x: -64, y: 32)]
        let chosen = candidates.first(where: clear) ?? candidates[0]
        let reach = points.map { max(abs($0.x), abs($0.y)) + chipSize / 2 + 10 }
            + [max(abs(chosen.x), abs(chosen.y)) + MascotWheelLayout.powerSize / 2 + 10]
        return MascotWheelLayout(chipOffsets: points, powerOffset: chosen,
                                 canvasSize: max(MascotWheelLayout.minimumCanvas, (2 * (reach.max() ?? 0)).rounded(.up)),
                                 isFullRing: false, needsClamp: needsClamp)
    }
}

/// A glass panel at the mascot: the grid card beside it, or the Dock bar under it (over it
/// near the bottom of the screen). Offsets are from the mascot's centre in view points.
struct MascotPanelLayout: Equatable {
    /// Centre of the panel.
    var offset: CGPoint
    var size: CGSize
    var columns: Int
    /// The grid sits right of the mascot; the Dock bar sits under it.
    var opensRight: Bool
    var below: Bool
    var canvasSize: CGFloat
    var needsClamp: Bool

    static let gridCell = CGSize(width: 76, height: 70)
    static let gridPadding: CGFloat = 10
    static let dockIcon: CGFloat = 40
    static let dockSpacing: CGFloat = 6
    static let dockPadding: CGFloat = 9
    /// Gap from the mascot's centre to the panel's near edge.
    static let inset: CGFloat = 58

    /// `count` tools plus the hide button, four to a row.
    static func grid(count: Int, center: CGPoint, screen: CGRect?) -> MascotPanelLayout {
        let columns = 4
        let rows = Int((CGFloat(count + 1) / CGFloat(columns)).rounded(.up))
        let size = CGSize(width: CGFloat(columns) * gridCell.width + 2 * gridPadding,
                          height: CGFloat(rows) * gridCell.height + 2 * gridPadding)
        let area = screen?.insetBy(dx: 8, dy: 8)
        var opensRight = true, needsClamp = false
        if let area {
            let rightFits = center.x + inset + size.width <= area.maxX
            let leftFits = center.x - inset - size.width >= area.minX
            if !rightFits && leftFits { opensRight = false }
            if !rightFits && !leftFits { needsClamp = true }
        }
        var y: CGFloat = 0
        if let area {
            let top = center.y + size.height / 2, bottom = center.y - size.height / 2
            if top > area.maxY { y = top - area.maxY } else if bottom < area.minY { y = bottom - area.minY }
        }
        let x = (opensRight ? 1 : -1) * (inset + size.width / 2)
        return finish(CGPoint(x: x, y: y), size: size, columns: columns, opensRight: opensRight, below: false, needsClamp: needsClamp)
    }

    /// `count` tools plus the hide button in one row.
    static func dock(count: Int, center: CGPoint, screen: CGRect?) -> MascotPanelLayout {
        let n = CGFloat(count + 1)
        let size = CGSize(width: n * dockIcon + (n - 1) * dockSpacing + 2 * dockPadding + 8,
                          height: dockIcon + 2 * dockPadding)
        let area = screen?.insetBy(dx: 8, dy: 8)
        var below = true, needsClamp = false
        let gap: CGFloat = 62
        var x: CGFloat = 0
        if let area {
            // Room for the hover label over the icons when the bar is under the mascot.
            if center.y - gap - size.height < area.minY { below = false }
            if size.width > area.width { needsClamp = true }
            let left = center.x - size.width / 2, right = center.x + size.width / 2
            if left < area.minX { x = area.minX - left } else if right > area.maxX { x = area.maxX - right }
        }
        let y = (below ? 1 : -1) * (gap + size.height / 2)
        return finish(CGPoint(x: x, y: y), size: size, columns: count + 1, opensRight: true, below: below, needsClamp: needsClamp)
    }

    private static func finish(_ offset: CGPoint, size: CGSize, columns: Int, opensRight: Bool, below: Bool, needsClamp: Bool) -> MascotPanelLayout {
        let reach = max(abs(offset.x) + size.width / 2, abs(offset.y) + size.height / 2) + 40
        return MascotPanelLayout(offset: offset, size: size, columns: columns, opensRight: opensRight, below: below,
                                 canvasSize: max(360, (2 * reach).rounded(.up)), needsClamp: needsClamp)
    }
}

/// One glass card beside the mascot: a heading per group, one row per tool, and the last
/// group (settings) with the hide-mascot button in a footer. Right of the mascot unless that
/// runs off screen; centred on it vertically, slid up or down to stay on screen.
///
/// Offsets are from the mascot's centre in view points (y grows downward). The mascot's
/// centre and the screen area are in AppKit screen points (y grows upward).
struct MascotCardLayout: Equatable {
    /// Centre of the card.
    var offset: CGPoint
    var size: CGSize
    var opensRight: Bool
    var canvasSize: CGFloat
    var needsClamp: Bool

    static let width: CGFloat = 232
    static let padding: CGFloat = 6
    static let headerHeight: CGFloat = 24
    static let rowHeight: CGFloat = 30
    static let footerHeight: CGFloat = 40
    /// Gap between the mascot's centre and the card's near edge.
    static let inset: CGFloat = 58

    static func height(groups: [Int]) -> CGFloat {
        let listed = groups.dropLast()
        return 2 * padding + CGFloat(listed.count) * headerHeight + CGFloat(listed.reduce(0, +)) * rowHeight + footerHeight
    }

    static func make(groups: [Int], center: CGPoint, screen: CGRect?) -> MascotCardLayout {
        let size = CGSize(width: width, height: height(groups: groups))
        let area = screen?.insetBy(dx: 8, dy: 8)
        var needsClamp = false
        var opensRight = true
        if let area {
            let rightFits = center.x + inset + size.width <= area.maxX
            let leftFits = center.x - inset - size.width >= area.minX
            if !rightFits && leftFits { opensRight = false }
            if !rightFits && !leftFits { needsClamp = true }
        }
        var y: CGFloat = 0 // view y of the card's centre
        if let area {
            if size.height > area.height {
                needsClamp = true
            } else {
                let top = center.y + size.height / 2, bottom = center.y - size.height / 2
                if top > area.maxY { y = top - area.maxY } else if bottom < area.minY { y = bottom - area.minY }
            }
        }
        let x = (opensRight ? 1 : -1) * (inset + size.width / 2)
        let reach = max(abs(x) + size.width / 2, abs(y) + size.height / 2) + 16
        return MascotCardLayout(offset: CGPoint(x: x, y: y), size: size, opensRight: opensRight,
                                canvasSize: max(360, (2 * reach).rounded(.up)), needsClamp: needsClamp)
    }
}

/// Rounded icons rising from the mascot along a curve that leans further out the higher it
/// goes, like a Dock stack opened as a fan, each with its name in a small glass label on the
/// outer side. Up when there is room, else down; right unless that runs off screen.
struct MascotFanLayout: Equatable {
    /// One icon centre per item, the first nearest the mascot.
    var iconOffsets: [CGPoint]
    /// True when the labels sit right of their icons.
    var opensRight: Bool
    var powerOffset: CGPoint
    var canvasSize: CGFloat
    var needsClamp: Bool

    static let iconSize: CGFloat = 34
    static let labelWidth: CGFloat = 124
    static let labelGap: CGFloat = 8
    static let pitch: CGFloat = 41
    static let minPitch: CGFloat = 38
    /// The first icon sits at the mascot's shoulder; the curve then leans this far out.
    static let start: CGFloat = 8
    static let baseX: CGFloat = 64
    static let lean: CGFloat = 58
    static let powerSize: CGFloat = 26

    static func make(count: Int, center: CGPoint, screen: CGRect?) -> MascotFanLayout {
        let area = screen?.insetBy(dx: 8, dy: 8)
        let n = max(count, 1)
        let half = iconSize / 2
        var pitch = Self.pitch
        var needsClamp = false

        // Up (screen y grows upward) if it fits, else down, else up with tighter spacing.
        func span(_ p: CGFloat) -> CGFloat { start + CGFloat(n - 1) * p + half }
        var up = true
        if let area {
            let roomUp = area.maxY - center.y, roomDown = center.y - area.minY
            if span(pitch) <= roomUp { up = true }
            else if span(pitch) <= roomDown { up = false }
            else {
                up = roomUp >= roomDown
                let room = max(roomUp, roomDown)
                pitch = ((room - start - half - 1) / CGFloat(max(n - 1, 1))).rounded(.down)
                if pitch < minPitch { pitch = minPitch; needsClamp = true }
            }
        }

        let reach = baseX + lean + half + labelGap + labelWidth
        var opensRight = true
        if let area {
            let rightFits = center.x + reach <= area.maxX
            let leftFits = center.x - reach >= area.minX
            if !rightFits && leftFits { opensRight = false }
            if !rightFits && !leftFits { needsClamp = true }
        }
        let side: CGFloat = opensRight ? 1 : -1
        let dir: CGFloat = up ? -1 : 1
        let icons = (0..<count).map { i -> CGPoint in
            let t = n > 1 ? CGFloat(i) / CGFloat(n - 1) : 0
            return CGPoint(x: side * (baseX + lean * t * t), y: dir * (start + CGFloat(i) * pitch))
        }

        // The hide button sits on the far side from the fan.
        let power = CGPoint(x: -side * 64, y: up ? 32 : -24)
        let extent = icons.map { max(abs($0.x) + half + labelGap + labelWidth, abs($0.y) + half) + 12 }
            + [max(abs(power.x), abs(power.y)) + powerSize / 2 + 12]
        return MascotFanLayout(iconOffsets: icons, opensRight: opensRight, powerOffset: power,
                               canvasSize: max(360, (2 * (extent.max() ?? 0)).rounded(.up)), needsClamp: needsClamp)
    }
}

extension MascotMenuGeometry {
    /// Whether a point, given as an offset from the mascot's centre in view points (y grows
    /// downward), lies on the open menu or the mascot. Clicks elsewhere close the menu, so
    /// this must cover every style's items: a ring-sized circle alone dropped clicks on the
    /// card, grid, Dock bar, fan and the letter d's far chips before their buttons fired.
    func contains(_ p: CGPoint) -> Bool {
        if hypot(p.x, p.y) <= 80 { return true }
        func near(_ q: CGPoint, _ reach: CGFloat) -> Bool { hypot(p.x - q.x, p.y - q.y) <= reach }
        func inside(center: CGPoint, size: CGSize, pad: CGFloat) -> Bool {
            abs(p.x - center.x) <= size.width / 2 + pad && abs(p.y - center.y) <= size.height / 2 + pad
        }
        switch style {
        case .ring:
            if hypot(p.x, p.y) <= MascotOutsideClickPolicy.activeRadius { return true }
            fallthrough
        case .letterD, .halfMoon:
            guard let chips else { return false }
            let reach = MascotWheelLayout.chipSize / 2 + 12
            return chips.chipOffsets.contains { near($0, reach) }
                || near(chips.powerOffset, MascotWheelLayout.powerSize / 2 + 12)
                // The hovered chip's name shows over the mascot's head.
                || inside(center: CGPoint(x: 0, y: -100), size: CGSize(width: 220, height: 50), pad: 0)
        case .card:
            guard let card else { return false }
            return inside(center: card.offset, size: card.size, pad: 10)
        case .grid:
            guard let panel else { return false }
            return inside(center: panel.offset, size: panel.size, pad: 10)
        case .dock:
            guard let panel else { return false }
            // Room above the bar for the hovered icon's magnified size and name.
            return inside(center: CGPoint(x: panel.offset.x, y: panel.offset.y - 18),
                          size: CGSize(width: panel.size.width, height: panel.size.height + 36), pad: 10)
        case .fan:
            guard let fan else { return false }
            let side: CGFloat = fan.opensRight ? 1 : -1
            let half = MascotFanLayout.iconSize / 2
            let span = MascotFanLayout.iconSize + MascotFanLayout.labelGap + MascotFanLayout.labelWidth
            return fan.iconOffsets.contains { icon in
                let center = CGPoint(x: icon.x + side * (span / 2 - half), y: icon.y)
                return inside(center: center, size: CGSize(width: span, height: MascotFanLayout.iconSize), pad: 8)
            } || near(fan.powerOffset, MascotWheelLayout.powerSize / 2 + 12)
        }
    }
}
