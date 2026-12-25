import XCTest

final class EngineTests: XCTestCase {
    // MARK: Pointer and clicks

    func testPointMovesThePointer() {
        let s = Sim(); s.hold(.point, 0.4); s.clear()
        s.hold(.point, 0.5, moveBy: CGPoint(x: 0.2, y: 0))
        s.hold(.point, 0.3)
        XCTAssertEqual(s.moves.last!.x - s.moves.first!.x, 0.2, accuracy: 0.05)
    }

    func testPinchClicksExactlyOnceAndDoesNotNudgeThePointer() {
        let s = Sim(); s.hold(.point, 0.5)
        let before = s.moves.last!; s.clear()
        s.pinch()
        s.hold(.point, 0.4)
        XCTAssertEqual(s.presses, [1]); XCTAssertEqual(s.releases, 1)
        guard case .press(let p, _)? = s.intents.first(where: { if case .press = $0 { return true } else { return false } }) else { return XCTFail() }
        XCTAssertLessThan(p.distance(to: before), 0.04)
    }

    func testDoublePinchIsADoubleClick() {
        let s = Sim(); s.hold(.point, 0.5); s.clear()
        s.pinch(hold: 0.04); s.pinch(hold: 0.04)
        XCTAssertEqual(s.presses, [1, 2]); XCTAssertEqual(s.releases, 2)
    }

    func testTwoSlowPinchesAreTwoSingleClicks() {
        let s = Sim(); s.hold(.point, 0.5); s.clear()
        s.pinch(); s.hold(.point, 0.8); s.pinch()
        XCTAssertEqual(s.presses, [1, 1])
    }

    func testMiddlePinchIsARightClick() {
        let s = Sim(); s.hold(.point, 0.5); s.clear()
        s.pinch(.middle)
        XCTAssertEqual(s.intents.filter { if case .rightClick = $0 { return true } else { return false } }.count, 1)
        XCTAssertTrue(s.presses.isEmpty)
    }

    func testHeldPinchDrags() {
        let s = Sim(); s.hold(.point, 0.5); s.clear()
        s.pinch(hold: 0.6, moveBy: CGPoint(x: 0.25, y: 0.05))
        XCTAssertEqual(s.presses, [1]); XCTAssertEqual(s.releases, 1)
        let press = s.intents.firstIndex { if case .press = $0 { return true } else { return false } }!
        let release = s.intents.firstIndex { if case .release = $0 { return true } else { return false } }!
        let dragged = s.intents[press..<release].filter { if case .move = $0 { return true } else { return false } }
        XCTAssertGreaterThan(dragged.count, 8)
    }

    func testOpenPalmPausesThePointer() {
        let s = Sim(); s.hold(.point, 0.5); s.hold(.openPalm, 0.2); s.clear()
        s.hold(.openPalm, 0.6, moveBy: CGPoint(x: 0.1, y: 0))
        XCTAssertTrue(s.moves.isEmpty)
    }

    func testTrackpadStyleContinuesWhereItLeftOff() {
        let s = Sim(); s.engine.config.mapper.style = .relative
        s.hold(.point, 0.5); s.hold(.point, 0.4, moveBy: CGPoint(x: 0.1, y: 0)); s.hold(.point, 0.2)
        let end = s.moves.last!
        s.hold(.openPalm, 0.5, moveBy: CGPoint(x: -0.2, y: 0)); s.clear()
        s.hold(.point, 0.4)
        XCTAssertLessThan(s.moves.last!.distance(to: end), 0.06)
    }

    func testPrecisionModeSlowsThePointer() {
        func travel(_ precise: Bool) -> CGFloat {
            let s = Sim(); s.engine.config.mapper.precision = precise
            s.hold(.point, 0.5); let a = s.moves.last!
            s.hold(.point, 0.6, moveBy: CGPoint(x: 0.2, y: 0)); s.hold(.point, 0.2)
            return s.moves.last!.x - a.x
        }
        XCTAssertLessThan(travel(true), travel(false) * 0.45)
    }

    // MARK: Safety

