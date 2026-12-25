import Foundation
import CoreGraphics

struct EngineConfig {
    var preferredSide = Side.right
    var minimumConfidence = 0.45
    var pinchThreshold: CGFloat = 0.3
    var stabilization = 0.5
    var cooldown: TimeInterval = 0.6
    var poseHold: TimeInterval = 0.45
    var swipeDistance: CGFloat = 0.22
    var scrollSpeed: CGFloat = 1
    var naturalScroll = true
    var mapper = PointerMapper()
    /// Only three gestures: one finger moves, a pinch clicks, waving several fingers scrolls.
    var simple = false
    /// In Simple controls: also click when the cursor rests on one spot.
    var dwellClick = false

    /// 0 needs large, clear gestures. 1 reacts to small ones.
    mutating func apply(sensitivity s: Double) {
        let k = CGFloat(clamp(s, 0, 1))
        pinchThreshold = 0.22 + 0.16 * k
        swipeDistance = 0.3 - 0.16 * k
        poseHold = 0.65 - 0.4 * Double(k)
    }
}

enum Adjustable: String { case volume, brightness, playback }

/// What the engine asks the rest of the app to do. Positions are fractions of the screen.
enum Intent: Equatable {
    case move(CGPoint)
    case press(CGPoint, clicks: Int)
    case release(CGPoint)
    case rightClick(CGPoint)
    case scroll(dx: CGFloat, dy: CGFloat)
    case zoom(Int)
    case grab(CGPoint), drag(CGPoint), drop(CGPoint)
    case laser(CGPoint), laserOff
    case brush(CGPoint)
    case inkBegin(CGPoint), inkMove(CGPoint), inkEnd
    case erase(CGPoint), eraseAll
    case brushMenu
    case adjust(Adjustable, Int)
    case run(Action, Trigger)
    case custom(UUID)
    case wheelOpen, wheelMove(CGPoint), wheelSelect, wheelClose
    case answer(Bool)
    case controlChanged(Bool)
}

enum TrackingState: String {
    case off = "Off", searching = "No hand in view", paused = "Low confidence", standby = "Standby", active = "Active"
}

struct Feedback {
    var hands: [Hand] = []
    var primary: Side?
    var pose = PoseReading(pose: .none, confidence: 0)
    var state = TrackingState.searching
    /// Name and progress of a gesture that is being held, for the progress ring.
    var hold: (name: String, progress: Double)?
    var pinch = 0.0
    /// Simple controls: how close thumb and index finger are to a click, 0...1.
    var closeness = 0.0
    var speed: CGFloat = 0
}

struct EngineOutput { var intents: [Intent] = []; var feedback = Feedback() }

/// Turns hand frames into intents. It has no side effects and takes its clock from the frames,
/// which is what makes it testable.
final class GestureEngine {
    var config = EngineConfig() { didSet { applyConfig() } }
    var map = GestureMap(mode: .mouse) { didSet { if map.mode != oldValue.mode { modeChanged = true } } }
    var customGestures: [CustomGesture] = []
    var isControlActive = true
    var awaitingAnswer = false { didSet { if awaitingAnswer != oldValue { answerYes.reset(); answerNo.reset() } } }

    private var stabilizer = HandStabilizer()
    private var anchor = PointerAnchor()
    private var mapper = PointerMapper()
    private var pinch = PinchDetector(), middlePinch = PinchDetector(), otherPinch = PinchDetector()
    private var swipe = SwipeDetector()
    private var toggleHold = HoldDetector(0.7), wheelHold = HoldDetector(0.5), wheelExit = HoldDetector(0.5)
    private var poseHolds: [Pose: HoldDetector] = [:]
    private var customHolds: [UUID: HoldDetector] = [:]
    private var fistErase = HoldDetector(0.3), brushHold = HoldDetector(0.45)
    private var answerYes = HoldDetector(0.6), answerNo = HoldDetector(0.6)
    private var volume = StepTracker(step: 0.022), brightness = StepTracker(step: 0.045), playback = StepTracker(step: 0.21)
    private var zoomGrip = StepTracker(step: 0.17, settle: 0.2), twoHandZoom = StepTracker(step: 0.09, settle: 0.05)
    private var playHold = HoldDetector(0.35)
    private var easyPinch = EasyPinch(), frozenSince: TimeInterval?, holdStart: (t: TimeInterval, raw: CGPoint)?
    private var trail: [(t: TimeInterval, p: CGPoint)] = [], dwellState: (at: CGPoint, since: TimeInterval, done: Bool)?
    private var pointing = false, pointSince: TimeInterval?, wave = WaveScroller()

