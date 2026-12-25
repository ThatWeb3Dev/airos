import XCTest

final class DrawingTests: XCTestCase {
    private func wobble(_ corners: [CGPoint], _ amount: CGFloat = 3) -> [CGPoint] {
        var out: [CGPoint] = []
        for (a, b) in zip(corners, corners.dropFirst()) { for i in 0..<24 { out.append(a.lerp(to: b, CGFloat(i) / 24)) } }
        out.append(corners.last!)
        return out.enumerated().map { i, p in CGPoint(x: p.x + sin(CGFloat(i) * 1.7) * amount, y: p.y + cos(CGFloat(i) * 2.3) * amount) }
    }
    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private func kind(_ pts: [CGPoint]) -> ShapeCorrector.Kind? { ShapeCorrector.correct(pts, minimumSize: 100)?.kind }

    func testLine() {
        let r = ShapeCorrector.correct(wobble([p(100, 100), p(500, 112)]), minimumSize: 100)
        XCTAssertEqual(r?.kind, .line)
        XCTAssertEqual(r!.points[0].y, r!.points[1].y, "nearly level lines become level")
    }
    func testClosedShapes() {
        XCTAssertEqual(kind(wobble([p(100, 100), p(500, 105), p(495, 350), p(102, 345), p(104, 108)])), .rectangle)
        XCTAssertEqual(kind(wobble([p(300, 100), p(500, 400), p(100, 395), p(296, 106)])), .triangle)
        // a rectangle started in the middle of an edge
        XCTAssertEqual(kind(wobble([p(300, 100), p(500, 100), p(500, 350), p(100, 350), p(100, 100), p(290, 102)])), .rectangle)
        // turned by 30 degrees
        XCTAssertEqual(kind(wobble([p(0, 0), p(300, 0), p(300, 200), p(0, 200), p(3, 5)].map { $0.rotated(by: .pi / 6) })), .rectangle)
        let round = (0...70).map { i -> CGPoint in let t = CGFloat(i) / 70 * 6.2; return p(300 + cos(t) * 150 + sin(t * 9) * 5, 300 + sin(t) * 145) }
        XCTAssertEqual(kind(round), .circle)
        let oval = (0...70).map { i -> CGPoint in let t = CGFloat(i) / 70 * 6.2; return p(300 + cos(t) * 220 + sin(t * 9) * 4, 300 + sin(t) * 110) }
        XCTAssertEqual(kind(oval), .ellipse)
    }
    func testArrow() {
        XCTAssertEqual(kind(wobble([p(100, 300), p(500, 300), p(430, 250), p(500, 300), p(430, 350)], 1.5)), .arrow)
    }
    func testHandwritingIsLeftAlone() {
        XCTAssertNil(kind(wobble([p(100, 100), p(130, 160), p(160, 100)])), "too small to be a shape")
        let wave = (0...80).map { p(100 + CGFloat($0) * 5, 300 + sin(CGFloat($0) / 6) * 70) }
        XCTAssertNil(kind(wave))
        let spiral = (0...90).map { i -> CGPoint in let t = CGFloat(i) / 90 * 15; return p(300 + cos(t) * t * 12, 300 + sin(t) * t * 12) }
        XCTAssertNil(kind(spiral))
    }

    func testUndoRedoEraseClear() {
        var d = InkDocument()
        func s(_ y: CGFloat) -> Stroke { Stroke(points: [p(0, y), p(100, y)], color: InkColor.palette[0].color, width: 4) }
        d.add(s(0)); d.add(s(100)); d.undo()
        XCTAssertEqual(d.strokes.count, 1); XCTAssertTrue(d.canRedo)
        d.redo(); XCTAssertEqual(d.strokes.count, 2)
        d.erase(at: p(50, 104), radius: 5); XCTAssertEqual(d.strokes.map { $0.points[0].y }, [0])
        d.erase(at: p(50, 400), radius: 5); d.undo(); XCTAssertEqual(d.strokes.count, 2, "erasing nothing adds no undo step")
        d.clear(); XCTAssertTrue(d.isEmpty); d.undo(); XCTAssertEqual(d.strokes.count, 2)
        d.add(s(300)); XCTAssertFalse(d.canRedo)
    }

    func testCalibration() {
        var c = CalibrationBuilder()
        XCTAssertNil(c.region(aspect: 1.78))
        for i in 0..<120 { let t = Double(i) / 120 * 2 * .pi; c.add(p(0.9 + 0.3 * cos(t), 0.5 + 0.2 * sin(t))) }
        c.add(p(0, 0))     // one stray point must not stretch the area
        let r = c.region(aspect: 1.78)!
        XCTAssertEqual(r.midX, 0.9, accuracy: 0.03); XCTAssertEqual(r.width, 0.6, accuracy: 0.04)
    }

    func testAnalytics() throws {
        var log = AnalyticsLog(); let now = Date()
        log.gesture("Pinch", at: now); log.gesture("Pinch", at: now); log.gesture("Swipe right", at: now)
        log.gesture("Pinch", at: now.addingTimeInterval(-86400))
        log.use(.mouse, seconds: 60, at: now); log.latency(20, frames: 3, at: now); log.latency(40, frames: 1, at: now)
        log.test("Pinch", success: true, at: now); log.test("Pinch", success: false, at: now)
        XCTAssertEqual(log.totalGestures, 4); XCTAssertEqual(log.topGestures.first?.name, "Pinch")
        XCTAssertEqual(log.averageLatency!, 25, accuracy: 0.001); XCTAssertEqual(log.testRate, 0.5)
        let copy = try JSONDecoder().decode(AnalyticsLog.self, from: JSONEncoder().encode(log))
        XCTAssertEqual(copy.totalGestures, 4)
    }

    func testPreferencesSurviveARoundTripAndMissingKeys() throws {
        var a = Preferences(); a.cursorSpeed = 1.7; a.modeBindings["media"] = [.swipe(.up): .openApp(bundleID: "x", name: "X"), .pose(.call): .shortcut(HotKey.wheel.standard)]
        let b = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(b.cursorSpeed, 1.7); XCTAssertEqual(b.modeBindings, a.modeBindings); XCTAssertEqual(b.customGestures, a.customGestures)
        let old = try JSONDecoder().decode(Preferences.self, from: Data(#"{"cursorSpeed":2,"mode":"unknown"}"#.utf8))
        XCTAssertEqual(old.cursorSpeed, 2); XCTAssertEqual(old.mode, .mouse); XCTAssertEqual(old.profiles.count, AppProfile.defaults.count)
    }
}
