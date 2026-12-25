import AppKit
import ApplicationServices

/// Moves and changes windows. Other apps' windows are reached through the Accessibility API on a queue of
/// their own, because an unresponsive app can make those calls slow. AirOS's own windows must never be
/// touched that way: Accessibility calls into the same process run AppKit on the calling thread, which
/// freezes or crashes the app. They are changed directly, on the main thread.
final class WindowControl {
    enum Place { case left, right, full }
    enum Target { case other(AXUIElement), own(NSWindow) }
    private let queue = DispatchQueue(label: "airos.windows", qos: .userInteractive)
    private var held: (window: Target, offset: CGPoint)?
    private var newest = CGPoint.zero, moving = false
    private let me = ProcessInfo.processInfo.processIdentifier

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
        command(done) { w in
            switch w {
            case .own(let n): return self.onMain { n.miniaturize(nil); return true }
            case .other(let e): return AXUIElementSetAttributeValue(e, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
            }
        }
    }
    func close(done: @escaping (Bool) -> Void) {
        command(done) { w in
            switch w {
            case .own(let n): return self.onMain { n.performClose(nil); return true }
            case .other(let e):
                guard let b: AXUIElement = self.get(e, kAXCloseButtonAttribute) else { return false }
                return AXUIElementPerformAction(b, kAXPressAction as CFString) == .success
            }
        }
    }
    /// Runs `body` with the front window. Call from the main thread.
    private func command(_ done: @escaping (Bool) -> Void, _ body: @escaping (Target) -> Bool) {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let mine = pid == me ? NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain } : nil
        queue.async {
            var ok = false
            if let mine { ok = body(.own(mine)) }
            else if let pid, pid != self.me, let w: AXUIElement = self.get(self.app(pid), kAXFocusedWindowAttribute) { ok = body(.other(w)) }
            DispatchQueue.main.async { done(ok) }
        }
    }
    /// Only called on the window queue. The main thread never waits for that queue, so this cannot deadlock.
    private func onMain<T>(_ f: @MainActor () -> T) -> T { DispatchQueue.main.sync { MainActor.assumeIsolated(f) } }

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
    /// The normal window under a point. AirOS's overlay floats above everything, so the window list is
    /// searched for ordinary windows only, and Accessibility is then asked about that one app.
    func window(at p: CGPoint) -> Target? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list {
            guard w[kCGWindowLayer as String] as? Int == 0, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.contains(p) else { continue }
            if pid == me {
                let n = w[kCGWindowNumber as String] as? Int ?? 0
                return onMain { NSApp.window(withWindowNumber: n) }.map { .own($0) }
            }
            var e: AXUIElement?
            guard AXUIElementCopyElementAtPosition(app(pid), Float(p.x), Float(p.y), &e) == .success, let e else { return nil }
            if let role: String = get(e, kAXRoleAttribute), role == kAXWindowRole { return .other(e) }
            let found: AXUIElement? = get(e, kAXWindowAttribute)
            return found.map { .other($0) }
        }
        return nil
    }
    func frame(_ t: Target) -> CGRect? {
        guard case .other(let w) = t else {
            guard case .own(let n) = t else { return nil }
            return onMain { CGRect(x: n.frame.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - n.frame.maxY, width: n.frame.width, height: n.frame.height) }
        }
        var pos: CFTypeRef?, size: CFTypeRef?, p = CGPoint.zero, s = CGSize.zero
        guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &pos) == .success,
              AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &size) == .success,
              let pos, let size, CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }
    @discardableResult private func set(_ t: Target, origin: CGPoint) -> Bool {
        switch t {
        case .own(let n): return onMain { n.setFrameTopLeftPoint(CGPoint(x: origin.x, y: (NSScreen.screens.first?.frame.height ?? 0) - origin.y)); return true }
        case .other(let w):
            var p = origin
            guard let v = AXValueCreate(.cgPoint, &p) else { return false }
            return AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) == .success
        }
    }
    @discardableResult private func set(_ t: Target, size: CGSize) -> Bool {
        switch t {
        case .own(let n):
            return onMain {      // the top edge stays where it is
                let s = CGSize(width: max(size.width, n.minSize.width), height: max(size.height, n.minSize.height))
                n.setFrame(CGRect(x: n.frame.minX, y: n.frame.maxY - s.height, width: s.width, height: s.height), display: true)
                return true
            }
        case .other(let w):
            var s = size
            guard let v = AXValueCreate(.cgSize, &s) else { return false }
            return AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v) == .success
        }
    }
    @discardableResult private func place(_ w: Target, _ z: Place, on d: Displays.Display?) -> Bool {
        guard var r = d?.visible else { return false }
        if z != .full { r.size.width = (r.width / 2).rounded() }
        if z == .right { r.origin.x += r.width }
        set(w, size: r.size)                     // size, position, size: a window that is too large for its place first shrinks, then moves
        let ok = set(w, origin: r.origin)
        return set(w, size: r.size) && ok
    }
    private func focus(_ t: Target) {
        switch t {
        case .own(let n): onMain { n.makeKeyAndOrderFront(nil); NSApp.activate() }
        case .other(let w):
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            var pid: pid_t = 0
            if AXUIElementGetPid(w, &pid) == .success { AXUIElementSetAttributeValue(app(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
        }
    }
    /// Brings an app to the front. The Accessibility route works even when macOS declines a plain activation.
    func activate(_ a: NSRunningApplication) {
        a.unhide(); a.activate()
        let pid = a.processIdentifier
        guard pid != me else { return }
        queue.async { AXUIElementSetAttributeValue(self.app(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
    }
}