    private var modeChanged = false
    private var pointer = CGPoint(x: 0.5, y: 0.5)
    private var pressPoint: CGPoint?, dragging = false
    private var lastClick: (time: TimeInterval, point: CGPoint, count: Int)?
    private var buttonIsDown = false
    private var grabbing = false, inking = false, lasering = false, erasing = false
    private var pinchBlocked = false            // set after a pinch was used up, until it opens
    private var wheelIsOpen = false, wheelOrigin = CGPoint.zero
    private var scrollLast: CGPoint?, scrollFilter = OneEuroFilter(minCutoff: 2, beta: 8), scrollAxis: Bool?
    private var lastTrigger: TimeInterval = -10
    private var lastGood: TimeInterval = -10
    private var stablePose = Pose.none, candidate = Pose.none, candidateSince: TimeInterval = 0
    private var roll: (last: CGFloat, total: CGFloat)?
    private var motion: (p: CGPoint, t: TimeInterval)?, palmSpeed: CGFloat = 0
    private var tipCounts: [Int] = []

    /// Hand loss shorter than this is ignored, so a single bad frame does not drop a drag.
    let grace: TimeInterval = 0.22

    init() { applyConfig() }

    private func applyConfig() {
        anchor.configure(stabilization: config.stabilization)
        let position = mapper.position
        mapper = config.mapper
        mapper.place(at: position)
        pinch.threshold = config.pinchThreshold
        middlePinch.threshold = config.pinchThreshold
        otherPinch.threshold = config.pinchThreshold
        easyPinch.threshold = config.pinchThreshold
        swipe.distance = config.swipeDistance
        swipe.refractory = max(0.45, config.cooldown)
    }

    /// Simple controls replace the pointer modes. Presentation, Draw and Media keep their own gestures.
    private var isSimple: Bool { config.simple && [.mouse, .scroll, .window].contains(map.mode) }

    /// Tells the engine where the real cursor is, so that Trackpad style continues from there.
    func syncPointer(to p: CGPoint) { mapper.place(at: p) }
    func closeWheel() { wheelIsOpen = false; pinchBlocked = true }
    func openWheel() { wheelIsOpen = true; wheelOrigin = pointerRaw; pinchBlocked = true }
    private var pointerRaw = CGPoint.zero

    // MARK: - Frame

