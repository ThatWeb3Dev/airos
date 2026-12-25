import Foundation
import CoreGraphics

enum Joint: Int, CaseIterable {
    case wrist
    case thumbCMC, thumbMCP, thumbIP, thumbTip
    case indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip
    case ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip

    /// Pairs of joints that the skeleton view connects.
    static let bones: [(Joint, Joint)] = [
        (.wrist, .thumbCMC), (.thumbCMC, .thumbMCP), (.thumbMCP, .thumbIP), (.thumbIP, .thumbTip),
        (.wrist, .indexMCP), (.indexMCP, .indexPIP), (.indexPIP, .indexDIP), (.indexDIP, .indexTip),
        (.indexMCP, .middleMCP), (.middleMCP, .middlePIP), (.middlePIP, .middleDIP), (.middleDIP, .middleTip),
        (.middleMCP, .ringMCP), (.ringMCP, .ringPIP), (.ringPIP, .ringDIP), (.ringDIP, .ringTip),
        (.ringMCP, .littleMCP), (.littleMCP, .littlePIP), (.littlePIP, .littleDIP), (.littleDIP, .littleTip),
        (.wrist, .littleMCP),
    ]
    var isTip: Bool { [.thumbTip, .indexTip, .middleTip, .ringTip, .littleTip].contains(self) }
}

enum Finger: Int, CaseIterable, Codable {
    case thumb, index, middle, ring, little
    var joints: [Joint] { (0..<4).map { Joint(rawValue: 1 + rawValue * 4 + $0)! } }
}

enum Side: String, Codable, CaseIterable, Identifiable {
    case left, right
    var id: String { rawValue }
    var title: String { self == .left ? "Left" : "Right" }
    var other: Side { self == .left ? .right : .left }
}

struct Hand {
    var side: Side
    var points: [CGPoint]        // 21, indexed by Joint
    var confidences: [Float]     // 21

    subscript(_ j: Joint) -> CGPoint { points[j.rawValue] }

    /// Mean confidence over all joints. Joints the camera could not see count as zero.
    var confidence: Double { Double(confidences.reduce(0, +)) / Double(max(confidences.count, 1)) }

    /// Palm size, used to normalise distances so that gestures work near and far.
    var scale: CGFloat {
        max(self[.wrist].distance(to: self[.middleMCP]), 1.3 * self[.indexMCP].distance(to: self[.littleMCP]), 0.01)
    }
    var palmCenter: CGPoint {
        (self[.wrist] + self[.indexMCP] + self[.middleMCP] + self[.ringMCP] + self[.littleMCP]) * 0.2
    }
    /// Rotation of the hand in the picture. 0 means fingers point straight up, positive is clockwise.
    var roll: CGFloat {
        let v = self[.middleMCP] - self[.wrist]
        return atan2(v.x, -v.y)
    }
    /// True when the palm, not the back of the hand, faces the camera.
    var palmFacesCamera: Bool {
        let a = self[.indexMCP] - self[.wrist], b = self[.littleMCP] - self[.wrist]
        let cross = a.x * b.y - a.y * b.x
        return side == .right ? cross > 0 : cross < 0
    }
    /// Distance between the tips of the thumb and a finger, in palm sizes.
    func pinchRatio(_ f: Finger) -> CGFloat {
        self[.thumbTip].distance(to: self[f.joints[3]]) / scale
    }
    /// Small when the thumb is folded over the palm, about 0.8 when it lies beside the hand, above 1.1 when it sticks out.
    var thumbAcross: CGFloat { self[.thumbTip].distance(to: self[.littleMCP]) / max(self[.thumbMCP].distance(to: self[.littleMCP]), 0.001) }

