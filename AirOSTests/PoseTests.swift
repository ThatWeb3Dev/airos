import XCTest

final class PoseTests: XCTestCase {
    func testEveryPoseIsRecognisedForBothHandsAtSeveralSizesAndTilts() {
        for pose in Pose.allCases where pose != .none {
            for side in Side.allCases {
                for size in [0.08, 0.2, 0.35] {
                    for tilt in [-0.3, 0, 0.3] {
                        var s = SyntheticHand.pose(pose); s.roll += tilt
                        let r = PoseClassifier.classify(s.hand(at: CGPoint(x: 0.9, y: 0.7), size: size, side: side))
                        XCTAssertEqual(r.pose, pose, "\(pose) \(side) size \(size) tilt \(tilt), confidence \(r.confidence)")
                        XCTAssertGreaterThan(r.confidence, 0.5)
                    }
                }
            }
        }
    }

    func testHalfClosedHandIsNotAConfidentGesture() {
        let r = PoseClassifier.classify(SyntheticHand(curl: [0.5, 0.45, 0.45, 0.45, 0.45]).hand(at: CGPoint(x: 0.9, y: 0.7), size: 0.2))
        XCTAssertLessThan(r.confidence, 0.75)
    }

    func testFistIsNeverAPinch() {
        let h = SyntheticHand.pose(.fist).hand(at: CGPoint(x: 0.9, y: 0.7), size: 0.2)
        XCTAssertFalse(PoseClassifier.isPinchShaped(h, .index))
        XCTAssertFalse(PoseClassifier.isPinchShaped(h, .middle))
    }

    func testPalmOrientation() {
        for side in Side.allCases {
            let palm = SyntheticHand().hand(at: CGPoint(x: 0.9, y: 0.7), size: 0.2, side: side)
            XCTAssertTrue(palm.palmFacesCamera)
            var back = palm; back.side = side.other
            XCTAssertFalse(back.palmFacesCamera)
        }
    }

    func testNormalisedShapeIgnoresPositionSizeAndSide() {
        let a = SyntheticHand.pose(.horns).hand(at: CGPoint(x: 0.3, y: 0.9), size: 0.1, side: .right).normalized
        let b = SyntheticHand.pose(.horns).hand(at: CGPoint(x: 1.2, y: 0.5), size: 0.3, side: .left).normalized
        XCTAssertLessThan(RecordedShape.distance(a, b), 0.001)
    }

    func testJitterFilter() {
        var f = OneEuroFilter(minCutoff: 1.4, beta: 9), raw = 0.0, smooth = 0.0, last = CGPoint(x: 0.5, y: 0.5)
        for i in 0..<120 {
            let n = CGPoint(x: 0.5 + (i % 2 == 0 ? 0.002 : -0.002), y: 0.5)
            let o = f.filter(n, at: Double(i) / 30)
            if i > 10 { raw += 0.004; smooth += o.distance(to: last) }
            last = o
        }
        XCTAssertLessThan(smooth, raw * 0.4)
        var lag = CGPoint.zero   // a fast move must arrive quickly
        for i in 0..<8 { lag = f.filter(CGPoint(x: 0.5 + 0.1 * CGFloat(i), y: 0.5), at: 4 + Double(i) / 30) }
        XCTAssertGreaterThan(lag.x, 1.08)
    }
}