    func process(_ frame: HandFrame) -> EngineOutput {
        var out = EngineOutput()
        let now = frame.time
        if modeChanged { modeChanged = false; cancelAll(&out) }

        let hands = stabilizer.update(frame)
        out.feedback.hands = hands
        let good = hands.filter { $0.confidence >= config.minimumConfidence }
        guard let hand = good.first(where: { $0.side == config.preferredSide }) ?? good.first else {
            out.feedback.state = hands.isEmpty ? .searching : .paused
            if now - lastGood > grace { cancelAll(&out); resetTracking() }
            return out
        }
        lastGood = now
        out.feedback.primary = hand.side

        if let m = motion, now > m.t {
            palmSpeed += (hand.palmCenter.distance(to: m.p) / CGFloat(now - m.t) - palmSpeed) * 0.45
        }
        motion = (hand.palmCenter, now)
        out.feedback.speed = palmSpeed

        let reading = PoseClassifier.classify(hand, pinch: config.pinchThreshold)
        let confidence = reading.confidence * min(1, hand.confidence / 0.75)
        out.feedback.pose = PoseReading(pose: reading.pose, confidence: confidence)
        out.feedback.pinch = Double(clamp(1 - (hand.pinchRatio(.index) - config.pinchThreshold) / 0.7, 0, 1))
        settle(reading.pose, now)
        let pose = stablePose

        // The fist works in every state, so control can always be switched off and on again.
        let busy = pressPoint != nil || inking || grabbing || buttonIsDown
        toggleHold.duration = map.mode == .presentation || map.mode == .draw ? 1.6 : 0.7
        if toggleHold.update(pose == .fist && !busy && !wheelIsOpen && !isSimple, speed: palmSpeed, time: now) {
            isControlActive.toggle()
            cancelAll(&out)
            lastTrigger = now
            out.intents.append(.controlChanged(isControlActive))
        }
        if toggleHold.progress > 0.25 { out.feedback.hold = (isControlActive ? "Turning control off" : "Turning control on", toggleHold.progress) }
        out.feedback.state = isControlActive ? .active : .standby
        guard isControlActive else { return out }

        if awaitingAnswer { answer(pose, now, &out); return out }

        let raw = anchor.update(hand, lockBelow: config.pinchThreshold * 2, time: now)
        pointerRaw = raw
        if isSimple && !wheelIsOpen { simple(hand, raw, now, &out); return out }
        let index = pinch.update(ratio: hand.pinchRatio(.index), valid: PoseClassifier.isPinchShaped(hand, .index) && hand.pinchRatio(.index) <= hand.pinchRatio(.middle), time: now)
        let middle = middlePinch.update(ratio: hand.pinchRatio(.middle), valid: PoseClassifier.isPinchShaped(hand, .middle) && hand.pinchRatio(.middle) < hand.pinchRatio(.index), time: now)
        if !pinch.isDown && !middlePinch.isDown && index == .none { pinchBlocked = false }

        if wheelIsOpen { wheel(pose, index, raw, hand, now, &out); return out }
        if wheelHold.update(pose == map.wheelPose && !busy && !map.mode.reserved.contains(map.wheelPose), speed: palmSpeed, time: now) {
            cancelAll(&out)
            openWheel()
            lastTrigger = now
            out.intents.append(.wheelOpen)
            return out
        }
        if wheelHold.progress > 0.2 { out.feedback.hold = ("Command wheel", wheelHold.progress) }

        switch map.mode {
        case .mouse: mouse(hand, good, pose, index, middle, raw, now, &out)
        case .presentation: presentation(pose, index, raw, now, &out)
        case .draw: draw(hand, pose, index, raw, now, &out)
        case .media: media(hand, pose, now, &out)
        case .scroll:
            scroll(hand, pose, now, &out)
            if pose == .point || pose == .lShape || pinch.isDown || index != .none || middle != .none { steerAndClick(index, middle, raw, now, &out) } else { mapper.lift() }
        case .window: window(pose, index, middle, raw, now, &out)
        }
        discrete(hand, pose, busy, now, &out)
        return out
    }

    /// A pose counts only once it has been seen for a few frames in a row.
    private func settle(_ p: Pose, _ now: TimeInterval) {
        if p != candidate { candidate = p; candidateSince = now }
        if p == stablePose || now - candidateSince >= 0.07 { stablePose = p }
    }

    // MARK: - Simple controls

    private func simple(_ hand: Hand, _ raw: CGPoint, _ now: TimeInterval, _ out: inout EngineOutput) {
        // Only thumb and index finger matter for a click, whatever the other fingers do.
        let ratio = hand.pinchRatio(.index), shaped = EasyPinch.isShaped(hand)
        let edge = easyPinch.update(ratio: ratio, hand: hand, time: now)
        if !easyPinch.isDown && edge == .none { pinchBlocked = false }

        let index = hand.extension_(.index), middle = hand.extension_(.middle)
        pointing = pointing ? index > 0.35 && middle < 0.7 : index > 0.5 && middle < 0.5
        if !pointing { pointSince = nil } else if pointSince == nil { pointSince = now }

        // The cursor stops as soon as the fingers start to close, so the click lands where the user was looking.
        let closing = shaped && (ratio < config.pinchThreshold * 1.45 || easyPinch.closing > 0.16 && ratio < 0.75)
        if closing && !easyPinch.isDown { if frozenSince == nil { frozenSince = now } } else if !easyPinch.isDown && edge == .none { frozenSince = nil }
        if pointing || closing || easyPinch.isDown { out.feedback.closeness = Double(clamp((0.95 - ratio) / (0.95 - config.pinchThreshold), 0, 1)) }

        if edge == .began {
            wave.reset(); mapper.lift()
            guard !pinchBlocked else { return }
            // Closing the fingers already nudged the cursor a little. Go back to where it was just before.
            let before = (frozenSince ?? now) - 0.07
            let at = trail.last { $0.t <= before && $0.p.distance(to: pointer) < 0.05 }?.p ?? pointer
            click(at, now, &out)
            holdStart = (now, raw)
            return
        }
        if easyPinch.isDown {
            guard let start = holdStart else { return }
            if dragging {
                pointer = mapper.update(raw, time: now)
                out.intents.append(.move(pointer))
            } else if now - start.t < 0.3 { holdStart = (start.t, raw)          // the hand may still settle
            } else if raw.distance(to: start.raw) > 0.05 {                       // held and moved on purpose: drag
                dragging = true; buttonIsDown = true; mapper.lift()
                out.intents.append(.press(pointer, clicks: 1))
            }
            return
        }
        if edge == .ended {
            if dragging { out.intents.append(.release(pointer)) }
            dragging = false; buttonIsDown = false; holdStart = nil; frozenSince = nil
            mapper.lift(); anchor.reset(); wave.reset()
            pointSince = now                                                     // opening the fingers must not move the cursor
            return
        }
        if closing { mapper.lift(); return }

        if pointing {
            wave.reset()
            if now - pointSince! < 0.12 { mapper.lift(); anchor.reset(); return }
            pointer = mapper.update(raw, time: now)
            trail.append((now, pointer)); if trail.count > 30 { trail.removeFirst() }
            out.intents.append(.move(pointer))
            if config.dwellClick { dwell(now, &out) }
            return
        }
        mapper.lift(); anchor.reset(); dwellState = nil
        let dy = wave.update(hand, time: now)
        if dy != 0 { out.intents.append(.scroll(dx: 0, dy: -dy * 1400 * config.scrollSpeed * (config.naturalScroll ? 1 : -1))) }
    }

