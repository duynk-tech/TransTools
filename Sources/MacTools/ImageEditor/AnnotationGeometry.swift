import AppKit
import CoreGraphics

/// A draggable handle on a selected annotation.
enum AnnotationHandle: Hashable {
    case start, end
    /// Corners and edges of the bounding box, clockwise from top-left: 0 top-left, 1 top,
    /// 2 top-right, 3 right, 4 bottom-right, 5 bottom, 6 bottom-left, 7 left.
    case box(Int)
}

extension AnnotationElement {
    /// Area the object covers, in image points (used for selection and marquee).
    var bounds: CGRect {
        switch tool {
        case .arrow, .line:
            let pad = max(lineWidth, 6)
            return box.insetBy(dx: -pad, dy: -pad)
        case .rectangle, .oval, .mosaic, .blur, .spotlight, .magnifier:
            return box
        case .stepCounter:
            let r = stepRadius
            return CGRect(x: startPoint.x - r, y: startPoint.y - r, width: r * 2, height: r * 2)
        case .text:
            return AnnotationRenderer.textLayout(self).background
        case .pen, .highlighter:
            guard let first = points.first else { return box }
            var rect = CGRect(origin: first, size: .zero)
            for point in points.dropFirst() { rect = rect.union(CGRect(origin: point, size: .zero)) }
            let pad = (tool == .highlighter ? lineWidth * 1.4 : lineWidth / 2) + 2
            return rect.insetBy(dx: -pad, dy: -pad)
        }
    }

    /// Whether a click at `point` (image points) lands on the object.
    func hitTest(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        let reach = tolerance + lineWidth / 2
        switch tool {
        case .arrow, .line:
            return Self.distance(point, toSegment: startPoint, endPoint) <= reach
        case .rectangle, .oval:
            let rect = box
            if filled { return rect.insetBy(dx: -reach, dy: -reach).contains(point) }
            if tool == .rectangle {
                return rect.insetBy(dx: -reach, dy: -reach).contains(point) && !rect.insetBy(dx: reach, dy: reach).contains(point)
            }
            guard rect.width > 0, rect.height > 0 else { return false }
            // Normalised distance from the ellipse outline.
            let nx = (point.x - rect.midX) / (rect.width / 2)
            let ny = (point.y - rect.midY) / (rect.height / 2)
            let radial = sqrt(nx * nx + ny * ny)
            return abs(radial - 1) * min(rect.width, rect.height) / 2 <= reach
        case .pen, .highlighter:
            let width = tool == .highlighter ? reach + lineWidth : reach
            return zip(points, points.dropFirst()).contains { Self.distance(point, toSegment: $0, $1) <= width }
        case .mosaic, .blur, .spotlight, .magnifier, .stepCounter, .text:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    /// Handles shown when this is the only selected object (image points).
    var handles: [(handle: AnnotationHandle, point: CGPoint)] {
        switch tool {
        case .arrow, .line:
            return [(.start, startPoint), (.end, endPoint)]
        case .stepCounter, .text:
            return []
        case .rectangle, .oval, .mosaic, .blur, .spotlight, .magnifier, .pen, .highlighter:
            let r = tool.isFreehand ? bounds : box
            let points = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                          CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY),
                          CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
            return points.enumerated().map { (.box($0.offset), $0.element) }
        }
    }

    func translated(by delta: CGVector) -> AnnotationElement {
        var copy = self
        copy.startPoint = CGPoint(x: startPoint.x + delta.dx, y: startPoint.y + delta.dy)
        copy.endPoint = CGPoint(x: endPoint.x + delta.dx, y: endPoint.y + delta.dy)
        copy.points = points.map { CGPoint(x: $0.x + delta.dx, y: $0.y + delta.dy) }
        return copy
    }

    /// The object with `handle` dragged to `point`. Always derived from the shape at drag start
    /// so rounding never accumulates.
    func resized(_ handle: AnnotationHandle, to point: CGPoint, constrain: Bool = false) -> AnnotationElement {
        var copy = self
        switch handle {
        case .start:
            copy.startPoint = constrain ? Self.snapped(point, from: endPoint) : point
        case .end:
            copy.endPoint = constrain ? Self.snapped(point, from: startPoint) : point
        case .box(let index):
            let old = tool.isFreehand ? bounds : box
            var minX = old.minX, minY = old.minY, maxX = old.maxX, maxY = old.maxY
            if [0, 6, 7].contains(index) { minX = point.x }
            if [2, 3, 4].contains(index) { maxX = point.x }
            if [0, 1, 2].contains(index) { minY = point.y }
            if [4, 5, 6].contains(index) { maxY = point.y }
            var rect = CGRect(x: min(minX, maxX), y: min(minY, maxY), width: abs(maxX - minX), height: abs(maxY - minY))
            if constrain, index % 2 == 0 {
                let side = max(rect.width, rect.height)
                rect.size = CGSize(width: side, height: side)
                if [0, 6].contains(index) { rect.origin.x = maxX - side }
                if [0, 2].contains(index) { rect.origin.y = maxY - side }
            }
            if tool.isFreehand {
                let sx = old.width > 0 ? rect.width / old.width : 1
                let sy = old.height > 0 ? rect.height / old.height : 1
                copy.points = points.map { CGPoint(x: rect.minX + ($0.x - old.minX) * sx, y: rect.minY + ($0.y - old.minY) * sy) }
                copy.startPoint = copy.points.first ?? rect.origin
                copy.endPoint = copy.points.last ?? rect.origin
            } else {
                copy.startPoint = rect.origin
                copy.endPoint = CGPoint(x: rect.maxX, y: rect.maxY)
            }
        }
        return copy
    }

    /// `point` moved onto the nearest 45° direction from `origin` (Shift while drawing lines).
    static func snapped(_ point: CGPoint, from origin: CGPoint) -> CGPoint {
        let dx = point.x - origin.x, dy = point.y - origin.y
        let length = hypot(dx, dy)
        let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
        return CGPoint(x: origin.x + cos(angle) * length, y: origin.y + sin(angle) * length)
    }

    /// `point` adjusted so the box from `origin` is square (Shift while drawing boxes).
    static func squared(_ point: CGPoint, from origin: CGPoint) -> CGPoint {
        let dx = point.x - origin.x, dy = point.y - origin.y
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: origin.x + (dx < 0 ? -side : side), y: origin.y + (dy < 0 ? -side : side))
    }

