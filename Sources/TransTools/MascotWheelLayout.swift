import CoreGraphics

/// Where the mascot's tool chips go around it.
///
/// In open space the chips form one full ring, evenly spaced. When the mascot sits near a
/// screen edge or corner, the chips fan out in evenly spaced arcs facing into the screen,
/// inner arc first, so the mascot never has to move for the wheel to fit. Groups are told
/// apart by colour only, so the spacing stays even all the way round.
///
/// Offsets are from the mascot's centre in view points (y grows downward). The mascot's
/// centre and the screen area are in AppKit screen points (y grows upward).
struct MascotWheelLayout: Equatable {
    /// One chip centre per item, in item order.
    var chipOffsets: [CGPoint]
    /// The small hide-mascot button, kept out of the ring so it is not hit by accident.
    var powerOffset: CGPoint
    /// Side of the square canvas, centred on the mascot, that holds every chip.
    var canvasSize: CGFloat
    /// True when every chip fits in one full ring.
    var isFullRing: Bool
    /// True when nothing fitted on screen: the window should be pushed back onto it.
    var needsClamp: Bool

    static let chipSize: CGFloat = 42
    static let powerSize: CGFloat = 26
    static let ringRadius: CGFloat = 108
    /// Smallest centre-to-centre distance of neighbouring chips on an arc.
    static let pitch: CGFloat = 50
    /// Widest one, about the spacing of the full ring, so a short arc does not spread thin.
    static let maxPitch: CGFloat = 60
    static let arcRadii: [CGFloat] = [100, 152, 204, 256]
    static let minimumCanvas: CGFloat = 360

    /// Under the mascot first, else beside its feet, else beside its head.
    static let powerCandidates: [CGPoint] = [
        CGPoint(x: 0, y: 66), CGPoint(x: 64, y: 32), CGPoint(x: -64, y: 32),
        CGPoint(x: 64, y: -24), CGPoint(x: -64, y: -24),
    ]

    /// - Parameters:
    ///   - groups: item counts of each group, in order (only their total sets the layout).
    ///   - center: the mascot's centre on screen.
    ///   - screen: the usable screen area, or nil to always use the full ring.
    static func make(groups: [Int], center: CGPoint, screen: CGRect?) -> MascotWheelLayout {
        let count = groups.reduce(0, +)
        let area = screen?.insetBy(dx: 8, dy: 8)

        func onScreen(_ p: CGPoint, half: CGFloat) -> Bool {
            guard let area else { return true }
            let x = center.x + p.x, y = center.y - p.y
            return x - half >= area.minX && x + half <= area.maxX && y - half >= area.minY && y + half <= area.maxY
        }

        let power = powerCandidates.first { onScreen($0, half: powerSize / 2) } ?? powerCandidates[0]
        func fits(_ p: CGPoint) -> Bool {
            onScreen(p, half: chipSize / 2) && distance(p, power) >= (chipSize + powerSize) / 2 + 6
        }

        // Full ring, evenly spaced, the first item at the top and the rest clockwise.
        let ring = (0..<count).map { point(-.pi / 2 + CGFloat($0) * 2 * .pi / CGFloat(max(count, 1)), ringRadius) }
        if ring.allSatisfy(fits) {
            return MascotWheelLayout(chipOffsets: ring, powerOffset: power, canvasSize: canvas(ring, power),
                                     isFullRing: true, needsClamp: false)
        }

        // Arcs facing into the screen: the middle of the widest open run of directions.
        guard let facing = arcRadii.lazy.compactMap({ r in widestOpenDirection(radius: r, fits: fits) }).first else {
            return MascotWheelLayout(chipOffsets: ring, powerOffset: powerCandidates[0], canvasSize: minimumCanvas,
                                     isFullRing: true, needsClamp: true)
        }
        /// How many chips fit on the open part of an arc.
        func capacity(_ r: CGFloat, _ interval: (CGFloat, CGFloat)) -> Int {
            Int(((interval.1 - interval.0) * r / pitch).rounded(.down)) + 1
        }
        /// `n` chips at one even spacing, centred on `facing` as far as the open part allows.
        func arc(_ n: Int, radius r: CGFloat, within interval: (CGFloat, CGFloat)) -> [CGPoint] {
            guard n > 1 else { return [point(facing, r)] }
            let step = min((interval.1 - interval.0) / CGFloat(n - 1), maxPitch / r)
            let width = step * CGFloat(n - 1)
            let start = min(max(facing - width / 2, interval.0), interval.1 - width)
            return (0..<n).map { point(start + CGFloat($0) * step, r) }
        }

        // One fan when it fits: the smallest radius that holds every chip.
        for r in stride(from: arcRadii[0], through: 200, by: 4) {
            guard let interval = openInterval(around: facing, radius: r, fits: fits),
                  capacity(r, interval) >= count else { continue }
            let chips = arc(count, radius: r, within: interval)
            return MascotWheelLayout(chipOffsets: chips, powerOffset: power, canvasSize: canvas(chips, power),
                                     isFullRing: false, needsClamp: false)
        }

        // Otherwise two arcs that split where a group ends, as close to half each as fits,
        // so every colour stays together on one evenly spaced arc.
        var groupEnds: [Int] = []
        var running = 0
        for size in groups.dropLast() { running += size; groupEnds.append(running) }
        let half = CGFloat(count) / 2
        for split in groupEnds.sorted(by: { abs(CGFloat($0) - half) < abs(CGFloat($1) - half) }) {
            for inner in stride(from: arcRadii[0], through: 176, by: 4) {
                let outer = inner + 52
                guard let innerOpen = openInterval(around: facing, radius: inner, fits: fits),
                      let outerOpen = openInterval(around: facing, radius: outer, fits: fits),
                      capacity(inner, innerOpen) >= split,
                      capacity(outer, outerOpen) >= count - split else { continue }
                let chips = arc(split, radius: inner, within: innerOpen) + arc(count - split, radius: outer, within: outerOpen)
                return MascotWheelLayout(chipOffsets: chips, powerOffset: power, canvasSize: canvas(chips, power),
                                         isFullRing: false, needsClamp: false)
            }
        }

        // Last resort: nested arcs, inner first, each filled before the next starts.
        var chips: [CGPoint] = []
        for r in arcRadii where chips.count < count {
            guard let interval = openInterval(around: facing, radius: r, fits: fits) else { continue }
            let n = min(capacity(r, interval), count - chips.count)
            chips += arc(n, radius: r, within: interval)
        }
        guard chips.count == count else {
            return MascotWheelLayout(chipOffsets: ring, powerOffset: powerCandidates[0], canvasSize: minimumCanvas,
                                     isFullRing: true, needsClamp: true)
        }
        return MascotWheelLayout(chipOffsets: chips, powerOffset: power, canvasSize: canvas(chips, power),
                                 isFullRing: false, needsClamp: false)
    }

