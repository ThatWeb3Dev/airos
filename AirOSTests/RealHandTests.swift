import XCTest

/// Checks the classifier against real hands, not only against the drawn reference hand.
final class RealHandTests: XCTestCase {
    private func hand(_ r: (name: String, pose: Pose, points: [CGPoint], confidence: Float), mirrored: Bool = false) -> Hand {
        let p = mirrored ? r.points.map { CGPoint(x: 1 - $0.x, y: $0.y) } : r.points
        return Hand(side: mirrored ? .left : .right, points: p, confidences: Array(repeating: r.confidence, count: 21))
    }
    func testPhotosOfRealHands() {
        XCTAssertGreaterThan(RealHands.all.count, 15)
        for r in RealHands.all { for m in [false, true] { for pinch in [0.22, 0.3, 0.38] {
            let got = PoseClassifier.classify(hand(r, mirrored: m), pinch: pinch)
            XCTAssertEqual(got.pose, r.pose, "\(r.name) pinch \(pinch) confidence \(got.confidence)")
            XCTAssertGreaterThan(got.confidence, 0.5, r.name)
        } } }
    }
    func testOnlyTheRealPinchClicks() {
        for r in RealHands.all {
            let s = Sim()
            for _ in 0..<15 { s.feed([hand(r)]) }
            XCTAssertEqual(s.presses.count, r.pose == .pinch ? 1 : 0, r.name)
        }
    }
}
