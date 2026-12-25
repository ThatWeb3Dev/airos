import Foundation
import CoreGraphics

/// A hand shape that can be recognised from a single frame.
enum Pose: String, Codable, CaseIterable, Identifiable {
    case none, point, twoFingers, peace, three, four, openPalm, fist, thumbsUp, thumbsDown, lShape, tripod, horns, call, pinch, middlePinch
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "No gesture"
        case .point: "Point"
        case .twoFingers: "Two fingers"
        case .peace: "Peace sign"
        case .three: "Three fingers"
        case .four: "Four fingers"
        case .openPalm: "Open palm"
        case .fist: "Fist"
        case .thumbsUp: "Thumbs up"
        case .thumbsDown: "Thumbs down"
        case .lShape: "L shape"
        case .tripod: "Thumb and two fingers"
        case .horns: "Horns"
        case .call: "Call sign"
        case .pinch: "Pinch"
        case .middlePinch: "Middle pinch"
        }
    }
    /// Poses that may be bound to an action.
    static let bindable: [Pose] = [.peace, .three, .four, .thumbsUp, .thumbsDown, .lShape, .horns, .call]
    /// Poses offered for opening the command wheel.
    static let wheelChoices: [Pose] = [.horns, .call, .peace, .three, .lShape]
}

struct PoseReading {
    var pose: Pose
    var confidence: Double
}

/// Geometric pose classifier. Each pose lists which fingers must be extended or curled, and its
/// score is the weakest of those conditions, so one doubtful finger lowers the whole score.
enum PoseClassifier {
    static func classify(_ hand: Hand, pinch: CGFloat = 0.3) -> PoseReading {
        let t = hand.extension_(.thumb), i = hand.extension_(.index), m = hand.extension_(.middle)
        let r = hand.extension_(.ring), l = hand.extension_(.little)

        let ip = hand.pinchRatio(.index), mp = hand.pinchRatio(.middle)
        if min(ip, mp) < pinch, isPinchShaped(hand, ip <= mp ? .index : .middle) {
            let d = min(ip, mp)
            return PoseReading(pose: ip <= mp ? .pinch : .middlePinch, confidence: Double(clamp(1 - 0.4 * d / pinch, 0, 1)))
        }

        func all(_ v: CGFloat...) -> CGFloat { v.min() ?? 0 }
        let curled = all(1 - i, 1 - m, 1 - r, 1 - l)
        let indexDir = hand[.indexTip] - hand[.indexMCP], middleDir = hand[.middleTip] - hand[.middleMCP]
        let spread = angleBetween(indexDir, middleDir) * 180 / .pi
        let together = 1 - smoothstep(9, 19, spread)
        let thumbDir = hand[.thumbTip] - hand[.thumbMCP]
        let up = CGPoint(x: 0, y: -1), down = CGPoint(x: 0, y: 1)
        let knuckles = [hand[.indexMCP], hand[.indexPIP], hand[.middlePIP]]
        let thumbLong = smoothstep(0.35, 0.6, thumbDir.length / hand.scale)
        let isUp = (1 - smoothstep(0.6, 1.0, angleBetween(thumbDir, up))) * (hand[.thumbTip].y < knuckles.map(\.y).min()! ? 1 : 0)
        let isDown = (1 - smoothstep(0.6, 1.0, angleBetween(thumbDir, down))) * (hand[.thumbTip].y > knuckles.map(\.y).max()! ? 1 : 0)
        let vertical = max(isUp, isDown) * thumbLong

        let scores: [(Pose, CGFloat)] = [
            (.point, all(i, 1 - m, 1 - r, 1 - l, 1 - max(0, t - 0.75) * 4)),
            (.lShape, all(i, 1 - m, 1 - r, 1 - l, smoothstep(0.7, 0.95, t))),
            (.twoFingers, all(i, m, 1 - r, 1 - l, together, 1 - 0.9 * smoothstep(0.75, 0.98, t))),
            (.peace, all(i, m, 1 - r, 1 - l, 1 - together, 1 - 0.9 * smoothstep(0.75, 0.98, t))),
            (.tripod, all(i, m, 1 - r, 1 - l, smoothstep(0.7, 0.95, t))),
            (.three, all(i, m, r, 1 - l)),
            (.four, all(i, m, r, l, 1 - smoothstep(0.3, 0.6, t))),
            (.openPalm, all(i, m, r, l, smoothstep(0.3, 0.6, t))),
            (.horns, all(i, 1 - m, 1 - r, l)),
            (.call, all(t, 1 - i, 1 - m, 1 - r, l)),
            (.thumbsUp, all(curled, isUp, thumbLong)),
            (.thumbsDown, all(curled, isDown, thumbLong)),
            (.fist, all(curled, 1 - vertical)),
        ]
        let best = scores.max { $0.1 < $1.1 }!
        return best.1 < 0.5 ? PoseReading(pose: .none, confidence: Double(best.1)) : PoseReading(pose: best.0, confidence: Double(best.1))
    }

    /// In a fist the thumb also rests on the fingers. A real pinch keeps the fingertip away from the palm.
    static func isPinchShaped(_ hand: Hand, _ f: Finger) -> Bool {
        let j = f.joints
        let tip = hand[j[3]], knuckle = hand[j[0]]
        let clear = tip.distance(to: hand[.wrist]) > 0.98 * knuckle.distance(to: hand[.wrist])
        return clear && tip.distance(to: knuckle) / hand.scale > 0.3
    }
}
