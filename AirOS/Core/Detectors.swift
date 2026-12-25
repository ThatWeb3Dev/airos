import Foundation
import CoreGraphics

/// Pinch with hysteresis and a minimum duration, so that a noisy frame cannot click.
struct PinchDetector {
    var threshold: CGFloat = 0.3
    var minimumTime: TimeInterval = 0.03
    private(set) var isDown = false
    private var changeSince: TimeInterval?

    enum Edge { case none, began, ended }

    mutating func reset() { isDown = false; changeSince = nil }

    mutating func update(ratio: CGFloat, valid: Bool, time: TimeInterval) -> Edge {
        let wants = isDown ? ratio < threshold * 1.45 : (valid && ratio < threshold)
        guard wants != isDown else { changeSince = nil; return .none }
        if changeSince == nil { changeSince = time }
        guard time - changeSince! >= minimumTime else { return .none }
        isDown = wants
        changeSince = nil
        return isDown ? .began : .ended
    }
}

enum Direction: String, Codable, CaseIterable, Identifiable {
    case left, right, up, down
    var id: String { rawValue }
}

/// Finds fast, straight hand movements. After one swipe the hand has to slow down before the next
/// one counts, so bringing the hand back does not trigger the opposite swipe.
struct SwipeDetector {
    var distance: CGFloat = 0.22          // picture heights
    var speed: CGFloat = 0.9              // picture heights per second
    var window: TimeInterval = 0.32
    var rearmTime: TimeInterval = 0.15
    var refractory: TimeInterval = 0.7
    private var samples: [(t: TimeInterval, p: CGPoint)] = []
    private var armed = true
    private var slowSince: TimeInterval?
    private var firedAt: TimeInterval = -10

    mutating func reset() { samples = [] }

    mutating func update(_ p: CGPoint, valid: Bool, time: TimeInterval) -> Direction? {
        guard valid else { samples = []; return nil }
        samples.append((time, p))
        samples.removeAll { time - $0.t > window }
        guard let first = samples.first, samples.count >= 4 else { return nil }
        let d = p - first.p, dt = CGFloat(time - first.t)
        guard dt > 0.08 else { return nil }
        let v = d.length / dt
        if !armed {
            if v < speed * 0.35 {
                if slowSince == nil { slowSince = time }
                if time - slowSince! > rearmTime, time - firedAt > refractory { armed = true; samples = [(time, p)] }
            } else { slowSince = nil }
            return nil
        }
        let along = max(abs(d.x), abs(d.y)), across = min(abs(d.x), abs(d.y))
        guard along > distance, v > speed, along > 2.2 * across else { return nil }
        armed = false; slowSince = nil; firedAt = time
        samples = []
        return abs(d.x) > abs(d.y) ? (d.x > 0 ? .right : .left) : (d.y > 0 ? .down : .up)
    }
}

/// Fires once after a pose has been held still, then waits until the pose is dropped.
struct HoldDetector {
    var duration: TimeInterval
    var maximumSpeed: CGFloat = 0.35
    private var since: TimeInterval?
    private var fired = false
    private(set) var progress = 0.0

    init(_ duration: TimeInterval) { self.duration = duration }

    mutating func reset() { since = nil; fired = false; progress = 0 }

    mutating func update(_ active: Bool, speed: CGFloat = 0, time: TimeInterval) -> Bool {
        guard active else { reset(); return false }
        if fired { progress = 0; return false }
        if speed > maximumSpeed { since = nil; progress = 0; return false }
        if since == nil { since = time }
        progress = min((time - since!) / duration, 1)
        if progress >= 1 { fired = true; progress = 0; return true }
        return false
    }
}

/// Turns a value such as hand height or rotation into signed steps, once a pose has settled.
struct StepTracker {
    var step: CGFloat
    var settle: TimeInterval = 0.25
    private var since: TimeInterval?
    private var origin: CGFloat?
    var isEngaged: Bool { origin != nil }

    init(step: CGFloat, settle: TimeInterval = 0.25) { self.step = step; self.settle = settle }

    mutating func reset() { since = nil; origin = nil }