    func testLosingTheHandReleasesTheButton() {
        let s = Sim(); s.hold(.point, 0.5)
        for a in stride(from: 0.2, through: 1.0, by: 0.2) { s.hold(s.pinching(.index, a), 0.034) }
        s.hold(s.pinching(.index, 1), 0.2); s.clear()
        s.nothing(0.5)
        XCTAssertEqual(s.releases, 1)
        XCTAssertEqual(s.feedback.state, .searching)
    }

    func testOneMissingFrameDoesNotBreakADrag() {
        let s = Sim(); s.hold(.point, 0.5)
        for a in stride(from: 0.2, through: 1.0, by: 0.2) { s.hold(s.pinching(.index, a), 0.034) }
        s.hold(s.pinching(.index, 1), 0.2); s.clear()
        s.nothing(0.07); s.hold(s.pinching(.index, 1), 0.2)
        XCTAssertEqual(s.releases, 0)
    }

    func testLowConfidencePausesEverything() {
        let s = Sim(); s.hold(.point, 0.5); s.nothing(0.5); s.clear()
        s.hold(.point, 0.5, moveBy: CGPoint(x: 0.2, y: 0), confidence: 0.2)
        s.hold(s.pinching(.index, 1), 0.3, confidence: 0.2)
        XCTAssertTrue(s.intents.isEmpty)
        XCTAssertEqual(s.feedback.state, .paused)
    }

    func testFistTogglesControlOnceAndStandbyIgnoresGestures() {
        let s = Sim(); s.hold(.point, 0.5); s.clear()
        s.hold(.fist, 2)
        XCTAssertEqual(s.intents.filter { $0 == .controlChanged(false) }.count, 1)
        XCTAssertFalse(s.engine.isControlActive)
        s.clear(); s.hold(.point, 0.5, moveBy: CGPoint(x: 0.2, y: 0)); s.pinch()
        XCTAssertTrue(s.intents.isEmpty)
        s.hold(.fist, 1)
        XCTAssertTrue(s.engine.isControlActive)
    }

    func testAShortOrMovingFistDoesNotToggle() {
        let s = Sim(); s.hold(.point, 0.5)
        s.hold(.fist, 0.4); s.hold(.point, 0.3)
        XCTAssertTrue(s.engine.isControlActive)
        s.hold(.fist, 0.6, moveBy: CGPoint(x: 0.5, y: 0)); s.hold(.point, 0.2)
        XCTAssertTrue(s.engine.isControlActive)
    }

    func testAnswersNeedADeliberateThumb() {
        let s = Sim(); s.engine.awaitingAnswer = true
        s.hold(.thumbsUp, 0.3); s.hold(.point, 0.3)
        XCTAssertTrue(s.intents.isEmpty)
        s.hold(.thumbsUp, 1.5)
        XCTAssertEqual(s.intents, [.answer(true)])
    }

    // MARK: Scrolling and zooming

    func testTwoFingersScrollAndStopWithTheHand() {
        let s = Sim(); s.hold(.twoFingers, 0.4); s.clear()
        s.hold(.twoFingers, 0.5, moveBy: CGPoint(x: 0, y: -0.25))
        XCTAssertLessThan(s.scrollY, -200)
        s.hold(.twoFingers, 0.5); s.clear()
        s.hold(.twoFingers, 0.6)
        XCTAssertEqual(s.scrollY, 0, accuracy: 0.5)
        XCTAssertTrue(s.presses.isEmpty)
    }

    func testFasterHandsScrollFurther() {
        func amount(_ seconds: Double) -> CGFloat {
            let s = Sim(.scroll); s.hold(.twoFingers, 0.4); s.clear()
            s.hold(.twoFingers, seconds, moveBy: CGPoint(x: 0, y: 0.15)); return s.scrollY
        }
        XCTAssertGreaterThan(amount(0.2), amount(0.9) * 1.2)
    }

    func testHorizontalScroll() {
        let s = Sim(); s.hold(.twoFingers, 0.4); s.clear()
        s.hold(.twoFingers, 0.5, moveBy: CGPoint(x: 0.25, y: 0.01))
        let x = s.intents.reduce(CGFloat(0)) { if case .scroll(let dx, _) = $1 { return $0 + dx } else { return $0 } }
        XCTAssertGreaterThan(x, 200)
        XCTAssertEqual(s.scrollY, 0, accuracy: 20)
    }