    /// A complete click at once. It does not wait for the fingers to open, and a drifting hand cannot turn it into a drag.
    private func click(_ p: CGPoint, _ now: TimeInterval, _ out: inout EngineOutput) {
        var count = 1, at = p
        if let l = lastClick, now - l.time < 0.7, l.point.distance(to: p) < 0.06 { count = min(l.count + 1, 3); at = l.point }
        lastClick = (now, at, count)
        pointer = at; mapper.place(at: at); trail = []
        out.intents += [.press(at, clicks: count), .release(at)]
    }

    /// Optional: clicks when the cursor rests on one spot for a second. It has to move away before the next click.
    private func dwell(_ now: TimeInterval, _ out: inout EngineOutput) {
        guard var d = dwellState else { dwellState = (pointer, now, false); return }
        if pointer.distance(to: d.at) > (d.done ? 0.03 : 0.012) { d = (pointer, now, false) }
        let progress = (now - d.since - 0.2) / 0.9
        if !d.done && progress > 0 { out.feedback.hold = ("Click", min(progress, 1)) }
        if !d.done && progress >= 1 { d.done = true; click(d.at, now, &out); d.at = pointer }
        dwellState = d
    }

    // MARK: - Modes

    private func mouse(_ hand: Hand, _ good: [Hand], _ pose: Pose, _ index: PinchDetector.Edge, _ middle: PinchDetector.Edge, _ raw: CGPoint, _ now: TimeInterval, _ out: inout EngineOutput) {
        // Two hands pinching and moving apart or together
        if let other = good.first(where: { $0.side != hand.side }) {
            _ = otherPinch.update(ratio: other.pinchRatio(.index), valid: PoseClassifier.isPinchShaped(other, .index), time: now)
            if pinch.isDown && otherPinch.isDown {
                releaseButton(&out); pinchBlocked = true
                let n = twoHandZoom.update(hand.palmCenter.distance(to: other.palmCenter), active: true, calm: true, time: now)
                if n != 0 { out.intents.append(.zoom(n)) }
                return
            }
        } else { otherPinch.reset() }
        twoHandZoom.reset()

        // Thumb, index and middle: spread to zoom in, close to zoom out
        let others = max(hand.extension_(.ring), hand.extension_(.little)) < 0.5
        let holdsGrip = zoomGrip.isEngaged ? others && min(hand.extension_(.index), hand.extension_(.middle)) > 0.25 : pose == .tripod
        if holdsGrip && pressPoint == nil {
            let tips = hand[.indexTip].lerp(to: hand[.middleTip], 0.5)
            let n = zoomGrip.update(tips.distance(to: hand[.thumbTip]) / hand.scale, active: true, calm: palmSpeed < 0.4, time: now)
            if n != 0 { out.intents.append(.zoom(n)) }
            if zoomGrip.isEngaged { pinchBlocked = true; mapper.lift(); endScroll(); return }
        } else { zoomGrip.reset() }

        scroll(hand, pose, now, &out)
        if [.point, .lShape, .pinch, .middlePinch].contains(pose) || pinch.isDown || pressPoint != nil || index != .none || middle != .none {
            steerAndClick(index, middle, raw, now, &out)
        } else { mapper.lift() }
    }

