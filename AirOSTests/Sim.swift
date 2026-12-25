import XCTest
import CoreGraphics

/// Feeds a gesture engine with a scripted hand at 30 frames per second, with a little sensor noise.
final class Sim {
    let engine = GestureEngine()
    var t: TimeInterval = 100
    var at = CGPoint(x: 0.9, y: 0.7)
    var intents: [Intent] = []
    var feedback = Feedback()
    var fps = 30.0
    private var seed: UInt64 = 42

    init(_ mode: Mode = .mouse) {
        engine.map = GestureMap(mode: mode, modeBindings: DefaultBindings.forMode(mode))
        _ = engine.process(HandFrame(time: t, aspect: 16 / 9, hands: []))
    }
    private func noise() -> CGFloat {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return (CGFloat(seed >> 40) / CGFloat(1 << 24) - 0.5) * 0.002
    }
    func hand(_ s: SyntheticHand, side: Side = .right, confidence: Float = 0.9, at p: CGPoint? = nil) -> Hand {
        var h = s.hand(at: p ?? at, size: 0.2, side: side, confidence: confidence)
        h.points = h.points.map { CGPoint(x: $0.x + noise(), y: $0.y + noise()) }
        return h
    }
    func feed(_ hands: [Hand]) {
        t += 1 / fps
        let o = engine.process(HandFrame(time: t, aspect: 16 / 9, hands: hands))
        intents += o.intents; feedback = o.feedback
    }
    func hold(_ p: Pose, _ seconds: Double, moveBy d: CGPoint = .zero, confidence: Float = 0.9, side: Side = .right) {
        hold(SyntheticHand.pose(p), seconds, moveBy: d, confidence: confidence, side: side)
    }
    func hold(_ s: SyntheticHand, _ seconds: Double, moveBy d: CGPoint = .zero, confidence: Float = 0.9, side: Side = .right) {
        let n = max(1, Int(seconds * fps)), start = at
        for i in 1...n { at = start.lerp(to: start + d, CGFloat(i) / CGFloat(n)); feed([hand(s, side: side, confidence: confidence)]) }
    }
    func nothing(_ seconds: Double) { for _ in 0..<Int(seconds * fps) { feed([]) } }
    func clear() { intents = [] }

    /// Bends the finger and thumb together the way a real pinch does, holds, and opens again.
    func pinch(_ f: Finger = .index, hold h: Double = 0.1, moveBy d: CGPoint = .zero) {
        for a in stride(from: 0.2, through: 1.0, by: 0.2) { hold(pinching(f, a), 0.034) }
        hold(pinching(f, 1), h, moveBy: d)
        for a in stride(from: 0.8, through: 0.0, by: -0.2) { hold(pinching(f, a), 0.034) }
    }
    func pinching(_ f: Finger, _ a: CGFloat) -> SyntheticHand {
        var s = SyntheticHand(curl: [0.4 * (1 - a), 0, f == .middle ? 0 : 1 - a * 0.6, 1 - a * 0.6, 1 - a * 0.6])
        s.pinch = (f, a)
        return s
    }

    var presses: [Int] { intents.compactMap { if case .press(_, let c) = $0 { return c } else { return nil } } }
    var releases: Int { intents.filter { if case .release = $0 { return true } else { return false } }.count }
    var moves: [CGPoint] { intents.compactMap { if case .move(let p) = $0 { return p } else { return nil } } }
    var actions: [Action] { intents.compactMap { if case .run(let a, _) = $0 { return a } else { return nil } } }
    var scrollY: CGFloat { intents.reduce(0) { if case .scroll(_, let y) = $1 { return $0 + y } else { return $0 } } }
    var zooms: Int { intents.reduce(0) { if case .zoom(let n) = $1 { return $0 + n } else { return $0 } } }
    func adjusted(_ a: Adjustable) -> Int { intents.reduce(0) { if case .adjust(let w, let n) = $1, w == a { return $0 + n } else { return $0 } } }
}