    func testSpreadingZoomsInAndClosingZoomsOutWithoutClicking() {
        func grip(_ g: CGFloat) -> SyntheticHand { SyntheticHand(curl: [0, 0, 0, 1, 1], spread: 0.4, tripodGap: g) }
        let s = Sim(); s.hold(grip(0.8), 0.7); s.clear()
        for g in stride(from: 0.8, through: 1.3, by: 0.05) { s.hold(grip(g), 0.034) }
        s.hold(grip(1.3), 0.2)
        XCTAssertGreaterThanOrEqual(s.zooms, 2)
        s.clear()
        for g in stride(from: 1.3, through: 0.6, by: -0.05) { s.hold(grip(g), 0.034) }
        s.hold(grip(0.6), 0.2)
        XCTAssertLessThanOrEqual(s.zooms, -2)
        XCTAssertTrue(s.presses.isEmpty)
    }

    func testTwoHandZoom() {
        let s = Sim(), l = CGPoint(x: 0.6, y: 0.7), r = CGPoint(x: 1.1, y: 0.7)
        func both(_ gap: CGFloat, _ seconds: Double) {
            for _ in 0..<Int(seconds * 30) {
                s.feed([s.hand(.pose(.pinch), at: r + CGPoint(x: gap, y: 0)), s.hand(.pose(.pinch), side: .left, at: l - CGPoint(x: gap, y: 0))])
            }
        }
        both(0, 0.5)
        for g in stride(from: 0.0, through: 0.2, by: 0.02) { both(g, 0.034) }
        both(0.2, 0.2)
        XCTAssertGreaterThanOrEqual(s.zooms, 2)
        XCTAssertEqual(s.presses.count, s.releases)
    }

    // MARK: Swipes and modes

    func testSwipeRightAdvancesOneSlideAndTheReturnStrokeDoesNothing() {
        let s = Sim(.presentation); s.at = CGPoint(x: 0.6, y: 0.7)
        s.hold(.openPalm, 0.4); s.clear()
        s.hold(.openPalm, 0.25, moveBy: CGPoint(x: 0.55, y: 0.02))
        s.hold(.openPalm, 0.1)
        s.hold(.openPalm, 0.3, moveBy: CGPoint(x: -0.55, y: 0))
        s.hold(.openPalm, 0.6)
        XCTAssertEqual(s.actions, [.nextSlide])
        s.hold(.openPalm, 0.25, moveBy: CGPoint(x: -0.4, y: 0)); s.hold(.openPalm, 0.2)
        XCTAssertEqual(s.actions, [.nextSlide, .previousSlide])
    }

    func testSlowMovementIsNotASwipe() {
        let s = Sim(.presentation); s.at = CGPoint(x: 0.5, y: 0.7); s.hold(.openPalm, 0.4); s.clear()
        s.hold(.openPalm, 2, moveBy: CGPoint(x: 0.7, y: 0))
        XCTAssertTrue(s.actions.isEmpty)
    }

    func testPresentationLaserInkAndErase() {
        let s = Sim(.presentation); s.hold(.point, 0.5)
        XCTAssertTrue(s.intents.contains { if case .laser = $0 { return true } else { return false } })
        s.clear(); s.pinch(hold: 0.5, moveBy: CGPoint(x: 0.2, y: 0))
        XCTAssertEqual(s.intents.filter { if case .inkBegin = $0 { return true } else { return false } }.count, 1)
        XCTAssertEqual(s.intents.filter { $0 == .inkEnd }.count, 1)
        s.hold(.point, 0.3); s.clear(); s.hold(.fist, 0.8)
        XCTAssertEqual(s.intents.filter { $0 == .eraseAll }.count, 1)
        XCTAssertTrue(s.engine.isControlActive, "a short fist erases and must not switch control off")
    }

    func testDrawingErasingAndBrushMenu() {
        let s = Sim(.draw); s.hold(.point, 0.4); s.pinch(hold: 0.5, moveBy: CGPoint(x: 0.2, y: 0))
        XCTAssertTrue(s.intents.contains { if case .inkMove = $0 { return true } else { return false } })
        s.clear(); s.hold(.fist, 0.9, moveBy: CGPoint(x: 0.5, y: 0))
        XCTAssertTrue(s.intents.contains { if case .erase = $0 { return true } else { return false } })
        s.hold(.point, 0.3); s.clear(); s.hold(.peace, 1)
        XCTAssertEqual(s.intents.filter { $0 == .brushMenu }.count, 1)
    }

