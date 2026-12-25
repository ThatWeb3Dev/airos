#if DEBUG
import AppKit
import SwiftUI

/// Checks that need a real Mac: cursor, clicks, scrolling, keys, windows, volume and Apple's hand model.
/// Only in debug builds. Run the app with --self-test <folder with photos>, or --tour to page through the interface.
@MainActor enum SelfTest {
    static func runIfRequested() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--self-test") { Task { await run(photos: a.count > i + 1 ? a[i + 1] : nil); exit(0) } }
        if a.contains("--tour") { Task { await tour(); exit(0) } }
    }
    private static func log(_ ok: Bool, _ name: String, _ detail: String = "") { print("\(ok ? "PASS" : "FAIL") \(name) \(detail)"); fflush(stdout) }
    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    final class Probe: NSView {
        var clicks: [Int] = [], rights = 0, drags = 0, ups = 0, scroll: CGFloat = 0, keys: [UInt16] = [], signatures = 0
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { clicks.append(e.clickCount); if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == PointerDriver.signature { signatures += 1 } }
        override func mouseDragged(with e: NSEvent) { drags += 1 }
        override func mouseUp(with e: NSEvent) { ups += 1 }
        override func rightMouseDown(with e: NSEvent) { rights += 1 }
        override func scrollWheel(with e: NSEvent) { scroll += e.scrollingDeltaY }
        override func keyDown(with e: NSEvent) { keys.append(e.keyCode) }
    }

    private static func run(photos: String?) async {
        let m = AppModel.shared
        log(m.accessibility, "accessibility")
        let window = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 500, height: 400), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Probe"; window.isReleasedWhenClosed = false; window.level = .floating
        let probe = Probe(); window.contentView = probe
        window.makeKeyAndOrderFront(nil); window.makeFirstResponder(probe); NSApp.activate()
        await wait(1)
        let h = NSScreen.screens[0].frame.height
        func onScreen() -> CGPoint { let f = window.frame; return CGPoint(x: f.midX, y: h - f.midY) }
        let mid = onScreen()

        // The whole path: a scripted hand goes through the real engine and the real router into the real cursor.
        let engine = GestureEngine(), router = SystemRouter(m.pointer, m.windows)
        router.isOn = true
        engine.map = GestureMap(mode: .mouse)
        let region = engine.config.mapper.region, u = Displays.shared.unit(mid)
        let aim = CGPoint(x: region.minX + u.x * region.width, y: region.minY + u.y * region.height)
        func play(_ s: SyntheticHand, _ seconds: Double, by d: CGPoint = .zero) async {
            let tip = s.hand(at: .zero, size: 0.2)[.indexTip], base = SyntheticHand.pose(.point).hand(at: .zero, size: 0.2)[.indexTip]
            _ = tip
            let n = Int(seconds * 30)
            for i in 0..<max(n, 1) {
                let at = aim - base + d * (CGFloat(i + 1) / CGFloat(max(n, 1)))
                router.send(engine.process(HandFrame(time: CACurrentMediaTime(), aspect: 16 / 9, hands: [s.hand(at: at, size: 0.2)])).intents)
                await wait(1.0 / 30)
            }
        }
        func pinched(_ f: Finger, _ a: CGFloat) -> SyntheticHand { SyntheticHand(curl: [0.4 * (1 - a), 0, f == .middle ? 0 : 1 - a * 0.6, 1 - a * 0.6, 1 - a * 0.6], pinch: (f, a)) }
        func pinch(_ f: Finger, hold: Double, by d: CGPoint = .zero) async {
            for a in [0.3, 0.6, 1.0] { await play(pinched(f, a), 0.034) }
            await play(pinched(f, 1), hold, by: d)
            for a in [0.6, 0.3, 0.0] { await play(pinched(f, a), 0.034, by: .zero) }
        }
        await play(.pose(.point), 1)
        let c = PointerDriver.cursor
        log(c.distance(to: mid) < 12, "hand moves the real cursor", "wanted \(Int(mid.x)),\(Int(mid.y)) got \(Int(c.x)),\(Int(c.y))")
        await pinch(.index, hold: 0.1); await play(.pose(.point), 0.8)
        log(probe.clicks == [1] && probe.ups == 1, "pinch clicks once", "\(probe.clicks) ups \(probe.ups)")
        log(probe.signatures == probe.clicks.count, "own events are recognisable")
        probe.clicks = []
        await pinch(.index, hold: 0.04); await pinch(.index, hold: 0.04); await wait(0.3)
        log(probe.clicks == [1, 2], "double pinch double-clicks", "\(probe.clicks)")
        await play(.pose(.point), 0.8); await pinch(.middle, hold: 0.1); await wait(0.3)
        log(probe.rights == 1, "middle pinch right-clicks", "\(probe.rights)")
        await play(.pose(.point), 0.6); probe.drags = 0; probe.ups = 0
        await pinch(.index, hold: 0.7, by: CGPoint(x: 0.12, y: 0.03)); await wait(0.3)
        log(probe.drags > 10 && probe.ups == 1, "held pinch drags", "\(probe.drags) drag events, ups \(probe.ups)")
        await play(.pose(.point), 0.6)
        await play(.pose(.twoFingers), 0.4); probe.scroll = 0
        await play(.pose(.twoFingers), 0.5, by: CGPoint(x: 0, y: -0.2)); await wait(0.5)
        log(probe.scroll < -100, "two fingers scroll", "\(Int(probe.scroll)) points")

        // The same with Simple controls, and a hand that sinks while it pinches.
        engine.config = Preferences().engineConfig(); engine.syncPointer(to: Displays.shared.unit(onScreen()))
        await play(.pose(.fist), 0.5); await play(.pose(.point), 0.8)
        probe.clicks = []; probe.ups = 0; probe.drags = 0
        for _ in 0..<5 {
            for a in [0.5, 1.0, 1.0, 1.0] { await play(pinched(.index, a), 0.034, by: CGPoint(x: 0.01, y: 0.03)) }
            await play(pinched(.index, 0.4), 0.034); await play(.pose(.point), 0.9)
        }
        log(probe.clicks == [1, 1, 1, 1, 1] && probe.ups == 5 && probe.drags == 0, "simple pinch: five clean clicks", "\(probe.clicks) ups \(probe.ups) drags \(probe.drags)")

        window.makeKeyAndOrderFront(nil); await wait(0.2)
        Keyboard.press(Keyboard.right); Keyboard.press(Keyboard.pageDown); await wait(0.4)
        log(probe.keys == [Keyboard.right, Keyboard.pageDown], "slide keys arrive", "\(probe.keys)")

        // Windows of another app, through Accessibility
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/TextEdit.app"), configuration: .init(), completionHandler: nil); await wait(4)
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first {
            window.orderOut(nil)
            m.ink.begin(CGPoint(x: 5, y: 5)); m.ink.move(CGPoint(x: 9, y: 9)); m.ink.end()      // keeps the overlay on screen
            m.windows.activate(app); await wait(0.8)
            Keyboard.press(53); await wait(0.6); Keyboard.press(45, .maskCommand); await wait(1.2)
            for (z, name) in [(WindowControl.Place.left, "left"), (.right, "right"), (.full, "maximize")] {
                let ok = await withCheckedContinuation { k in m.windows.place(z) { k.resume(returning: $0) } }
                await wait(0.5)
                let v = Displays.shared.list[0].visible, probePoint = CGPoint(x: z == .right ? v.maxX - 60 : v.minX + 60, y: v.midY)
                let f = await onQueue { m.windows.window(at: probePoint).flatMap { m.windows.frame($0) } }
                log(ok && f != nil, "snap \(name)", f.map { "\($0) in \(v)" } ?? "no window")
            }
            _ = await withCheckedContinuation { k in m.windows.place(.left) { k.resume(returning: $0) } }; await wait(0.5)
            let v = Displays.shared.list[0].visible, from = CGPoint(x: v.minX + 200, y: v.minY + 200)
            let before = await onQueue { m.windows.window(at: from).flatMap { m.windows.frame($0) } }
            m.windows.grab(at: from); for i in 1...10 { m.windows.drag(to: from + CGPoint(x: CGFloat(i) * 12, y: 0)); await wait(0.04) }
            m.windows.drop(at: from + CGPoint(x: 120, y: 0)); await wait(0.5)
            let after = await onQueue { m.windows.window(at: from + CGPoint(x: 120, y: 0)).flatMap { m.windows.frame($0) } }
            log((after?.minX ?? 0) - (before?.minX ?? 0) > 100, "drag a window", "\(before?.minX ?? -1) to \(after?.minX ?? -1)")
            let min = await withCheckedContinuation { k in m.windows.minimize { k.resume(returning: $0) } }
            log(min, "minimize")
            // While another app is in front, AirOS must recognise its own cursor and scroll events.
            var own = 0, signed = 0, foreign = 0
            let watch = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .scrollWheel]) { e in
                if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == PointerDriver.signature { signed += 1 }
                if m.pointer.isOwn(e) { own += 1 } else { foreign += 1 }
            }
            for i in 0..<40 { m.pointer.move(to: CGPoint(x: 300 + i * 6, y: 300 + i * 2)); if i % 4 == 0 { m.pointer.scroll(dx: 0, dy: -30) }; await wait(0.03) }
            await wait(0.4)
            log(own > 10 && foreign == 0, "own events recognised in other apps", "\(own) own, \(signed) signed, \(foreign) mistaken")
            if let watch { NSEvent.removeMonitor(watch) }
            app.forceTerminate()
        } else { log(false, "TextEdit did not open") }

        // Window gestures on AirOS's own window used to freeze or crash the app. The overlay is on screen, as in real use.
        m.ink.begin(CGPoint(x: 5, y: 5)); m.ink.move(CGPoint(x: 9, y: 9)); m.ink.end()
        window.setFrame(CGRect(x: 250, y: 250, width: 500, height: 400), display: true); window.level = .normal
        window.makeKeyAndOrderFront(nil); NSApp.activate(); await wait(0.8)
        for round in 1...3 {
            let a = onScreen(), x = window.frame.minX
            m.windows.grab(at: a); for i in 1...15 { m.windows.drag(to: a + CGPoint(x: CGFloat(i) * 6, y: 0)); await wait(0.03) }
            m.windows.drop(at: a + CGPoint(x: 90, y: 0)); await wait(0.4)
            log(abs(window.frame.minX - x - 90) < 3, "drag AirOS's own window, round \(round)", "\(x) to \(window.frame.minX)")
        }
        for z in [WindowControl.Place.left, .right, .full] {
            let ok = await withCheckedContinuation { k in m.windows.place(z) { k.resume(returning: $0) } }
            log(ok, "snap AirOS's own window", "\(window.frame)")
        }
        let small = await withCheckedContinuation { k in m.windows.minimize { k.resume(returning: $0) } }; await wait(1)
        log(small, "minimize AirOS's own window")
        m.ink.clear()

        let v0 = MediaControl.volume
        if let v0 { MediaControl.volume = 0.31; let v = MediaControl.volume ?? -1; log(abs(v - 0.31) < 0.06, "volume", "\(v)"); MediaControl.volume = v0 } else { print("SKIP volume, this Mac has no audio output with a volume") }

        // Ink: export and handwriting
        m.ink.clear()
        m.prefs.board = .whiteboard
        for (a, b) in [(CGPoint(x: 200, y: 200), CGPoint(x: 700, y: 210))] { m.ink.begin(a); for i in 1...20 { m.ink.move(a.lerp(to: b, CGFloat(i) / 20)) }; m.ink.end() }
        log(m.ink.document.strokes.first?.isShape == true, "line is corrected")
        log((m.ink.pngData()?.count ?? 0) > 1000 && (m.ink.pdfData().map { String(decoding: $0.prefix(5), as: UTF8.self) == "%PDF-" } ?? false), "export", "png \(m.ink.pngData()?.count ?? 0) bytes, pdf \(m.ink.pdfData()?.count ?? 0) bytes")
        m.ink.clear(); m.prefs.board = .overlay
        print("INFO shortcuts that could not be registered: \(m.failedHotKeys.map(\.rawValue))")

        if let photos {
            let tracker = HandTracker()
            for f in (try? FileManager.default.contentsOfDirectory(atPath: photos))?.sorted() ?? [] {
                guard let img = NSImage(contentsOfFile: photos + "/" + f), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                let r = try? tracker.hands(in: cg)
                let p = r?.hands.first.map { PoseClassifier.classify($0) }
                print("PHOTO \(f) -> \(p.map { "\($0.pose.rawValue) \(String(format: "%.2f", $0.confidence))" } ?? "no hand")")
            }
        }
        print("DONE"); fflush(stdout)
    }
    private static func onQueue<T>(_ f: @escaping () -> T) async -> T { await withCheckedContinuation { k in DispatchQueue.global().async { k.resume(returning: f()) } } }

    /// Shows every page for two seconds and prints its name, so that a script can take pictures.
    private static func tour() async {
        let m = AppModel.shared
        func shot(_ n: String, _ s: Double = 1.6) async { await wait(0.9); print("SHOT \(n)"); fflush(stdout); await wait(s) }
        NSApp.activate()
        if let w = NSApp.windows.first(where: { $0.title == "AirOS" }) { w.setFrame(CGRect(x: 0, y: 0, width: 1024, height: 742), display: true) }
        m.prefs.onboarded = false; await shot("onboarding")
        m.prefs.onboarded = true
        m.stage.updateHUD()
        let demo = SyntheticHand.pose(.point).hand(at: CGPoint(x: 1.15, y: 0.85), size: 0.33), left = SyntheticHand.pose(.openPalm).hand(at: CGPoint(x: 0.5, y: 0.9), size: 0.33, side: .left)
        for (n, step) in [("setup-ready", Onboarding.Step.ready)] {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1024, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: ZStack { Palette.void; Onboarding(step: step) }.frame(width: 1024, height: 660).foregroundStyle(Palette.text).environmentObject(m).preferredColorScheme(.dark))
            w.makeKeyAndOrderFront(nil); await shot(n); w.close()
        }
        m.stop()
        let real = m.analytics.log.totalGestures
        if real == 0 { for (g, k) in [("Pinch", 14), ("Two-finger scroll", 9), ("Swipe right", 5), ("Double pinch", 3)] { for _ in 0..<k { m.analytics.gesture(g) } }; m.analytics.use(.mouse, seconds: 900); m.analytics.use(.scroll, seconds: 420) }
        for s in Section.allCases { m.section = s; await shot(s.rawValue) }
        // The skeleton over an empty field. This is a drawing test and does not go through tracking.
        let host = NSWindow(contentRect: CGRect(x: 60, y: 60, width: 960, height: 540), styleMask: [.titled], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentView = NSHostingView(rootView: ZStack { Color.black; FieldGrid(); SkeletonView(hands: [demo, left], primary: .right, aspect: 16 / 9, pinch: 0.3) })
        host.makeKeyAndOrderFront(nil); await shot("skeleton"); host.close()
        m.section = .command; m.cinematic = true; await shot("cinematic"); m.cinematic = false
        m.stage.appActivated(false); await shot("hud"); m.stage.appActivated(true)
        func ink(_ f: (CGFloat) -> CGPoint, _ c: Int, end: Bool = true) { m.prefs.inkColor = InkColor.palette[c].color; m.ink.begin(f(0)); for i in 1...60 { m.ink.move(f(CGFloat(i) / 60)) }; if end { m.ink.end() } }
        m.stage.openBoard()
        for (i, b) in [Board.overlay, .blackboard, .whiteboard].enumerated() {
            m.prefs.board = b; m.ink.clear()
            ink({ t in CGPoint(x: 250 + cos(t * 6.2) * 120 + sin(t * 30) * 3, y: 300 + sin(t * 6.2) * 118) }, 0)
            ink({ t in CGPoint(x: 480 + t * 380, y: 260 + sin(t * 14) * 60) }, 5)
            ink({ t in CGPoint(x: 480 + t * 300, y: 420 + sin(t * 9) * 6) }, i == 2 ? 7 : 1)
            ink({ t in CGPoint(x: 200 + t * 500, y: 560 - t * t * 90 + sin(t * 20) * 14) }, 2, end: false)
            await shot("ink-\(b.rawValue)")
            m.ink.end()
        }
        m.ink.clear(); m.prefs.board = .overlay; m.stage.closeBoard()
        CGWarpMouseCursorPosition(CGPoint(x: 640, y: 420))
        m.stage.openWheel(.commands); m.stage.wheel.move(CGPoint(x: 0.5, y: -0.3)); await shot("wheel")
        m.stage.closeWheel(); await wait(0.4)
        m.stage.openWheel(.apps); m.stage.wheel.move(CGPoint(x: -0.5, y: 0.3)); await shot("wheel-apps"); m.stage.closeWheel(); await wait(0.4)
        m.stage.openWheel(.volume); await shot("wheel-volume"); m.stage.closeWheel(); await wait(0.4)
        m.ink.laser(CGPoint(x: 700, y: 300)); m.stage.level("Volume", 0.62, symbol: "speaker.wave.2.fill"); m.stage.hold(("Command wheel", 0.6)); await shot("messages", 0.2); m.stage.hold(nil); m.ink.laser(nil)
        m.ask(.lockScreen); await shot("confirm"); m.cancelPending()
        if real == 0 { m.analytics.erase() }
        print("DONE"); fflush(stdout)
    }
}
#endif