    /// Moves the pointer. A pinch presses the button, and the pointer stays put until the hand clearly moves.
    private func steerAndClick(_ index: PinchDetector.Edge, _ middle: PinchDetector.Edge, _ raw: CGPoint, _ now: TimeInterval, _ out: inout EngineOutput) {
        let p = mapper.update(raw, time: now)
        if let start = pressPoint {
            if !dragging, start.distance(to: p) > 0.022 { dragging = true }
            if dragging { pointer = p; out.intents.append(.move(p)) }
            if index == .ended || !pinch.isDown {
                out.intents.append(.release(dragging ? p : start))
                pressPoint = nil; dragging = false; buttonIsDown = false
            }
            return
        }
        if index == .began && !pinchBlocked {
            var count = 1, at = pointer
            if let l = lastClick, now - l.time < 0.7, l.point.distance(to: pointer) < 0.05 { count = min(l.count + 1, 3); at = l.point }
            lastClick = (now, at, count)
            pressPoint = at; dragging = false; buttonIsDown = true
            out.intents.append(.press(at, clicks: count))
            return
        }
        if middle == .began && !pinchBlocked { out.intents.append(.rightClick(pointer)); return }
        if pinch.isDown || middlePinch.isDown { return }
        pointer = p
        out.intents.append(.move(p))
    }

    private func scroll(_ hand: Hand, _ pose: Pose, _ now: TimeInterval, _ out: inout EngineOutput) {
        guard pose == .twoFingers, pressPoint == nil else { endScroll(); return }
        let p = scrollFilter.filter(hand[.indexTip].lerp(to: hand[.middleTip], 0.5), at: now)
        defer { scrollLast = p }
        guard let l = scrollLast else { return }
        let v = scrollFilter.speed
        guard v > 0.07 else { scrollAxis = nil; return }       // a hand at rest does not scroll
        let d = p - l
        if scrollAxis == nil { scrollAxis = abs(d.y) >= abs(d.x) }
        let gain = 1900 * config.scrollSpeed * (0.6 + min(v, 3) * 0.9) * (config.naturalScroll ? 1 : -1)
        out.intents.append(scrollAxis! ? .scroll(dx: 0, dy: d.y * gain) : .scroll(dx: d.x * gain, dy: 0))
    }
    private func endScroll() { scrollLast = nil; scrollAxis = nil; scrollFilter.reset() }

    private func presentation(_ pose: Pose, _ index: PinchDetector.Edge, _ raw: CGPoint, _ now: TimeInterval, _ out: inout EngineOutput) {
        ink(index, raw, now, &out)
        if !inking, pose == .point || pose == .lShape, !pinch.isDown {
            lasering = true
            out.intents.append(.laser(pointer))
        } else if lasering { lasering = false; out.intents.append(.laserOff) }
        if fistErase.update(pose == .fist, time: now) { out.intents.append(.eraseAll) }
    }

    private func draw(_ hand: Hand, _ pose: Pose, _ index: PinchDetector.Edge, _ raw: CGPoint, _ now: TimeInterval, _ out: inout EngineOutput) {
        ink(index, raw, now, &out)
        if !inking, pose == .point || pose == .lShape { out.intents.append(.brush(pointer)) }
        if fistErase.update(pose == .fist, speed: 0, time: now) { erasing = true }
        if pose != .fist { erasing = false }
        if erasing {
            pointer = mapper.absolute(hand[.middleMCP])
            out.intents.append(.erase(pointer))
        }
        if brushHold.update(pose == .peace && !inking, speed: palmSpeed, time: now) {
            out.intents.append(.brushMenu)
            openWheel()
            lastTrigger = now
        }
        if brushHold.progress > 0.2 { out.feedback.hold = ("Brush menu", brushHold.progress) }
    }

    private func ink(_ index: PinchDetector.Edge, _ raw: CGPoint, _ now: TimeInterval, _ out: inout EngineOutput) {
        let steering = inking || index != .none || pinch.isDown || stablePose == .point || stablePose == .lShape
        guard steering else { mapper.lift(); return }
        pointer = mapper.update(raw, time: now)
        if index == .began && !pinchBlocked { inking = true; out.intents.append(.inkBegin(pointer)) }
        else if inking && (index == .ended || !pinch.isDown) { inking = false; out.intents.append(.inkEnd) }
        else if inking { out.intents.append(.inkMove(pointer)) }
    }