    func testMediaVolumeBrightnessPlaybackAndPlay() {
        let s = Sim(.media); s.hold(.openPalm, 0.6); s.clear()
        s.hold(.openPalm, 0.8, moveBy: CGPoint(x: 0, y: -0.15)); s.hold(.openPalm, 0.2)
        XCTAssertGreaterThanOrEqual(s.adjusted(.volume), 4)
        s.hold(.twoFingers, 0.6); s.clear()
        s.hold(.twoFingers, 0.8, moveBy: CGPoint(x: 0, y: 0.15)); s.hold(.twoFingers, 0.2)
        XCTAssertLessThanOrEqual(s.adjusted(.brightness), -2)
        s.hold(.lShape, 0.6); s.clear()
        for a in stride(from: 0.0, through: 0.8, by: 0.04) { var h = SyntheticHand.pose(.lShape); h.roll = a; s.hold(h, 0.034) }
        XCTAssertGreaterThanOrEqual(s.adjusted(.playback), 2)
        s.hold(.point, 0.6); s.clear(); s.pinch(hold: 0.8)
        XCTAssertEqual(s.actions, [.playPause])
        s.hold(.point, 0.7); s.clear(); s.pinch(hold: 0.04); s.hold(.point, 0.5)
        XCTAssertTrue(s.actions.isEmpty, "a quick pinch is not deliberate")
    }

    func testWindowModeClicksOnATapAndGrabsOnADrag() {
        let s = Sim(.window); s.hold(.point, 0.5); s.clear(); s.pinch()
        XCTAssertEqual(s.presses, [1]); XCTAssertEqual(s.releases, 1)
        s.hold(.point, 0.5); s.clear(); s.pinch(hold: 0.6, moveBy: CGPoint(x: 0.3, y: 0))
        XCTAssertTrue(s.presses.isEmpty)
        XCTAssertEqual(s.intents.filter { if case .grab = $0 { return true } else { return false } }.count, 1)
        XCTAssertEqual(s.intents.filter { if case .drop = $0 { return true } else { return false } }.count, 1)
    }

    func testThreeFingerSwipeIsDifferentFromAnOpenSwipe() {
        let s = Sim(.window); s.at = CGPoint(x: 0.6, y: 0.7); s.hold(.three, 0.3); s.clear()
        s.hold(.three, 0.25, moveBy: CGPoint(x: 0.55, y: 0)); s.hold(.three, 0.2)
        XCTAssertEqual(s.actions, [.nextDesktop])
    }

    func testChangingModeMidStrokeEndsTheStroke() {
        let s = Sim(.draw); s.hold(.point, 0.4)
        for a in stride(from: 0.2, through: 1.0, by: 0.2) { s.hold(s.pinching(.index, a), 0.034) }
        s.hold(s.pinching(.index, 1), 0.2); s.clear()
        s.engine.map = GestureMap(mode: .mouse)
        s.hold(s.pinching(.index, 1), 0.3)
        XCTAssertEqual(s.intents.filter { $0 == .inkEnd }.count, 1)
        XCTAssertTrue(s.presses.isEmpty, "the same pinch must not also click")
    }

    // MARK: Wheel and custom gestures

    func testWheelOpensSelectsOnceAndDoesNotClickThrough() {
        let s = Sim(); s.hold(.horns, 0.9)
        XCTAssertEqual(s.intents.filter { $0 == .wheelOpen }.count, 1)
        s.hold(.point, 0.3); s.clear(); s.pinch()
        XCTAssertEqual(s.intents.filter { $0 == .wheelSelect }.count, 1)
        XCTAssertTrue(s.presses.isEmpty)
        s.hold(.openPalm, 0.9)
        XCTAssertEqual(s.intents.filter { $0 == .wheelClose }.count, 1)
    }

