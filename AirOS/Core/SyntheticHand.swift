import Foundation
import CoreGraphics

/// A drawn hand with known joints. The gesture guide shows it, and the tests use it as input.
/// It is never fed into live tracking.
struct SyntheticHand {
    var curl: [CGFloat] = [0, 0, 0, 0, 0]          // thumb...little, 0 straight, 1 curled
    var spread: CGFloat = 1                        // gap between index and middle
    var roll: CGFloat = 0                          // radians, clockwise
    var pinch: (finger: Finger, amount: CGFloat)?  // 1 = tips touch
    var tripodGap: CGFloat?                        // distance between thumb and fingers for the zoom grip

    static func pose(_ p: Pose) -> SyntheticHand {
        switch p {
        case .none: SyntheticHand(curl: [0.5, 0.5, 0.5, 0.5, 0.5])
        case .point: SyntheticHand(curl: [1, 0, 1, 1, 1])
        case .twoFingers: SyntheticHand(curl: [1, 0, 0, 1, 1], spread: 0)
        case .peace: SyntheticHand(curl: [1, 0, 0, 1, 1], spread: 2.4)
        case .three: SyntheticHand(curl: [1, 0, 0, 0, 1])
        case .four: SyntheticHand(curl: [1, 0, 0, 0, 0])
        case .openPalm: SyntheticHand()
        case .fist: SyntheticHand(curl: [1, 1, 1, 1, 1])
        case .thumbsUp: SyntheticHand(curl: [-1, 1, 1, 1, 1], roll: .pi / 2)
        case .thumbsDown: SyntheticHand(curl: [-1, 1, 1, 1, 1], roll: -.pi / 2)
        case .lShape: SyntheticHand(curl: [0, 0, 1, 1, 1])
        case .tripod: SyntheticHand(curl: [0, 0, 0, 1, 1], spread: 0.4)
        case .horns: SyntheticHand(curl: [1, 0, 1, 1, 0])
        case .call: SyntheticHand(curl: [0, 1, 1, 1, 0])
        case .pinch: SyntheticHand(curl: [0, 0, 0.15, 0.1, 0], pinch: (.index, 1))
        case .middlePinch: SyntheticHand(curl: [0, 0.1, 0, 0.1, 0], pinch: (.middle, 1))
        }
    }

    /// `at` is the wrist and `size` the palm length, both in picture heights.
    func hand(at wrist: CGPoint, size: CGFloat, side: Side = .right, confidence: Float = 0.9) -> Hand {
        var p = Array(repeating: CGPoint.zero, count: 21)
        let knuckles: [CGPoint] = [CGPoint(x: -0.30, y: -0.95), CGPoint(x: -0.08, y: -1), CGPoint(x: 0.13, y: -0.94), CGPoint(x: 0.32, y: -0.83)]
        let lengths: [[CGFloat]] = [[0.42, 0.26, 0.20], [0.47, 0.30, 0.21], [0.43, 0.28, 0.20], [0.33, 0.20, 0.18]]
        var lean: [CGFloat] = [-0.12 * spread, 0.02 * spread, 0.13, 0.28]
        if spread == 0 { lean[0] = 0.02; lean[1] = -0.02 }
        for f in 0..<4 {
            let c = clamp(curl[f + 1], 0, 1), dir = CGPoint(x: 0, y: -1).rotated(by: lean[f])
            var q = knuckles[f]
            p[5 + f * 4] = q
            for (k, fold) in [0.55, 1.9, 2.0].enumerated() {
                q = q + dir * (lengths[f][k] * (1 - CGFloat(fold) * c))
                p[6 + f * 4 + k] = q
            }
        }
        // Thumb: -1 stretched sideways, 0 stretched out, 1 folded over the palm
        let t = curl[0]
        let mcp = CGPoint(x: -0.46, y: -0.42), out = CGPoint(x: -0.94, y: -0.80), side_ = CGPoint(x: -1.06, y: -0.46), folded = CGPoint(x: -0.02, y: -0.66)
        let tip = t < 0 ? out.lerp(to: side_, -t) : out.lerp(to: folded, t)
        p[1] = CGPoint(x: -0.24, y: -0.18); p[2] = mcp; p[4] = tip
        p[3] = mcp.lerp(to: tip, 0.55) + CGPoint(x: -0.05 * max(t, 0), y: -0.05 * max(t, 0))
        func bring(_ f: Finger, to target: CGPoint, _ k: CGFloat) {
            let b = 1 + f.rawValue * 4
            let was = p[b + 3], now = was.lerp(to: target, k)
            p[b + 3] = now
            p[b + 2] = p[b + 2] + (now - was) * 0.62
            p[b + 1] = p[b + 1] + (now - was) * (f == .thumb ? 0.2 : 0.18)
        }
        if let (finger, amount) = pinch {
            let target = CGPoint(x: finger == .index ? -0.52 : -0.36, y: -1.28)
            bring(.thumb, to: target, amount); bring(finger, to: target, amount)
        }
        if let gap = tripodGap {
            // The thumb and the two fingers close towards a point beside the index finger.
            let mid = CGPoint(x: -0.75, y: -1.25), half = CGPoint(x: 0.61, y: -0.79) * (gap / 2)
            bring(.index, to: mid + half + CGPoint(x: -0.05, y: 0), 1); bring(.middle, to: mid + half + CGPoint(x: 0.05, y: 0), 1)
            bring(.thumb, to: mid - half, 1)
        }
        let flip: CGFloat = side == .right ? 1 : -1
        p = p.map { q in
            let r = q.rotated(by: roll)
            return CGPoint(x: wrist.x + r.x * size * flip, y: wrist.y + r.y * size)
        }
        return Hand(side: side, points: p, confidences: Array(repeating: confidence, count: 21))
    }
}