    private func media(_ hand: Hand, _ pose: Pose, _ now: TimeInterval, _ out: inout EngineOutput) {
        let calm = palmSpeed < 0.25, height = -hand.palmCenter.y
        // Turning the hand past a half circle must not jump, so the rotation is accumulated.
        let r = hand.roll
        roll = roll.map { (r, $0.total + wrapAngle(r - $0.last)) } ?? (r, 0)
        if palmSpeed > swipe.speed * 0.9 { volume.reset() }
        let steps: [(Adjustable, Int)] = [
            (.volume, volume.update(height, active: pose == .openPalm || pose == .four, calm: calm, time: now)),
            (.brightness, brightness.update(height, active: pose == .twoFingers || pose == .peace, calm: calm, time: now)),
            (.playback, playback.update(roll!.total, active: pose == .lShape, calm: calm, time: now)),
        ]
        for (what, n) in steps where n != 0 { out.intents.append(.adjust(what, n)) }
        if playHold.update(pinch.isDown && !pinchBlocked, speed: palmSpeed, time: now), now - lastTrigger > config.cooldown {
            lastTrigger = now; pinchBlocked = true
            out.intents.append(.run(.playPause, .pose(.pinch)))
        }
        if playHold.progress > 0.1 { out.feedback.hold = ("Play or pause", playHold.progress) }
    }

    /// A short pinch clicks. A pinch that moves takes hold of the window under the pointer.
    private func window(_ pose: Pose, _ index: PinchDetector.Edge, _ middle: PinchDetector.Edge, _ raw: CGPoint, _ now: TimeInterval, _ out: inout EngineOutput) {
        guard pose == .point || pose == .lShape || pinch.isDown || index != .none || middle != .none || grabbing || pressPoint != nil else { mapper.lift(); return }
        let p = mapper.update(raw, time: now)
        if let start = pressPoint {
            if !grabbing, start.distance(to: p) > 0.025 { grabbing = true; out.intents.append(.grab(start)) }
            if index == .ended || !pinch.isDown {
                if grabbing { out.intents.append(.drop(p)) }
                else { out.intents += [.press(start, clicks: 1), .release(start)] }
                pressPoint = nil; grabbing = false
            } else if grabbing { pointer = p; out.intents += [.move(p), .drag(p)] }
        } else if index == .began && !pinchBlocked { pressPoint = pointer
        } else if middle == .began && !pinchBlocked { out.intents.append(.rightClick(pointer))
        } else if !pinch.isDown && !middlePinch.isDown { pointer = p; out.intents.append(.move(p)) }
    }

    // MARK: - Discrete gestures

    private func discrete(_ hand: Hand, _ pose: Pose, _ busy: Bool, _ now: TimeInterval, _ out: inout EngineOutput) {
        let ready = !busy && !pinch.isDown && now - lastTrigger > config.cooldown

        // Swipes need an open hand or exactly three fingers. The finger count is a vote over recent frames.
        let up = [Finger.index, .middle, .ring, .little].filter { hand.extension_($0) > 0.5 }.count
        tipCounts.append(up); if tipCounts.count > 7 { tipCounts.removeFirst() }
        let open = tipCounts.filter { $0 == 4 }.count, three = tipCounts.filter { $0 == 3 }.count
        if let d = swipe.update(hand.palmCenter, valid: up >= 3 && !pinch.isDown && !busy, time: now), ready {
            let t: Trigger = three > open ? .swipe3(d) : .swipe(d)
            if let a = map.action(for: t) { fire(.run(a, t), now, &out); return }
        }

        for p in Pose.bindable {
            guard let a = map.action(for: .pose(p)) else { continue }
            var h = poseHolds[p] ?? HoldDetector(config.poseHold)
            h.duration = a == .clearInk ? 1 : config.poseHold
            let done = h.update(pose == p && !busy, speed: palmSpeed, time: now)
            if h.progress > 0.2 { out.feedback.hold = (a.title, h.progress) }
            poseHolds[p] = h
            if done && ready { fire(.run(a, .pose(p)), now, &out); return }
        }

        // Custom gestures come last. The best recorded match must also beat the runner-up.
        let shape = hand.normalized
        var scored: [(CustomGesture, Double)] = []
        for g in customGestures where g.isEnabled {
            switch g.source {
            case .pose(let p):
                let free = !map.mode.reserved.contains(p) && p != map.wheelPose && map.action(for: .pose(p)) == nil
                scored.append((g, free && pose == p ? out.feedback.pose.confidence : 0))
            case .recorded(let r): scored.append((g, r.score(shape)))
            }
        }
        scored.sort { $0.1 > $1.1 }
        for (i, (g, s)) in scored.enumerated() {
            var h = customHolds[g.id] ?? HoldDetector(g.holdTime)
            h.duration = g.holdTime
            let clear = scored.count < 2 || s - scored[1].1 > 0.05
            let done = h.update(i == 0 && s >= g.threshold && clear && !busy && !pinch.isDown, speed: palmSpeed, time: now)
            if h.progress > 0.2 { out.feedback.hold = (g.name, h.progress) }
            customHolds[g.id] = h
            if done && ready { fire(.custom(g.id), now, &out); return }
        }
    }