    func testWheelSlices() {
        XCTAssertNil(WheelSelector.index(offset: CGPoint(x: 0.1, y: 0), count: 8, current: nil))
        XCTAssertEqual(WheelSelector.index(offset: CGPoint(x: 0, y: -1), count: 11, current: nil), 0)
        XCTAssertEqual(WheelSelector.index(offset: CGPoint(x: 1, y: 0), count: 8, current: nil), 2)
        XCTAssertEqual(WheelSelector.index(offset: CGPoint(x: -1, y: 0), count: 8, current: nil), 6)
    }

    func testCustomGestureFiresOncePerHold() {
        let s = Sim(); s.engine.customGestures = CustomGesture.defaults
        s.hold(.peace, 2)
        XCTAssertEqual(s.intents.filter { $0 == .custom(s.engine.customGestures[0].id) }.count, 1)
        s.clear(); s.hold(.point, 0.8); s.hold(.peace, 0.4); s.hold(.point, 0.3)
        XCTAssertFalse(s.intents.contains(.custom(s.engine.customGestures[0].id)))
    }

    func testRecordedGestureMatchesItselfAndNotOthers() {
        let odd = SyntheticHand(curl: [0, 1, 0, 0, 0])
        let samples = (0..<20).map { _ in odd.hand(at: CGPoint(x: 0.5, y: 0.8), size: 0.25).normalized }
        let shape = RecordedShape(samples: samples)!
        let g = CustomGesture(name: "Odd", source: .recorded(shape), action: .playPause)
        let s = Sim(); s.engine.customGestures = [g]
        s.hold(odd, 1.5)
        XCTAssertTrue(s.intents.contains(.custom(g.id)))
        for p in [Pose.fist, .openPalm, .peace, .point, .horns, .thumbsUp] {
            XCTAssertLessThan(shape.score(SyntheticHand.pose(p).hand(at: CGPoint(x: 0.5, y: 0.8), size: 0.2).normalized), 0.65, "\(p)")
        }
    }

    func testBindingPriorityAndReservedPoses() {
        var m = GestureMap(mode: .window, modeBindings: [.pose(.thumbsUp): .maximize], globalBindings: [.pose(.thumbsUp): .confirm, .pose(.peace): .spotlight])
        XCTAssertEqual(m.action(for: .pose(.thumbsUp)), .maximize)
        XCTAssertEqual(m.action(for: .pose(.peace)), .spotlight)
        m.profileBindings = [.pose(.thumbsUp): .minimize, .pose(.peace): .none]
        XCTAssertEqual(m.action(for: .pose(.thumbsUp)), .minimize)
        XCTAssertNil(m.action(for: .pose(.peace)))
        m.modeBindings[.pose(.fist)] = .closeWindow
        XCTAssertNil(m.action(for: .pose(.fist)), "a mode's own controls cannot be overridden")
    }

    func testDefaultBindingsNeverUseReservedPoses() {
        for m in Mode.allCases { for t in DefaultBindings.forMode(m).keys { if case .pose(let p) = t { XCTAssertFalse(m.reserved.contains(p)) } } }
    }

    func testRestingHandDoesNothing() {
        for mode in Mode.allCases {
            let s = Sim(mode); s.engine.customGestures = CustomGesture.defaults
            let rest = SyntheticHand(curl: [0.5, 0.45, 0.5, 0.55, 0.6])
            s.hold(rest, 3, moveBy: CGPoint(x: 0.05, y: 0.03))
            let commands = s.intents.filter { if case .move = $0 { return false }; if case .laser = $0 { return false }; if case .brush = $0 { return false }; return true }
            XCTAssertTrue(commands.isEmpty, "\(mode): \(commands.prefix(3))")
        }
    }

    func testEngineIsFast() {
        let s = Sim(); let start = Date()
        s.hold(.point, 100)
        XCTAssertLessThan(Date().timeIntervalSince(start) / 3000, 0.001, "each frame must cost well under a millisecond")
    }

    // MARK: Simple controls

    private func simpleSim() -> Sim { let s = Sim(); s.engine.config = Preferences().engineConfig(); return s }

