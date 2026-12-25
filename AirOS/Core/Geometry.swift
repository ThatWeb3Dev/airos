import Foundation
import CoreGraphics

// Every hand coordinate in AirOS uses the same space: the camera picture mirrored like a
// mirror, origin at the top left, and both axes measured in picture heights. So y runs 0...1
// and x runs 0...aspect, and distances are the same in every direction.

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    var length: CGFloat { hypot(x, y) }
    func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
    func lerp(to p: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: x + (p.x - x) * t, y: y + (p.y - y) * t) }
    func rotated(by angle: CGFloat) -> CGPoint {
        CGPoint(x: x * cos(angle) - y * sin(angle), y: x * sin(angle) + y * cos(angle))
    }
}

func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }

/// 0 below `a`, 1 above `b`, smooth in between.
func smoothstep(_ a: CGFloat, _ b: CGFloat, _ v: CGFloat) -> CGFloat {
    let t = clamp((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)
}

/// Unsigned angle between two vectors, in radians.
func angleBetween(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let l = a.length * b.length
    guard l > 1e-9 else { return 0 }
    return acos(clamp((a.x * b.x + a.y * b.y) / l, -1, 1))
}

/// Wraps an angle into -pi...pi.
func wrapAngle(_ a: CGFloat) -> CGFloat {
    var r = a.truncatingRemainder(dividingBy: 2 * .pi)
    if r > .pi { r -= 2 * .pi }
    if r < -.pi { r += 2 * .pi }
    return r
}

/// One Euro filter (Casiez et al., CHI 2012): heavy smoothing when slow, little lag when fast.
struct OneEuroFilter {
    var minCutoff: CGFloat
    var beta: CGFloat
    private var last: CGPoint?
    private var velocity = CGPoint.zero
    private var time: TimeInterval = 0

    init(minCutoff: CGFloat, beta: CGFloat) { self.minCutoff = minCutoff; self.beta = beta }

    var speed: CGFloat { velocity.length }

    mutating func reset() { last = nil; velocity = .zero }

    mutating func filter(_ p: CGPoint, at t: TimeInterval) -> CGPoint {
        guard let prev = last else { last = p; time = t; return p }
        let dt = CGFloat(clamp(t - time, 1.0 / 240, 0.25))
        time = t
        func alpha(_ cutoff: CGFloat) -> CGFloat {
            let tau = 1 / (2 * .pi * cutoff)
            return 1 / (1 + tau / dt)
        }
        velocity = velocity.lerp(to: (p - prev) * (1 / dt), alpha(1.5))
        let out = prev.lerp(to: p, alpha(minCutoff + beta * velocity.length))
        last = out
        return out
    }
}
