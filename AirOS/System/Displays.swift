import AppKit

/// Screen geometry in global coordinates with the origin at the top left, which is what CGEvent and
/// the Accessibility API use. Cached so that background queues can read it.
final class Displays {
    struct Display { var id: CGDirectDisplayID; var frame: CGRect; var visible: CGRect }
    static let shared = Displays()
    private let lock = NSLock()
    private var all: [Display] = []
    private var spansAll = false

    @MainActor func refresh(spanAll: Bool) {
        let height = NSScreen.screens.first?.frame.height ?? 0
        let list = NSScreen.screens.map { s -> Display in
            let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height) }
            return Display(id: id, frame: flip(s.frame), visible: flip(s.visibleFrame))
        }
        lock.lock(); all = list; spansAll = spanAll; lock.unlock()
    }
    var list: [Display] { lock.lock(); defer { lock.unlock() }; return all }
    func containing(_ p: CGPoint) -> Display? { list.first { $0.frame.contains(p) } ?? list.first }

    /// The area that the hand area maps to: the main display, or all of them.
    var controlled: CGRect {
        lock.lock(); defer { lock.unlock() }
        guard let first = all.first else { return CGRect(x: 0, y: 0, width: 1440, height: 900) }
        return spansAll ? all.dropFirst().reduce(first.frame) { $0.union($1.frame) } : first.frame
    }
    func point(_ unit: CGPoint) -> CGPoint {
        let a = controlled
        let p = CGPoint(x: a.minX + unit.x * (a.width - 1), y: a.minY + unit.y * (a.height - 1))
        let l = list
        if l.isEmpty || l.contains(where: { $0.frame.contains(p) }) { return p }
        // Displays of different heights leave gaps. The nearest edge is used there.
        return l.map { d in CGPoint(x: clamp(p.x, d.frame.minX, d.frame.maxX - 1), y: clamp(p.y, d.frame.minY, d.frame.maxY - 1)) }
            .min { $0.distance(to: p) < $1.distance(to: p) }!
    }
    func unit(_ p: CGPoint) -> CGPoint {
        let a = controlled
        return CGPoint(x: clamp((p.x - a.minX) / a.width, 0, 1), y: clamp((p.y - a.minY) / a.height, 0, 1))
    }
}