    func testSimpleOneFingerMovesCalmly() {
        let s = simpleSim(); s.hold(.point, 0.5); let a = s.moves.last!
        s.hold(.point, 1, moveBy: CGPoint(x: 0.2, y: 0)); s.hold(.point, 0.3)
        let d = s.moves.last!.x - a.x
        XCTAssertGreaterThan(d, 0.08); XCTAssertLessThan(d, 0.18, "slower than the hand")
        s.hold(.fist, 0.5, moveBy: CGPoint(x: -0.3, y: 0)); let b = s.moves.last!; s.clear()
        s.hold(.point, 0.4)
        XCTAssertLessThan(s.moves.last!.distance(to: b), 0.05, "closing the hand repositions without moving the cursor")
    }
    func testSimplePinchClicksWithOtherFingersOpenOrClosed() {
        for open in [false, true] {
            let s = simpleSim(); s.hold(.point, 0.5); s.clear()
            for a in [0.3, 0.6, 1.0, 1.0, 1.0, 1.0, 0.6, 0.3] {
                var h = s.pinching(.index, a); if open { h.curl = [0, 0, 1 - a, 1 - a, 1 - a] }
                s.hold(h, 0.034)
            }
            s.hold(.point, 0.5)
            XCTAssertEqual(s.presses, [1], "open \(open)"); XCTAssertEqual(s.releases, 1); XCTAssertEqual(s.scrollY, 0)
        }
    }
    func testSimpleWaveScrollsOneWayAndIgnoresTheReturn() {
        for pose in [Pose.openPalm, .twoFingers, .peace, .three, .four] {
            let s = simpleSim(); s.hold(pose, 0.5); s.clear()
            for _ in 0..<3 { s.hold(pose, 0.25, moveBy: CGPoint(x: 0, y: 0.2)); s.hold(pose, 0.25, moveBy: CGPoint(x: 0, y: -0.2)) }
            XCTAssertLessThan(s.scrollY, -500, "\(pose): waving down goes down")
            XCTAssertFalse(s.intents.contains { if case .scroll(_, let y) = $0 { return y > 0 } else { return false } })
            s.hold(pose, 0.7); s.clear()
            s.hold(pose, 0.25, moveBy: CGPoint(x: 0, y: -0.2))
            XCTAssertGreaterThan(s.scrollY, 100, "\(pose): waving up goes up")
            XCTAssertTrue(s.presses.isEmpty && s.moves.isEmpty)
        }
    }
    func testSimpleIgnoresEverythingElse() {
        let s = simpleSim()
        for p in [Pose.fist, .horns, .thumbsUp, .thumbsDown, .peace, .three, .call, .openPalm] { s.hold(p, 2) }
        let other = s.intents.filter { if case .move = $0 { return false } else { return true } }
        XCTAssertTrue(other.isEmpty, "\(other.prefix(3))"); XCTAssertTrue(s.engine.isControlActive)
    }
    func testSimpleWithRealHands() {
        for r in RealHands.all {
            let s = simpleSim()
            func show(_ x: [CGPoint], _ n: Int) { for _ in 0..<n { s.feed([Hand(side: .right, points: x, confidences: Array(repeating: 0.9, count: 21))]) } }
            show(r.points, 20)
            XCTAssertTrue(s.presses.isEmpty, "a hand that appears already pinched must not click: \(r.name)")
            // From a real pointing hand into this pose
            s.nothing(0.5); s.clear()
            show(RealHands.all.first { $0.pose == .point }!.points, 15); show(r.points, 20)
            XCTAssertEqual(s.presses.count, r.pose == .pinch ? 1 : 0, r.name)
            XCTAssertEqual(s.scrollY, 0, r.name)
            if r.pose == .point { XCTAssertFalse(s.moves.isEmpty) }
        }
    }

    /// Pinches with a hand that dips and drifts, as real hands do.
    private func sloppyPinch(_ s: Sim, closed: CGFloat = 1, frames: Int = 3, drift: CGPoint = CGPoint(x: 0.01, y: 0.03), open: Bool = false) {
        var path: [CGFloat] = [closed * 0.5] + Array(repeating: closed, count: frames) + [closed * 0.5, 0]
        if frames == 1 { path = [closed * 0.5, closed, closed * 0.4, 0] }
        for (i, a) in path.enumerated() {
            var h = s.pinching(.index, a); if open { h.curl = [0.2, 0, 0.1, 0.1, 0.1] }
            s.hold(h, 0.034, moveBy: i < path.count / 2 ? drift : drift * -1)
        }
    }
    private var presses: (Intent) -> CGPoint? { { if case .press(let p, _) = $0 { return p } else { return nil } } }

