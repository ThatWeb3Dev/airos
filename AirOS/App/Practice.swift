import SwiftUI

/// Receives gestures instead of the Mac during onboarding, tests and recording.
@MainActor class Practice: ObservableObject {
    func intent(_ i: Intent) {}
    func frame(_ out: EngineOutput, _ frame: HandFrame) {}
}

/// Click, scroll and swipe exercises.
@MainActor final class PracticePad: Practice {
    @Published var pointer = CGPoint(x: 0.5, y: 0.5)
    @Published var isDown = false
    @Published var targets: [CGPoint] = [CGPoint(x: 0.2, y: 0.35), CGPoint(x: 0.75, y: 0.3), CGPoint(x: 0.5, y: 0.75)]
    @Published var clicked = 0
    @Published var offset: CGFloat = 0
    @Published var card = 0
    @Published var swipes = 0

    func reset() { clicked = 0; offset = 0; card = 0; swipes = 0 }

    override func intent(_ i: Intent) {
        switch i {
        case .move(let p): pointer = p
        case .press(let p, _):
            isDown = true; pointer = p
            if clicked < targets.count, targets[clicked].distance(to: p) < 0.13 { clicked += 1; Sounds.tick() }
        case .release: isDown = false
        case .scroll(_, let dy): offset = clamp(offset - dy * 0.6, 0, 900)
        case .run(.nextSlide, _): card = min(card + 1, 4); swipes += 1; Sounds.tick()
        case .run(.previousSlide, _): card = max(card - 1, 0); swipes += 1; Sounds.tick()
        default: break
        }
    }
}

/// Learns the hand area while the user moves the finger around.
@MainActor final class Calibrator: Practice {
    @Published var progress = 0.0
    @Published var region: CGRect?
    @Published var trail: [CGPoint] = []
    @Published var failed = false
    private var builder = CalibrationBuilder()
    private var started: TimeInterval?
    let seconds = 6.0

    func restart() { builder = CalibrationBuilder(); started = nil; progress = 0; region = nil; trail = []; failed = false }

    override func frame(_ out: EngineOutput, _ frame: HandFrame) {
        guard region == nil, !failed, let side = out.feedback.primary, let h = out.feedback.hands.first(where: { $0.side == side }) else { return }
        guard h.extension_(.index) > 0.5 else { return }
        if started == nil { started = frame.time }
        builder.add(h[.indexTip])
        trail.append(h[.indexTip]); if trail.count > 40 { trail.removeFirst() }
        progress = min((frame.time - started!) / seconds, 1)
        if progress >= 1 {
            region = builder.region(aspect: frame.aspect)
            failed = region == nil
        }
    }
}

/// Finds out which hand the user raises.
@MainActor final class HandChooser: Practice {
    @Published var side: Side?
    @Published var progress = 0.0
    private var votes: [Side: Int] = [:]
    func restart() { side = nil; votes = [:]; progress = 0 }
    override func frame(_ out: EngineOutput, _ frame: HandFrame) {
        guard side == nil, out.feedback.hands.count == 1, let h = out.feedback.hands.first, h.confidence > 0.5, h.extension_(.middle) > 0.5 else { return }
        votes[h.side, default: 0] += 1
        let best = votes.max { $0.value < $1.value }!
        progress = min(Double(best.value) / 30, 1)
        if best.value >= 30 { side = best.key }
    }
}

/// Records samples of a hand shape for a custom gesture.
@MainActor final class ShapeRecorder: Practice {
    enum Phase: Equatable { case countdown(Int), recording(Double), done, failed(String) }
    @Published var phase = Phase.countdown(3)
    private(set) var shape: RecordedShape?
    private var begin: TimeInterval?, samples: [[CGPoint]] = []

    func restart() { phase = .countdown(3); shape = nil; begin = nil; samples = [] }

    override func frame(_ out: EngineOutput, _ frame: HandFrame) {
        if begin == nil { begin = frame.time }
        let t = frame.time - begin!
        switch phase {
        case .countdown:
            if t < 3 { let n = 3 - Int(t); if phase != .countdown(n) { phase = .countdown(n) } } else { phase = .recording(0) }
        case .recording:
            if let h = out.feedback.hands.first(where: { $0.side == out.feedback.primary }) { samples.append(h.normalized) }
            phase = .recording(min((t - 3) / 1.5, 1))
            if t > 4.5 {
                guard let s = RecordedShape(samples: samples) else { phase = .failed("The hand was not visible long enough."); return }
                guard s.spread < 0.12 else { phase = .failed("The hand moved too much. Hold it still while recording."); return }
                shape = s; phase = .done
            }
        default: break
        }
    }
}

/// Asks for gestures one by one and measures how many are recognised.
@MainActor final class RecognitionTest: Practice {
    struct Item: Identifiable { let id = UUID(); let name: String; let source: CustomGesture.Source; let threshold: Double; var passed: Bool? }
    @Published var items: [Item]
    @Published var current = 0
    @Published var remaining = 1.0
    @Published var match = 0.0
    var isDone: Bool { current >= items.count }
    private var begin: TimeInterval?, good = 0
    private let analytics: AnalyticsStore
    private let limit = 5.0

    init(_ gestures: [CustomGesture]?, analytics: AnalyticsStore) {
        self.analytics = analytics
        if let gestures { items = gestures.map { Item(name: $0.name, source: $0.source, threshold: $0.threshold) } }
        else {
            items = [Pose.point, .pinch, .openPalm, .fist, .twoFingers, .peace, .three, .thumbsUp, .thumbsDown, .horns]
                .map { Item(name: $0.title, source: .pose($0), threshold: 0.6) }
        }
    }
    override func frame(_ out: EngineOutput, _ frame: HandFrame) {
        guard !isDone else { return }
        if begin == nil { begin = frame.time; good = 0 }
        let t = frame.time - begin!
        remaining = max(0, 1 - t / limit)
        let item = items[current]
        switch item.source {
        case .pose(let p): match = out.feedback.pose.pose == p ? out.feedback.pose.confidence : 0
        case .recorded(let s): match = out.feedback.hands.first { $0.side == out.feedback.primary }.map { s.score($0.normalized) } ?? 0
        }
        good = match >= item.threshold ? good + 1 : 0
        if t > 0.7, good >= 8 { finish(true) } else if t > limit { finish(false) }
    }
    private func finish(_ ok: Bool) {
        items[current].passed = ok
        analytics.test(items[current].name, success: ok)
        current += 1; begin = nil; match = 0
        if ok { Sounds.tick() }
    }
}