    static func distance(_ p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

extension Array where Element == AnnotationElement {
    /// Topmost object under `point` (later objects draw above earlier ones).
    func topmost(at point: CGPoint, tolerance: CGFloat) -> AnnotationElement? {
        last { $0.hitTest(point, tolerance: tolerance) }
    }

    /// Step badges numbered 1, 2, 3… in their current order, so deleting one closes the gap.
    func renumberedSteps() -> [AnnotationElement] {
        let order = filter { $0.tool == .stepCounter }.sorted { $0.stepNumber < $1.stepNumber }.map(\.id)
        return map { item in
            guard let index = order.firstIndex(of: item.id) else { return item }
            var copy = item
            copy.stepNumber = index + 1
            return copy
        }
    }

    var nextStepNumber: Int { (filter { $0.tool == .stepCounter }.map(\.stepNumber).max() ?? 0) + 1 }
}

typealias AnnotationHistory = EditHistory<[AnnotationElement]>

/// Undo history as whole snapshots: small (a screenshot has tens of objects) and impossible
/// to get out of step with the edits.
struct EditHistory<State: Equatable> {
    private(set) var past: [State] = []
    private(set) var future: [State] = []
    /// Consecutive edits with the same key (a slider drag, nudges) undo as one step.
    private var lastKey: String?
    private var lastTime = Date.distantPast

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func record(_ state: State, coalescing key: String? = nil, now: Date = Date()) {
        defer { lastKey = key; lastTime = now }
        if let key, key == lastKey, now.timeIntervalSince(lastTime) < 1.0 { return }
        past.append(state)
        if past.count > 200 { past.removeFirst() }
        future.removeAll()
    }

    mutating func undo(from current: State) -> State? {
        guard let previous = past.popLast() else { return nil }
        future.append(current)
        lastKey = nil
        return previous
    }

    mutating func redo(from current: State) -> State? {
        guard let next = future.popLast() else { return nil }
        past.append(current)
        lastKey = nil
        return next
    }
}
