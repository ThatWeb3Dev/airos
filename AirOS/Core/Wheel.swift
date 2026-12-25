import Foundation
import CoreGraphics

/// Picks a slice of a circular menu from the hand's offset. Slice 0 is at the top and they run clockwise.
enum WheelSelector {
    static let deadZone: CGFloat = 0.28     // palm sizes

    static func index(offset: CGPoint, count: Int, current: Int?) -> Int? {
        guard count > 0, offset.length > deadZone else { return nil }
        let slice = 2 * CGFloat.pi / CGFloat(count)
        let angle = atan2(offset.x, -offset.y)
        if let c = current, c < count, abs(wrapAngle(angle - CGFloat(c) * slice)) < slice * 0.62 { return c }  // stay put near an edge
        let turns = (angle / slice).rounded()
        return ((Int(turns) % count) + count) % count
    }
}