    mutating func update(_ value: CGFloat, active: Bool, calm: Bool, time: TimeInterval) -> Int {
        guard active else { reset(); return 0 }
        if origin == nil {
            guard calm else { since = nil; return 0 }
            if since == nil { since = time }
            if time - since! >= settle { origin = value }
            return 0
        }
        let n = Int((value - origin!) / step)
        if n != 0 { origin! += CGFloat(n) * step }
        return n
    }
}

/// Follows the index finger, but holds the pointer steady while the finger bends into a pinch.
/// The pointer is the knuckle plus the usual knuckle-to-tip offset. When the thumb gets close
/// that offset is frozen, so only real hand movement moves the pointer.
struct PointerAnchor {
    private var offset: CGPoint?
    private var filter = OneEuroFilter(minCutoff: 1.4, beta: 9)
    private var time: TimeInterval = 0
    var speed: CGFloat { filter.speed }

    mutating func configure(stabilization s: Double) {
        filter.minCutoff = 4 - 3.3 * CGFloat(s)
        filter.beta = 15 - 9 * CGFloat(s)
    }
    mutating func reset() { offset = nil; filter.reset() }

    mutating func update(_ hand: Hand, lockBelow: CGFloat, time t: TimeInterval) -> CGPoint {
        let live = hand[.indexTip] - hand[.indexMCP]
        let near = min(hand.pinchRatio(.index), hand.pinchRatio(.middle)) < lockBelow
        let dt = CGFloat(clamp(t - time, 0, 0.1))
        time = t
        if offset == nil { offset = live }
        else if !near { offset = offset!.lerp(to: live, 1 - exp(-dt / 0.05)) }
        return filter.filter(hand[.indexMCP] + offset!, at: t)
    }
}

/// Maps the hand area to a unit square that covers the screen.
struct PointerMapper {
    enum Style: String, Codable, CaseIterable, Identifiable {
        case direct, relative
        var id: String { rawValue }
        var title: String { self == .direct ? "Direct" : "Trackpad" }
    }
    var region = CGRect(x: 0.35, y: 0.2, width: 1.0, height: 0.55)
    var style = Style.direct
    var speed: CGFloat = 1
    var acceleration: CGFloat = 0.5
    var precision = false
    private(set) var position = CGPoint(x: 0.5, y: 0.5)
    private var last: CGPoint?
    private var lastTime: TimeInterval = 0

    /// Call when the hand stops steering, so the next movement starts fresh.
    mutating func lift() { last = nil }
    mutating func place(at p: CGPoint) { position = p }

    func absolute(_ p: CGPoint) -> CGPoint {
        let w = region.width / speed, h = region.height / speed
        return CGPoint(x: clamp((p.x - region.midX) / w + 0.5, 0, 1), y: clamp((p.y - region.midY) / h + 0.5, 0, 1))
    }

    mutating func update(_ p: CGPoint, time: TimeInterval) -> CGPoint {
        defer { last = p; lastTime = time }
        if style == .direct && !precision { position = absolute(p); return position }
        guard let l = last else { return position }
        let d = p - l
        let v = d.length / CGFloat(max(time - lastTime, 0.004))
        let gain = precision ? 0.3 : speed * (1 + acceleration * min(v, 3))
        position.x = clamp(position.x + d.x / region.width * gain, 0, 1)
        position.y = clamp(position.y + d.y / region.height * gain, 0, 1)
        return position
    }
}

/// Learns a comfortable hand area from where the finger goes while the user sweeps it around.
struct CalibrationBuilder {
    private(set) var points: [CGPoint] = []
    mutating func add(_ p: CGPoint) { points.append(p) }

    func region(aspect: CGFloat) -> CGRect? {
        guard points.count >= 45 else { return nil }
        let xs = points.map(\.x).sorted(), ys = points.map(\.y).sorted()
        func at(_ a: [CGFloat], _ q: Double) -> CGFloat { a[Int(Double(a.count - 1) * q)] }
        var r = CGRect(x: at(xs, 0.04), y: at(ys, 0.04), width: at(xs, 0.96) - at(xs, 0.04), height: at(ys, 0.96) - at(ys, 0.04))
        guard r.width > 0.15, r.height > 0.1 else { return nil }
        if r.width < 0.4 { r = r.insetBy(dx: (r.width - 0.4) / 2, dy: 0) }
        if r.height < 0.25 { r = r.insetBy(dx: 0, dy: (r.height - 0.25) / 2) }
        return r.intersection(CGRect(x: 0, y: 0, width: aspect, height: 1))
    }
}