    private func fire(_ i: Intent, _ now: TimeInterval, _ out: inout EngineOutput) { lastTrigger = now; out.intents.append(i) }

    private func answer(_ pose: Pose, _ now: TimeInterval, _ out: inout EngineOutput) {
        if answerYes.update(pose == .thumbsUp, speed: palmSpeed, time: now) { fire(.answer(true), now, &out) }
        if answerNo.update(pose == .thumbsDown || pose == .openPalm, speed: palmSpeed, time: now) { fire(.answer(false), now, &out) }
        if answerYes.progress > 0 { out.feedback.hold = ("Confirm", answerYes.progress) }
        if answerNo.progress > 0 { out.feedback.hold = ("Cancel", answerNo.progress) }
    }

    private func wheel(_ pose: Pose, _ index: PinchDetector.Edge, _ raw: CGPoint, _ hand: Hand, _ now: TimeInterval, _ out: inout EngineOutput) {
        if !pinch.isDown { out.intents.append(.wheelMove((raw - wheelOrigin) * (1 / hand.scale))) }
        if index == .began && !pinchBlocked { pinchBlocked = true; lastTrigger = now; out.intents.append(.wheelSelect); return }
        if wheelExit.update(pose == .openPalm || pose == .fist, speed: palmSpeed, time: now) {
            closeWheel(); lastTrigger = now
            out.intents.append(.wheelClose)
        }
    }

    // MARK: - Letting go

    private func releaseButton(_ out: inout EngineOutput) {
        if buttonIsDown { out.intents.append(.release(pointer)) }
        buttonIsDown = false; pressPoint = nil; dragging = false
    }

    /// Ends everything that is in progress. Runs when the hand is lost, the mode changes or control is switched off.
    private func cancelAll(_ out: inout EngineOutput) {
        if grabbing { out.intents.append(.drop(pointer)); grabbing = false }
        releaseButton(&out)
        if inking { out.intents.append(.inkEnd); inking = false }
        if lasering { out.intents.append(.laserOff); lasering = false }
        erasing = false; pinchBlocked = true
        endScroll(); mapper.lift(); wave.reset(); pointing = false; pointSince = nil
        easyPinch.reset(); frozenSince = nil; holdStart = nil; trail = []; dwellState = nil
        volume.reset(); brightness.reset(); playback.reset(); zoomGrip.reset(); twoHandZoom.reset()
        poseHolds = [:]; customHolds = [:]
        wheelHold.reset(); brushHold.reset(); fistErase.reset(); playHold.reset()
    }

    /// Forgets all history after the hand was lost, so tracking recovers cleanly.
    private func resetTracking() {
        anchor.reset(); pinch.reset(); middlePinch.reset(); otherPinch.reset(); swipe.reset()
        toggleHold.reset(); wheelExit.reset(); answerYes.reset(); answerNo.reset()
        stablePose = .none; candidate = .none; motion = nil; palmSpeed = 0; roll = nil; tipCounts = []
    }

    /// Ends every action in progress at once. Used by the emergency shortcut and when tracking stops.
    func stopEverything() -> [Intent] {
        var out = EngineOutput()
        cancelAll(&out); resetTracking(); stabilizer.reset()
        wheelIsOpen = false; awaitingAnswer = false
        return out.intents
    }
}
