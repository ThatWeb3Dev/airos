import Foundation
import CoreGraphics

struct InkColor: Codable, Hashable {
    var r: Double, g: Double, b: Double
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    static let palette: [(name: String, color: InkColor)] = [
        ("Cyan", .init(r: 0.18, g: 0.90, b: 1.0)), ("White", .init(r: 1, g: 1, b: 1)),
        ("Lime", .init(r: 0.55, g: 1.0, b: 0.35)), ("Yellow", .init(r: 1.0, g: 0.86, b: 0.25)),
        ("Orange", .init(r: 1.0, g: 0.52, b: 0.2)), ("Pink", .init(r: 1.0, g: 0.35, b: 0.62)),
        ("Violet", .init(r: 0.66, g: 0.5, b: 1.0)), ("Black", .init(r: 0.07, g: 0.08, b: 0.1)),
    ]
}

enum InkTool: String, Codable, CaseIterable, Identifiable {
    case pen, highlighter
    var id: String { rawValue }
    var title: String { self == .pen ? "Pen" : "Highlighter" }
}

struct Stroke: Codable, Hashable, Identifiable {
    var id = UUID()
    var points: [CGPoint]
    var color: InkColor
    var width: CGFloat
    var tool = InkTool.pen
    /// Corrected shapes have straight edges and keep their corners.
    var isShape = false

