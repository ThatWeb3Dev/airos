import Foundation
import CoreGraphics

/// A hand shape the user recorded. It stores the average of the recorded, normalised landmarks.
struct RecordedShape: Codable, Hashable {
    var points: [CGPoint]
    /// Typical distance of the recorded samples from their own average. A shaky recording gives a wider match.
    var spread: Double

    init?(samples: [[CGPoint]]) {
        guard samples.count >= 8, let n = samples.first?.count, samples.allSatisfy({ $0.count == n }) else { return nil }
        let mean = (0..<n).map { k in samples.reduce(CGPoint.zero) { $0 + $1[k] } * (1 / CGFloat(samples.count)) }
        points = mean
        spread = samples.map { Self.distance($0, mean) }.reduce(0, +) / Double(samples.count)
    }

    static func distance(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return .infinity }
        var sum = 0.0, weight = 0.0
        for i in a.indices {
            let w = Joint(rawValue: i)?.isTip == true ? 3.0 : 1.0   // fingertips say most about a shape
            let d = Double(a[i].distance(to: b[i]))
            sum += w * d * d; weight += w
        }
        return (sum / weight).squareRoot()
    }

    /// 1 for a perfect match, 0 at about a third of a palm of average error.
    func score(_ normalized: [CGPoint]) -> Double {
        clamp(1 - Self.distance(normalized, points) / (0.36 + min(spread, 0.1)), 0, 1)
    }
}

struct CustomGesture: Codable, Identifiable, Hashable {
    enum Source: Codable, Hashable { case pose(Pose), recorded(RecordedShape) }
    var id = UUID()
    var name: String
    var source: Source
    var action: Action
    var isEnabled = true
    var threshold = 0.65        // minimum confidence
    var holdTime = 0.8          // seconds

    var isExperimental: Bool { if case .recorded = source { return true } else { return false } }

    static let defaults: [CustomGesture] = [
        CustomGesture(name: "Peace sign", source: .pose(.peace), action: .openApp(bundleID: "com.google.Chrome", name: "Google Chrome")),
        CustomGesture(name: "Three fingers", source: .pose(.three), action: .openApp(bundleID: "com.apple.Notes", name: "Notes")),
        CustomGesture(name: "Thumbs up", source: .pose(.thumbsUp), action: .confirm),
        CustomGesture(name: "Thumbs down", source: .pose(.thumbsDown), action: .cancel),
    ]
}