    // MARK: - Geometry

    private static let sampleStep = CGFloat.pi / 90 // 2°

    private static func point(_ theta: CGFloat, _ r: CGFloat) -> CGPoint {
        CGPoint(x: cos(theta) * r, y: sin(theta) * r)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    /// The middle angle of the longest run of directions where a chip fits at `radius`.
    private static func widestOpenDirection(radius: CGFloat, fits: (CGPoint) -> Bool) -> CGFloat? {
        let samples = Int((2 * .pi / sampleStep).rounded())
        let open = (0..<samples).map { fits(point(CGFloat($0) * sampleStep, radius)) }
        guard open.contains(true) else { return nil }
        guard open.contains(false) else { return -.pi / 2 }
        // Start just after a closed sample so a run never wraps past the end.
        let origin = open.firstIndex(of: false)!
        var best = (start: 0, length: 0)
        var runStart = -1
        for k in 1...samples {
            let index = (origin + k) % samples
            if open[index] {
                if runStart < 0 { runStart = origin + k }
                let length = origin + k - runStart + 1
                if length > best.length { best = (runStart, length) }
            } else {
                runStart = -1
            }
        }
        return CGFloat(best.start) * sampleStep + CGFloat(best.length - 1) * sampleStep / 2
    }

    /// The open angles at `radius` reached from `facing` without crossing a closed one.
    private static func openInterval(around facing: CGFloat, radius: CGFloat, fits: (CGPoint) -> Bool) -> (CGFloat, CGFloat)? {
        guard fits(point(facing, radius)) else { return nil }
        let fine = sampleStep / 2
        var lo = facing, hi = facing
        while facing - lo < .pi, fits(point(lo - fine, radius)) { lo -= fine }
        while hi - facing < .pi, fits(point(hi + fine, radius)) { hi += fine }
        return (lo, hi)
    }

    private static func canvas(_ chips: [CGPoint], _ power: CGPoint) -> CGFloat {
        let reach = chips.map { max(abs($0.x), abs($0.y)) + chipSize / 2 + 10 }
            + [max(abs(power.x), abs(power.y)) + powerSize / 2 + 10]
        return max(minimumCanvas, (2 * (reach.max() ?? 0)).rounded(.up))
    }
}