    /// Smooth path through the points: quadratic curves between midpoints.
    var path: CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y)); return path }
        if isShape || points.count == 2 { points.dropFirst().forEach { path.addLine(to: $0) }; return path }
        for i in 1..<(points.count - 1) { path.addQuadCurve(to: points[i].lerp(to: points[i + 1], 0.5), control: points[i]) }
        path.addLine(to: points.last!)
        return path
    }
    func isNear(_ p: CGPoint, radius: CGFloat) -> Bool {
        if points.count == 1 { return points[0].distance(to: p) < radius }
        return zip(points, points.dropFirst()).contains { a, b in
            let ab = b - a, l2 = ab.x * ab.x + ab.y * ab.y
            let t = l2 == 0 ? 0 : clamp(((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / l2, 0, 1)
            return (a + ab * t).distance(to: p) < radius + width / 2
        }
    }
}

/// The drawing, with undo and redo. Points are in screen points, origin at the top left.
struct InkDocument {
    private(set) var strokes: [Stroke] = []
    private var past: [[Stroke]] = [], future: [[Stroke]] = []
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var isEmpty: Bool { strokes.isEmpty }

    private mutating func commit(_ new: [Stroke]) {
        guard new != strokes else { return }
        past.append(strokes); if past.count > 100 { past.removeFirst() }
        future = []; strokes = new
    }
    mutating func add(_ s: Stroke) { commit(strokes + [s]) }
    mutating func erase(at p: CGPoint, radius: CGFloat) { commit(strokes.filter { !$0.isNear(p, radius: radius) }) }
    mutating func clear() { commit([]) }
    mutating func undo() { if let p = past.popLast() { future.append(strokes); strokes = p } }
    mutating func redo() { if let f = future.popLast() { past.append(strokes); strokes = f } }
}

/// Recognises a stroke that was meant as a line, arrow, ellipse, triangle or rectangle and returns a clean version.
enum ShapeCorrector {
    enum Kind: String { case line, arrow, circle, ellipse, triangle, rectangle }

    static func correct(_ raw: [CGPoint], minimumSize: CGFloat) -> (kind: Kind, points: [CGPoint])? {
        guard raw.count >= 6 else { return nil }
        let pts = resample(raw, 72)
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        let diagonal = hypot(box.width, box.height)
        guard diagonal >= minimumSize else { return nil }

        let a = pts.first!, b = pts.last!
        if a.distance(to: b) > 0.3 * diagonal {
            if deviation(pts, a, b) < 0.055 * a.distance(to: b), a.distance(to: b) > 0.9 * diagonal { return (.line, straighten(a, b)) }
            return arrow(pts, diagonal)
        }

        // Closed shapes. An ellipse keeps a constant radius once its box is scaled to a square.
        guard box.width > 0.15 * diagonal, box.height > 0.15 * diagonal else { return nil }
        let c = CGPoint(x: box.midX, y: box.midY)
        let radii = pts.map { hypot(($0.x - c.x) / (box.width / 2), ($0.y - c.y) / (box.height / 2)) }
        let ellipseError = radii.map { abs($0 - 1) }.reduce(0, +) / CGFloat(radii.count)
        let corners = self.corners(pts, tolerance: 0.075 * diagonal)
        if ellipseError < 0.085 {
            var w = box.width, h = box.height
            let round = w / h > 0.8 && w / h < 1.25
            if round { w = (w + h) / 2; h = w }
            let ring = (0...64).map { i -> CGPoint in
                let t = CGFloat(i) / 64 * 2 * .pi
                return CGPoint(x: c.x + cos(t) * w / 2, y: c.y + sin(t) * h / 2)
            }
            return (round ? .circle : .ellipse, ring)
        }
        if corners.count == 3 { return (.triangle, corners + [corners[0]]) }
        if corners.count == 4 {
            let angles = (0..<4).map { i in angleBetween(corners[(i + 3) % 4] - corners[i], corners[(i + 1) % 4] - corners[i]) * 180 / .pi }
            guard angles.allSatisfy({ abs($0 - 90) < 24 }) else { return nil }
            let tilt = (0..<4).map { i -> CGFloat in
                let e = corners[(i + 1) % 4] - corners[i]
                return min(abs(atan2(e.y, e.x)), abs(abs(atan2(e.y, e.x)) - .pi / 2), abs(abs(atan2(e.y, e.x)) - .pi))
            }.max()!
            if tilt < 14 * .pi / 180 {
                let r = box
                return (.rectangle, [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY)])
            }
            return (.rectangle, corners + [corners[0]])
        }
        return nil
    }

    /// Lines within 5 degrees of horizontal or vertical become exactly horizontal or vertical.
    private static func straighten(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
        let angle = abs(atan2(b.y - a.y, b.x - a.x)) * 180 / .pi
        if angle < 5 || angle > 175 { let y = (a.y + b.y) / 2; return [CGPoint(x: a.x, y: y), CGPoint(x: b.x, y: y)] }
        if abs(angle - 90) < 5 { let x = (a.x + b.x) / 2; return [CGPoint(x: x, y: a.y), CGPoint(x: x, y: b.y)] }
        return [a, b]
    }

    /// A straight shaft whose end doubles back into a head, drawn without lifting.
    private static func arrow(_ pts: [CGPoint], _ diagonal: CGFloat) -> (Kind, [CGPoint])? {
        let start = pts[0]
        let far = pts.map { $0.distance(to: start) }.max()!
        let k = pts.firstIndex { $0.distance(to: start) > 0.985 * far }!
        guard k > 20, k < pts.count - 6 else { return nil }
        let tip = pts[k], shaft = tip.distance(to: start), head = Array(pts[k...])
        let headLength = zip(head, head.dropFirst()).map { $0.distance(to: $1) }.reduce(0, +)
        guard deviation(Array(pts[0...k]), start, tip) < 0.07 * shaft, headLength > 0.15 * shaft, headLength < 1.4 * shaft,
              head.allSatisfy({ $0.distance(to: tip) < 0.5 * shaft }) else { return nil }
        let line = straighten(start, tip), from = line[0], to = line[1]
        let back = (from - to) * (1 / from.distance(to: to)) * clamp(headLength * 0.35, shaft * 0.12, shaft * 0.3)
        let l = to + back.rotated(by: 0.5), r = to + back.rotated(by: -0.5)
        return (.arrow, [from, to, l, to, r])
    }

    static func deviation(_ pts: [CGPoint], _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let d = b - a, l = max(d.length, 0.001)
        return pts.map { abs(d.x * ($0.y - a.y) - d.y * ($0.x - a.x)) / l }.max() ?? 0
    }

    static func resample(_ pts: [CGPoint], _ n: Int) -> [CGPoint] {
        let total = zip(pts, pts.dropFirst()).map { $0.distance(to: $1) }.reduce(0, +)
        guard total > 0 else { return pts }
        let step = total / CGFloat(n - 1)
        var out = [pts[0]], need = step
        for (a, b) in zip(pts, pts.dropFirst()) {
            var from = a, left = a.distance(to: b)
            while left >= need && left > 0 && out.count < n {
                from = from.lerp(to: b, need / left); out.append(from)
                left = from.distance(to: b); need = step
            }
            need -= left
        }
        while out.count < n { out.append(pts.last!) }
        return out
    }

    /// Corners of a closed curve: Douglas-Peucker, then points where the outline barely bends are dropped.
    static func corners(_ pts: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
        // Start at the point furthest from the middle, which is always a corner in a polygon.
        let c = pts.reduce(.zero, +) * (1 / CGFloat(pts.count))
        let s = pts.indices.max { pts[$0].distance(to: c) < pts[$1].distance(to: c) }!
        let ring = Array(pts[s...]) + Array(pts[..<s]) + [pts[s]]
        func simplify(_ p: ArraySlice<CGPoint>) -> [CGPoint] {
            guard p.count > 2 else { return Array(p) }
            let a = p.first!, b = p.last!
            func off(_ q: CGPoint) -> CGFloat {
                let d = b - a
                return d.length < 0.001 ? q.distance(to: a) : abs(d.x * (q.y - a.y) - d.y * (q.x - a.x)) / d.length
            }
            let i = p.indices.max { off(p[$0]) < off(p[$1]) }!
            guard off(p[i]) > tolerance else { return [a, b] }
            return simplify(p[p.startIndex...i]).dropLast() + simplify(p[i...])
        }
        var out = Array(simplify(ring[...]).dropLast())
        var changed = true
        while changed && out.count > 3 {
            changed = false
            for i in out.indices {
                let prev = out[(i + out.count - 1) % out.count], next = out[(i + 1) % out.count]
                if angleBetween(prev - out[i], next - out[i]) > 150 * .pi / 180 || out[i].distance(to: next) < tolerance {
                    out.remove(at: i); changed = true; break
                }
            }
        }
        return out
    }
}