/// Scrolls when several fingers wave up or down. The first quick movement sets the direction. The way
/// back is ignored, so waving down again and again keeps scrolling down. After a short rest, or after
/// the hand closes, the other direction can start.
struct WaveScroller {
    private var filter = OneEuroFilter(minCutoff: 2.5, beta: 10)
    private var openSince: TimeInterval?, lastOpen: TimeInterval = -10, restSince: TimeInterval?
    private var last: (p: CGPoint, t: TimeInterval)?
    private var direction: CGFloat = 0
    /// Slower movement than this, in picture heights per second, does nothing.
    let minimumSpeed: CGFloat = 0.3

    mutating func reset() { openSince = nil; last = nil; restSince = nil; direction = 0; filter.reset() }

    /// Weighted distance moved, in picture heights. Positive is down.
    mutating func update(_ hand: Hand, time: TimeInterval) -> CGFloat {
        let open = [Finger.index, .middle, .ring, .little].filter { hand.extension_($0) > 0.5 }.count >= 2
        if open { lastOpen = time; if openSince == nil { openSince = time } }
        // Fingers may bend during a wave, so a short closed moment does not end it.
        guard let since = openSince, open || (direction != 0 && time - lastOpen < 0.3) else { reset(); return 0 }
        guard time - since > 0.13 else { return 0 }       // opening the hand also moves the fingertips
        let p = filter.filter(hand[.indexTip].lerp(to: hand[.middleTip], 0.5), at: time)
        defer { last = (p, time) }
        guard let l = last, time > l.t else { return 0 }
        let d = p - l.p, v = abs(d.y) / CGFloat(time - l.t)
        guard v > minimumSpeed, abs(d.y) > abs(d.x) else {
            if restSince == nil { restSince = time }
            if time - restSince! > 0.3 { direction = 0 }
            return 0
        }
        restSince = nil
        let sign: CGFloat = d.y > 0 ? 1 : -1
        if direction == 0 { direction = sign }
        return sign == direction ? d.y * (0.6 + min(v, 3) * 0.6) : 0
    }
}

/// A forgiving pinch for Simple controls. It reacts on the first frame, also when thumb and finger only
/// come close with a quick, clear movement, and it lets go early so that quick taps are not merged.
struct EasyPinch {
    var threshold: CGFloat = 0.38
    private(set) var isDown = false
    private var low: CGFloat = 1
    private var recent: [(t: TimeInterval, r: CGFloat)] = []

    mutating func reset() { isDown = false; low = 1; recent = [] }

    /// How much the gap has closed within the last moments.
    var closing: CGFloat { (recent.map(\.r).max() ?? 0) - (recent.last?.r ?? 0) }

    mutating func update(ratio: CGFloat, hand: Hand, time: TimeInterval) -> PinchDetector.Edge {
        recent.append((time, ratio)); recent.removeAll { time - $0.t > 0.3 }
        if isDown {
            low = min(low, ratio)
            guard ratio > max(threshold * 1.2, low + 0.17) else { return .none }
            isDown = false; recent = [(time, ratio)]
            return .ended
        }
        guard Self.isShaped(hand) else { return .none }
        let quick = ratio < threshold + 0.12 && closing > max(0.28, ratio * 0.9) && Self.reach(hand) > 1.1
        guard ratio < threshold || quick else { return .none }
        isDown = true; low = ratio
        return .began
    }

    static func reach(_ h: Hand) -> CGFloat { h[.indexTip].distance(to: h[.wrist]) / max(h[.indexMCP].distance(to: h[.wrist]), 0.001) }

    /// Tells a pinch from a fist, where the thumb also touches the index finger.
    static func isShaped(_ h: Hand) -> Bool {
        let reach = reach(h), out = h[.indexTip].distance(to: h[.indexMCP]) / h.scale
        let others = max(h.extension_(.middle), h.extension_(.ring), h.extension_(.little))
        return (reach > 1.0 && out > 0.25) || (others > 0.5 && reach > 0.85 && out > 0.2)
    }
}
