import AppKit
import ApplicationServices

/// Moves and changes other apps' windows through the Accessibility API.
/// Calls run on their own queue, because an unresponsive app can make them slow.
final class WindowControl {
    enum Place { case left, right, full }
    private let queue = DispatchQueue(label: "airos.windows", qos: .userInteractive)
    private var held: (window: AXUIElement, offset: CGPoint)?
    private var newest = CGPoint.zero, moving = false

    // MARK: Dragging

    func grab(at p: CGPoint) {
        queue.async {
            guard let w = self.window(at: p), let f = self.frame(w) else { self.held = nil; return }
            self.held = (w, f.origin - p)
            self.focus(w)
        }
    }
    func drag(to p: CGPoint) {
        DispatchQueue.main.async {      // only the newest position matters, older ones are dropped
            self.newest = p
            guard !self.moving else { return }
            self.moving = true
            self.queue.async {
                let target = DispatchQueue.main.sync { () -> CGPoint in self.moving = false; return self.newest }
                if let h = self.held { self.set(h.window, origin: target + h.offset) }
            }
        }
    }
    /// Dropping at the left, right or top edge of a display snaps the window there.
    static func snapZone(_ p: CGPoint) -> Place? {
        guard let d = Displays.shared.containing(p) else { return nil }
        if p.x < d.frame.minX + 24 { return .left }
        if p.x > d.frame.maxX - 25 { return .right }
        if p.y < d.frame.minY + 12 { return .full }
        return nil
    }
    func drop(at p: CGPoint) {
        queue.async {
            defer { self.held = nil }
            if let h = self.held, let z = Self.snapZone(p) { self.place(h.window, z, on: Displays.shared.containing(p)) }
        }
    }

    // MARK: Commands for the front window

    func place(_ z: Place, done: @escaping (Bool) -> Void) {
        command(done) { w in
            let mid = self.frame(w).map { CGPoint(x: $0.midX, y: $0.midY) } ?? .zero
            return self.place(w, z, on: Displays.shared.containing(mid))
        }
    }
    func minimize(done: @escaping (Bool) -> Void) {
        command(done) { AXUIElementSetAttributeValue($0, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success }
    }
    func close(done: @escaping (Bool) -> Void) {
        command(done) { w in
            guard let b: AXUIElement = self.get(w, kAXCloseButtonAttribute) else { return false }
            return AXUIElementPerformAction(b, kAXPressAction as CFString) == .success
        }
    }
    private func command(_ done: @escaping (Bool) -> Void, _ body: @escaping (AXUIElement) -> Bool) {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        queue.async {
            var ok = false
            if let pid, let w: AXUIElement = self.get(self.app(pid), kAXFocusedWindowAttribute) { ok = body(w) }
            DispatchQueue.main.async { done(ok) }
        }
    }

    // MARK: Accessibility helpers

    private func app(_ pid: pid_t) -> AXUIElement {
        let a = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(a, 0.4); return a
    }
    private func get<T>(_ e: AXUIElement, _ key: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success, let v else { return nil }
        if T.self == AXUIElement.self { return CFGetTypeID(v) == AXUIElementGetTypeID() ? (v as! T) : nil }
        return v as? T
    }
    func window(at p: CGPoint) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(system, 0.4)
        var e: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &e) == .success, let e else { return nil }
        if let role: String = get(e, kAXRoleAttribute), role == kAXWindowRole { return e }
        return get(e, kAXWindowAttribute)
    }
    func frame(_ w: AXUIElement) -> CGRect? {
        var pos: CFTypeRef?, size: CFTypeRef?, p = CGPoint.zero, s = CGSize.zero
        guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &pos) == .success,
              AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &size) == .success,
              let pos, let size, CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }
    @discardableResult private func set(_ w: AXUIElement, origin: CGPoint) -> Bool {
        var p = origin
        guard let v = AXValueCreate(.cgPoint, &p) else { return false }
        return AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) == .success
    }
    @discardableResult private func set(_ w: AXUIElement, size: CGSize) -> Bool {
        var s = size
        guard let v = AXValueCreate(.cgSize, &s) else { return false }
        return AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v) == .success
    }
    @discardableResult private func place(_ w: AXUIElement, _ z: Place, on d: Displays.Display?) -> Bool {
        guard var r = d?.visible else { return false }
        if z != .full { r.size.width = (r.width / 2).rounded() }
        if z == .right { r.origin.x += r.width }
        set(w, size: r.size)                     // size, position, size: a window that is too large for its place first shrinks, then moves
        let ok = set(w, origin: r.origin)
        return set(w, size: r.size) && ok
    }
    private func focus(_ w: AXUIElement) {
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        var pid: pid_t = 0
        if AXUIElementGetPid(w, &pid) == .success { AXUIElementSetAttributeValue(app(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
    }
    /// Brings an app to the front. The Accessibility route works even when macOS declines a plain activation.
    func activate(_ a: NSRunningApplication) {
        a.unhide(); a.activate()
        let pid = a.processIdentifier
        queue.async { AXUIElementSetAttributeValue(self.app(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
    }
}