    /// How straight a finger is: 0 curled, 1 extended.
    func extension_(_ f: Finger) -> CGFloat {
        let j = f.joints
        let a = self[j[0]], b = self[j[1]], c = self[j[2]], d = self[j[3]]
        if f == .thumb {
            let away = d.distance(to: self[.indexMCP]) / scale
            let across = thumbAcross
            return 0.5 * smoothstep(0.35, 0.64, away) + 0.5 * smoothstep(0.85, 1.15, across)
        }
        let path = a.distance(to: b) + b.distance(to: c) + c.distance(to: d)
        let straight = a.distance(to: d) / max(path, 0.001)
        let reach = d.distance(to: self[.wrist]) / max(b.distance(to: self[.wrist]), 0.001)
        return 0.5 * smoothstep(0.55, 0.92, straight) + 0.5 * smoothstep(0.92, 1.18, reach)
    }
    /// Landmarks relative to the wrist, in palm sizes, with left hands mirrored onto right hands.
    var normalized: [CGPoint] {
        let o = self[.wrist], k = 1 / scale, flip: CGFloat = side == .left ? -1 : 1
        return points.map { CGPoint(x: ($0.x - o.x) * k * flip, y: ($0.y - o.y) * k) }
    }
}

struct HandFrame {
    var time: TimeInterval
    var aspect: CGFloat
    var hands: [Hand]
}

/// Keeps each hand's identity between frames, smooths its joints and fills in joints that drop out briefly.
struct HandStabilizer {
    private struct Track {
        var hand: Hand
        var filters: [OneEuroFilter]
        var seen: TimeInterval
        var rightVotes: Double
    }
    private var tracks: [Track] = []
    var memory: TimeInterval = 0.4

    mutating func reset() { tracks = [] }

    /// How much this looks like a right hand, 0...1. The camera model's own label is often wrong for a single
    /// hand, so it is combined with two hints: people show their palm, and the right hand is usually on the right.
    static func rightness(_ h: Hand, aspect: CGFloat) -> Double {
        let a = h[.indexMCP] - h[.wrist], b = h[.littleMCP] - h[.wrist]
        let turn = (a.x * b.y - a.y * b.x) / max(a.length * b.length, 1e-6)      // > 0 for a right palm
        let palm = Double(clamp(0.5 + turn * 1.6, 0, 1))
        let place = Double(smoothstep(0.2, 0.8, h.palmCenter.x / aspect))
        return 0.4 * palm + 0.35 * (h.side == .right ? 1 : 0) + 0.25 * place
    }

    mutating func update(_ frame: HandFrame) -> [Hand] {
        tracks.removeAll { frame.time - $0.seen > memory }
        var free = Array(tracks.indices), out: [Hand] = []
        for raw in frame.hands.prefix(2) {
            let nearest = free.min { tracks[$0].hand[.wrist].distance(to: raw[.wrist]) < tracks[$1].hand[.wrist].distance(to: raw[.wrist]) }
            let vote = Self.rightness(raw, aspect: frame.aspect)
            if let i = nearest, tracks[i].hand[.wrist].distance(to: raw[.wrist]) < max(0.3, 2 * raw.scale) {
                free.removeAll { $0 == i }
                var t = tracks[i], hand = raw
                for k in hand.points.indices {
                    let source = raw.confidences[k] < 0.15 ? t.hand.points[k] : raw.points[k]
                    hand.points[k] = t.filters[k].filter(source, at: frame.time)
                }
                t.rightVotes = t.rightVotes * 0.9 + vote * 0.1
                hand.side = t.rightVotes > 0.5 ? .right : .left
                t.hand = hand; t.seen = frame.time
                tracks[i] = t
                out.append(hand)
            } else {
                var filters = Array(repeating: OneEuroFilter(minCutoff: 3.5, beta: 12), count: raw.points.count)
                for k in raw.points.indices { _ = filters[k].filter(raw.points[k], at: frame.time) }
                var hand = raw
                hand.side = vote > 0.5 ? .right : .left
                tracks.append(Track(hand: hand, filters: filters, seen: frame.time, rightVotes: vote))
                out.append(hand)
            }
        }
        if out.count == 2, out[0].side == out[1].side {   // two hands cannot share a side: the one further right is the right hand
            let right = out[0][.wrist].x > out[1][.wrist].x ? 0 : 1
            out[right].side = .right; out[1 - right].side = .left
        }
        return out
    }
}