    func testEasyClickSurvivesADriftingHandAndLandsOnTarget() {
        for frames in [1, 3, 9] { for open in [false, true] { for closed in [0.75, 1.0] as [CGFloat] {
            let s = simpleSim(); s.hold(.point, 0.8); let aim = s.moves.last!; s.clear()
            sloppyPinch(s, closed: closed, frames: frames, open: open)
            let n = "frames \(frames) open \(open) closed \(closed)"
            XCTAssertEqual(s.presses, [1], n); XCTAssertEqual(s.releases, 1, n)
            XCTAssertLessThan(s.intents.compactMap(presses).first?.distance(to: aim) ?? 1, 0.012, n)
            XCTAssertEqual(s.scrollY, 0, n)
            s.hold(.point, 0.6)
            XCTAssertEqual(s.presses.count, 1, n); XCTAssertLessThan(s.moves.last!.distance(to: aim), 0.05, "the cursor stays after a click, " + n)
        } } }
    }
    func testEasyClickIsComplete() {
        let s = simpleSim(); s.hold(.point, 0.8); s.clear()
        for a in [0.5, 1.0] as [CGFloat] { s.hold(s.pinching(.index, a), 0.034) }
        XCTAssertEqual(s.presses, [1]); XCTAssertEqual(s.releases, 1, "the click is finished before the fingers open")
    }
    func testEasyDoubleClickAndTwoClicks() {
        let s = simpleSim(); s.hold(.point, 0.8); s.clear()
        sloppyPinch(s, frames: 2); sloppyPinch(s, frames: 2)
        XCTAssertEqual(s.presses, [1, 2])
        s.hold(.point, 0.9); s.clear(); sloppyPinch(s)
        XCTAssertEqual(s.presses, [1])
    }
    func testEasyDrag() {
        let s = simpleSim(); s.hold(.point, 0.8); s.clear()
        for a in [0.5, 1.0] as [CGFloat] { s.hold(s.pinching(.index, a), 0.034) }
        s.hold(s.pinching(.index, 1), 0.4); s.clear()
        s.hold(s.pinching(.index, 1), 0.6, moveBy: CGPoint(x: 0.3, y: 0))
        XCTAssertEqual(s.presses, [1]); XCTAssertEqual(s.releases, 0); XCTAssertGreaterThan(s.moves.count, 8)
        s.nothing(0.5); XCTAssertEqual(s.releases, 1, "losing the hand lets go")
    }
    func testClosingTheHandNeverClicks() {
        for from in [[1, 0, 1, 1, 1], [0, 0, 1, 1, 1], [0, 0, 0, 0, 0], [0.5, 0, 0.6, 0.6, 0.6]] as [[CGFloat]] { for steps in [2, 4, 8] {
            let s = simpleSim(); s.hold(SyntheticHand(curl: from), 0.6); s.clear()
            for i in 1...steps { let t = CGFloat(i) / CGFloat(steps); s.hold(SyntheticHand(curl: from.map { $0 + (1 - $0) * t }), 0.034) }
            s.hold(.fist, 0.4)
            for i in 1...steps { let t = CGFloat(i) / CGFloat(steps); s.hold(SyntheticHand(curl: from.map { 1 + ($0 - 1) * t }), 0.034) }
            s.hold(SyntheticHand(curl: from), 0.4)
            XCTAssertTrue(s.presses.isEmpty, "from \(from) in \(steps) frames")
        } }
    }
    func testHoldingStillClicksOnlyWhenSwitchedOn() {
        for on in [false, true] {
            let s = simpleSim(); s.engine.config.dwellClick = on
            s.hold(.point, 3)
            XCTAssertEqual(s.presses.count, on ? 1 : 0)
            s.hold(.point, 0.5, moveBy: CGPoint(x: 0.2, y: 0)); s.hold(.point, 2)
            XCTAssertEqual(s.presses.count, on ? 2 : 0)
        }
    }
}
