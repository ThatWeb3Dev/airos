import AppKit

/// Moves and clicks the real cursor with CGEvents. Hand positions arrive 20 to 60 times per second.
/// This glides between them at 120 steps per second, and scrolls with a short glide-out.
final class PointerDriver {
    /// Marks events made by AirOS, so they can be told apart from the user's own mouse or trackpad.
    static let signature: Int64 = 0x4169724F53
    private let queue = DispatchQueue(label: "airos.pointer", qos: .userInteractive)
    private let source: CGEventSource? = {
        let s = CGEventSource(stateID: .hidSystemState)
        s?.userData = PointerDriver.signature
        s?.localEventsSuppressionInterval = 0
        return s
    }()
    private var timer: DispatchSourceTimer?
    private var current = CGPoint.zero, target = CGPoint.zero
    private var scrollLeft = CGPoint.zero, carry = CGPoint.zero
    private var last = CACurrentMediaTime()
    private var isDown = false, clicks = 1, downAt: TimeInterval = 0
    private var yieldUntil: TimeInterval = 0
    /// Time constant of the glide, in seconds.
    private let glide = 0.016

    private let lock = NSLock()
    private var posted: (point: CGPoint, time: TimeInterval) = (.zero, 0), scrolledAt: TimeInterval = 0

    /// Whether an event came from AirOS. The signature should tell, but in case macOS drops it on the way to
    /// a monitor, an event where and when AirOS just moved the cursor also counts as its own.
    func isOwn(_ e: NSEvent) -> Bool {
        if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Self.signature { return true }
        lock.lock(); defer { lock.unlock() }
        let now = CACurrentMediaTime()
        if e.type == .scrollWheel { return now - scrolledAt < 0.25 }
        return now - posted.time < 0.15 && posted.point.distance(to: Self.cursor) < 4
    }

    static var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    /// The user touched the trackpad or mouse. Hand movement waits until they stop.
    func yieldToUser() {
        queue.async {
            self.yieldUntil = CACurrentMediaTime() + 0.8
            self.scrollLeft = .zero
            self.target = Self.cursor; self.current = self.target
        }
    }
    private var yielding: Bool { CACurrentMediaTime() < yieldUntil }

    func move(to p: CGPoint) {
        queue.async {
            guard !self.yielding else { return }
            if self.timer == nil { self.current = Self.cursor }
            self.target = p
            self.run()
        }
    }
    func press(at p: CGPoint, clicks: Int) {
        queue.async {
            guard !self.yielding, !self.isDown else { return }
            self.current = p; self.target = p; self.clicks = clicks
            self.post(.mouseMoved, p); self.post(.leftMouseDown, p)
            self.isDown = true; self.downAt = CACurrentMediaTime()
        }
    }
    func release(at p: CGPoint) {
        queue.async {
            guard self.isDown else { return }
            // Some apps miss a click without any length.
            let length = CACurrentMediaTime() - self.downAt
            if length < 0.045 { usleep(UInt32((0.045 - length) * 1_000_000)) }
            if self.current.distance(to: p) > 1 { self.post(.leftMouseDragged, p) }
            self.current = p; self.target = p
            self.post(.leftMouseUp, p)
            self.isDown = false
        }
    }
    func rightClick(at p: CGPoint) {
        queue.async {
            guard !self.yielding, !self.isDown else { return }
            self.clicks = 1; self.current = p; self.target = p
            self.post(.mouseMoved, p); self.post(.rightMouseDown, p, .right); self.post(.rightMouseUp, p, .right)
        }
    }
    func scroll(dx: CGFloat, dy: CGFloat) {
        queue.async {
            guard !self.yielding else { return }
            self.scrollLeft = self.scrollLeft + CGPoint(x: dx, y: dy)
            self.run()
        }
    }
    /// Lets go of everything. Waits for the queue, so it also works while the app quits.
    func releaseAll() {
        queue.sync {
            if isDown { post(.leftMouseUp, Self.cursor); isDown = false }
            scrollLeft = .zero; target = current
            timer?.cancel(); timer = nil
        }
    }

    private func post(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton = .left) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
        if type != .mouseMoved && type != .leftMouseDragged { e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        if type == .leftMouseDragged || type == .mouseMoved {
            e.setIntegerValueField(.mouseEventDeltaX, value: Int64(p.x - current.x))
            e.setIntegerValueField(.mouseEventDeltaY, value: Int64(p.y - current.y))
        }
        lock.lock(); posted = (p, CACurrentMediaTime()); lock.unlock()
        e.post(tap: .cghidEventTap)
    }

    private func run() {
        guard timer == nil else { return }
        last = CACurrentMediaTime()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1.0 / 120, leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t; t.resume()
    }

    private func tick() {
        let now = CACurrentMediaTime(), dt = min(now - last, 0.05)
        last = now
        var busy = false
        if current.distance(to: target) > 0.4 {
            let next = current.lerp(to: target, 1 - exp(-dt / glide))
            post(isDown ? .leftMouseDragged : .mouseMoved, next)
            current = next; busy = true
        }
        if scrollLeft.length > 0.5 {
            let part = scrollLeft * (1 - exp(-dt / 0.07))
            scrollLeft = scrollLeft - part
            let whole = part + carry
            let x = whole.x.rounded(.towardZero), y = whole.y.rounded(.towardZero)
            carry = CGPoint(x: whole.x - x, y: whole.y - y)
            if x != 0 || y != 0 {
                lock.lock(); scrolledAt = now; lock.unlock()
                CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(y), wheel2: Int32(x), wheel3: 0)?.post(tap: .cghidEventTap)
            }
            busy = true
        } else { scrollLeft = .zero }
        if !busy { timer?.cancel(); timer = nil }
    }
}

enum Keyboard {
    private static let source: CGEventSource? = {
        let s = CGEventSource(stateID: .hidSystemState); s?.userData = PointerDriver.signature; return s
    }()
    static func press(_ code: UInt16, _ flags: CGEventFlags = []) {
        var f = flags
        if (123...126).contains(code) || [115, 116, 119, 121].contains(code) { f.insert(.maskSecondaryFn) }   // arrows and page keys
        if (123...126).contains(code) { f.insert(.maskNumericPad) }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            e?.flags = f
            e?.post(tap: .cghidEventTap)
        }
    }
    static func press(_ s: KeyShortcut) {
        var f: CGEventFlags = []
        if s.command { f.insert(.maskCommand) }; if s.option { f.insert(.maskAlternate) }
        if s.control { f.insert(.maskControl) }; if s.shift { f.insert(.maskShift) }
        press(s.keyCode, f)
    }
    static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
    static let returnKey: UInt16 = 36, escape: UInt16 = 53, pageUp: UInt16 = 116, pageDown: UInt16 = 121, space: UInt16 = 49
}
