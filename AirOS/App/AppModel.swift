import AppKit
import Combine
import SwiftUI

/// Values that change with every camera frame. Kept apart from AppModel so that only the views
/// that show them are redrawn.
@MainActor final class LiveState: ObservableObject {
    @Published var feedback = Feedback()
    @Published var stats = FrameStats()
    @Published var aspect: CGFloat = 16 / 9
}

@MainActor final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var prefs: Preferences { didSet { prefsChanged(from: oldValue) } }
    @Published private(set) var mode: Mode
    @Published private(set) var isTracking = false
    @Published private(set) var controlActive = true
    @Published private(set) var camera = CameraState.off
    @Published private(set) var accessibility = Permissions.accessibility
    @Published private(set) var gesture = "None"
    @Published private(set) var trackingState = TrackingState.off
    @Published private(set) var lastAction = "None yet"
    @Published private(set) var frontApp: (id: String, name: String)?
    @Published private(set) var failedHotKeys: Set<HotKey> = []
    @Published private(set) var pending: Action?
    @Published var section = Section.command
    @Published var cinematic = false
    @Published var launchAtLogin = LaunchAtLogin.isOn
    /// While set, gestures go to a practice view and nothing reaches the Mac.
    @Published private(set) var practice: Practice?

    let live = LiveState()
    let pipeline = Pipeline()
    let pointer = PointerDriver()
    let windows = WindowControl()
    let analytics = AnalyticsStore()
    let ink = InkModel()
    let stage = Stage()
    private(set) lazy var runner = ActionRunner(model: self)
    private let hotKeys = HotKeyCenter()
    private lazy var router = SystemRouter(pointer, windows)
    private var monitors: [Any] = []
    private var bag: Set<AnyCancellable> = []
    private var resumeAfterPause = false
    private var lastTick = Date(), lastSync = Date.distantPast
    private var pendingTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var scrolling = false, zoomedAt = Date.distantPast

    private init() {
        let p = UserDefaults.standard.data(forKey: "preferences").flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
        prefs = p
        mode = p.simple ? .mouse : p.mode
    }

    func launch() {
        Displays.shared.refresh(spanAll: prefs.allDisplays)
        pipeline.camera.onState = { [weak self] s in MainActor.assumeIsolated { self?.cameraChanged(s) } }
        // Pointer work leaves straight from the camera queue, so a busy interface never delays the cursor.
        let router = router
        pipeline.onOutput = { [weak self] out, frame, stats in
            router.send(out.intents)
            DispatchQueue.main.async { self?.show(out, frame, stats) }
        }
        ink.model = self
        stage.setUp(self)
        hotKeys.onPress = { [weak self] in self?.pressed($0) }
        registerHotKeys()
        pushConfig(); pushMap()
        observeSystem()
        let t = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
        t.sink { [weak self] _ in self?.tick() }.store(in: &bag)
        if prefs.onboarded { stage.updateHUD() }
    }

    // MARK: - Starting and stopping

    func toggleTracking() { isTracking ? stop() : start() }

    func start() {
        guard !isTracking else { return }
        Task {
            guard await Permissions.requestCamera() else { camera = .denied; return }
            isTracking = true; controlActive = true
            lastTick = Date()
            let cursor = Displays.shared.unit(PointerDriver.cursor)
            pipeline.edit { $0.isControlActive = true; $0.syncPointer(to: cursor) }
            pushConfig(); pushMap(); updateRoute()
            pipeline.performance = prefs.performance
            pipeline.start(deviceID: prefs.cameraID)
            stage.update()
        }
    }

    func stop() {
        guard isTracking || camera != .off else { return }
        recordUsage()
        isTracking = false
        pipeline.camera.stop()
        pipeline.edit { e in
            let rest = e.stopEverything()
            DispatchQueue.main.async { self.handle(rest); self.stage.closeWheel() }
        }
        pointer.releaseAll()
        cancelPending()
        trackingState = .off; gesture = "None"
        stage.approach(0)
        live.feedback = Feedback(); live.stats = FrameStats()
        ink.endAll()
        stage.update()
        analytics.save()
    }

    /// Stops the camera and lets go of the mouse button at once.
    func emergencyStop() {
        pointer.releaseAll()
        stop()
        stage.toast("Stopped", "Gesture control is off", symbol: "hand.raised.slash")
    }

    private func restart() { guard isTracking else { return }; pipeline.performance = prefs.performance; pipeline.start(deviceID: prefs.cameraID) }

    private func cameraChanged(_ s: CameraState) {
        camera = s
        if case .unavailable = s { trackingState = .off; pointer.releaseAll() }
    }

    // MARK: - Mode

    func setMode(_ m: Mode, announce: Bool = true) {
        guard m != mode else { stage.update(); return }
        recordUsage()
        mode = m
        prefs.mode = m
        pushMap()
        ink.endAll()
        stage.update()
        if announce, isTracking { stage.toast(m.title, nil, symbol: m.symbol) }
    }

    var activeProfile: AppProfile? {
        guard prefs.autoProfiles, !prefs.simple, let id = frontApp?.id else { return nil }
        return prefs.profiles.first { $0.bundleID == id && $0.isEnabled }
    }

    private func pushMap() {
        var m = GestureMap(mode: mode)
        m.modeBindings = prefs.bindings(mode)
        if let p = activeProfile, p.mode == mode { m.profileBindings = p.bindings }
        m.wheelPose = prefs.wheelPose
        let custom = prefs.simple ? [] : prefs.customGestures
        pipeline.edit { $0.map = m; $0.customGestures = custom }
    }
    private func pushConfig() {
        let c = prefs.engineConfig(), swap = prefs.swapSides
        pipeline.edit { $0.config = c; self.pipeline.tracker.swapSides = swap }
    }
    private func updateRoute() { let on = accessibility && practice == nil, r = router; pipeline.camera.queue.async { r.isOn = on } }

    func beginPractice(_ p: Practice) { practice = p; pointer.releaseAll(); updateRoute(); pipeline.edit { _ = $0.stopEverything(); $0.isControlActive = true }; controlActive = true }
    func practiceMode(_ m: Mode) { pipeline.edit { $0.map = GestureMap(mode: m, modeBindings: DefaultBindings.forMode(m)) } }
    func endPractice() { practice = nil; updateRoute(); pipeline.edit { _ = $0.stopEverything() }; pushMap() }

    private func prefsChanged(from old: Preferences) {
        saveTask?.cancel()
        saveTask = Task { try? await Task.sleep(for: .seconds(0.4)); if !Task.isCancelled { savePreferences() } }
        pushConfig(); pushMap()
        if prefs.simple && !old.simple { setMode(.mouse) }
        if old.hotKeys != prefs.hotKeys { registerHotKeys() }
        if old.allDisplays != prefs.allDisplays { Displays.shared.refresh(spanAll: prefs.allDisplays); stage.rebuild() }
        if old.cameraID != prefs.cameraID || old.performance != prefs.performance { restart() }
        if old.showHUD != prefs.showHUD || old.hudCorner != prefs.hudCorner { stage.updateHUD() }
        if old.board != prefs.board || old.clickThrough != prefs.clickThrough || old.overlayOpacity != prefs.overlayOpacity || old.effects != prefs.effects { stage.update() }
    }
    func savePreferences() { if let d = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(d, forKey: "preferences") } }

    // MARK: - Frames

    private func show(_ out: EngineOutput, _ frame: HandFrame, _ stats: FrameStats) {
        guard isTracking else { return }
        live.feedback = out.feedback; live.stats = stats
        if live.aspect != frame.aspect { live.aspect = frame.aspect }
        if trackingState != out.feedback.state { trackingState = out.feedback.state }
        let name = out.feedback.pose.confidence >= 0.5 && out.feedback.state != .paused ? out.feedback.pose.pose.title : "None"
        if gesture != name { gesture = name }
        stage.hold(out.feedback.hold)
        if prefs.simple { stage.approach(practice == nil ? out.feedback.closeness : 0) }
        analytics.latency(stats.latencyMS)
        practice?.frame(out, frame)
        handle(out.intents)
    }

    func handle(_ intents: [Intent]) {
        var scrolled = false
        for i in intents {
            if case .controlChanged(let on) = i {
                if practice != nil { pipeline.edit { $0.isControlActive = true }; continue }
                controlActive = on
                did("Fist", on ? "Control on" : "Control off", at: nil)
                stage.toast(on ? "Control on" : "Control off", nil, symbol: on ? "hand.raised.fill" : "hand.raised.slash")
                continue
            }
            if let p = practice { p.intent(i); if case .wheelOpen = i { pipeline.edit { $0.closeWheel() } }; continue }
            switch i {
            case .move(let p): stage.cursor(at: Displays.shared.point(p))
            case .press(let p, let n): if prefs.simple { did(n > 1 ? "Double pinch" : "Pinch", n > 1 ? "Double-click" : "Click", at: nil); continue }
                did(n > 1 ? "Double pinch" : "Pinch", n > 1 ? "Double-click" : "Click", at: p)
            case .release: stage.cursorReleased()
            case .rightClick: did("Middle pinch", "Right-click", at: nil)
            case .scroll: scrolled = true; if !scrolling { did(prefs.simple ? "Wave" : "Two-finger scroll", "Scroll", at: nil, sound: false) }
            case .zoom(let n):
                if accessibility { for _ in 0..<abs(n) { Keyboard.press(n > 0 ? 24 : 27, .maskCommand) } }
                if Date().timeIntervalSince(zoomedAt) > 1 { did("Spread or close", n > 0 ? "Zoom in" : "Zoom out", at: nil) }
                zoomedAt = Date()
            case .grab(let p): did("Pinch and drag", "Move window", at: p)
            case .drag(let p): stage.snapHint(WindowControl.snapZone(Displays.shared.point(p)), at: Displays.shared.point(p))
            case .drop: stage.snapHint(nil, at: .zero); stage.cursorReleased()
            case .laser(let p): ink.laser(Displays.shared.point(p))
            case .laserOff: ink.laser(nil)
            case .brush(let p): ink.hover(Displays.shared.point(p))
            case .inkBegin(let p): ink.begin(Displays.shared.point(p), quick: mode == .presentation); analytics.gesture("Air stroke"); lastAction = "Draw"
            case .inkMove(let p): ink.move(Displays.shared.point(p))
            case .inkEnd: ink.end()
            case .erase(let p): ink.erase(Displays.shared.point(p))
            case .eraseAll: if !ink.document.isEmpty { ink.clear(); did("Fist", "Clear annotations", at: nil) }
            case .brushMenu: stage.openWheel(.brush); analytics.gesture("Peace sign")
            case .adjust(let what, let n): adjust(what, n)
            case .run(let a, let t): analytics.gesture(t.title); runner.run(a)
            case .custom(let id): if let g = prefs.customGestures.first(where: { $0.id == id }) { analytics.gesture(g.name); runner.run(g.action) }
            case .wheelOpen: analytics.gesture(prefs.wheelPose.title); stage.openWheel(.commands)
            case .wheelMove(let v): stage.wheel.move(v)
            case .wheelSelect: stage.selectWheel()
            case .wheelClose: stage.closeWheel()
            case .answer(let yes): yes ? confirmPending() : cancelPending()
            case .controlChanged: break
            }
        }
        scrolling = scrolled || (scrolling && trackingState == .active && gesture == Pose.twoFingers.title)
    }

    func adjust(_ what: Adjustable, _ steps: Int) {
        switch what {
        case .volume:
            if let v = MediaControl.volume {
                let n = clamp(v + Double(steps) * 0.02, 0, 1)
                MediaControl.volume = n
                stage.level("Volume", n, symbol: n == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
            } else {
                MediaControl.press(steps > 0 ? .volumeUp : .volumeDown)
                stage.toast("Volume", steps > 0 ? "Up" : "Down", symbol: "speaker.wave.2.fill")
            }
            lastAction = "Volume"
        case .brightness:
            for _ in 0..<abs(steps) { MediaControl.press(steps > 0 ? .brightnessUp : .brightnessDown) }
            stage.toast("Brightness", steps > 0 ? "Up" : "Down", symbol: "sun.max.fill")
            lastAction = "Brightness"
        case .playback:
            MediaControl.seek(steps * 5)
            stage.toast(steps > 0 ? "Forward" : "Back", "\(abs(steps) * 5) seconds", symbol: steps > 0 ? "goforward.5" : "gobackward.5")
            lastAction = steps > 0 ? "Skip forward" : "Skip back"
        }
    }

    /// Records a gesture and shows that it was understood.
    func did(_ gesture: String?, _ action: String, at unit: CGPoint?, sound: Bool = true) {
        if let gesture { analytics.gesture(gesture) }
        lastAction = action
        if let unit { stage.pulse(at: Displays.shared.point(unit), held: true) }
        else if sound { stage.pulse(at: PointerDriver.cursor) }
        if sound, prefs.sound { Sounds.tick() }
    }

    // MARK: - Confirmation of sensitive actions

    func ask(_ a: Action) {
        cancelPending()
        pending = a
        pipeline.edit { $0.awaitingAnswer = true }
        stage.update()
        pendingTask = Task { try? await Task.sleep(for: .seconds(7)); if !Task.isCancelled { cancelPending() } }
    }
    func confirmPending() { let a = pending; cancelPending(); if let a { runner.run(a, confirmed: true) } }
    func cancelPending() {
        pendingTask?.cancel()
        guard pending != nil else { return }
        pending = nil
        pipeline.edit { $0.awaitingAnswer = false }
        stage.update()
    }

    // MARK: - The rest of the Mac

    private func registerHotKeys() {
        hotKeys.register(Dictionary(uniqueKeysWithValues: HotKey.allCases.map { ($0, prefs.shortcut($0)) }))
        failedHotKeys = hotKeys.failed
    }
    private func pressed(_ k: HotKey) {
        switch k {
        case .emergency: emergencyStop()
        case .toggle: toggleTracking()
        case .precision: prefs.precision.toggle(); stage.toast("Precision mode", prefs.precision ? "On" : "Off", symbol: "scope")
        case .wheel: guard isTracking else { return }; pipeline.edit { $0.openWheel() }; stage.openWheel(.commands)
        case .clear: ink.clear()
        case .hud: prefs.showHUD.toggle()
        }
    }

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.publisher(for: NSWorkspace.didActivateApplicationNotification).sink { [weak self] n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self?.activated(a) }
        }.store(in: &bag)
        if let a = NSWorkspace.shared.frontmostApplication { activated(a) }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in
            guard let self else { return }
            Displays.shared.refresh(spanAll: prefs.allDisplays); stage.rebuild()
        }.store(in: &bag)
        let nc = NotificationCenter.default
        nc.publisher(for: NSApplication.didBecomeActiveNotification).sink { [weak self] _ in self?.stage.appActivated(true) }.store(in: &bag)
        nc.publisher(for: NSApplication.didResignActiveNotification).sink { [weak self] _ in self?.stage.appActivated(false) }.store(in: &bag)
        nc.publisher(for: NSWindow.willCloseNotification).receive(on: RunLoop.main).sink { [weak self] _ in self?.stage.appActivated(NSApp.isActive) }.store(in: &bag)
        // The camera never stays on while the Mac sleeps or the screen is locked.
        let lock = DistributedNotificationCenter.default()
        Publishers.Merge(ws.publisher(for: NSWorkspace.willSleepNotification), lock.publisher(for: .init("com.apple.screenIsLocked")))
            .receive(on: RunLoop.main).sink { [weak self] _ in guard let self, isTracking else { return }; stop(); resumeAfterPause = true }.store(in: &bag)
        lock.publisher(for: .init("com.apple.screenIsUnlocked")).receive(on: RunLoop.main)
            .sink { [weak self] _ in guard let self, resumeAfterPause else { return }; resumeAfterPause = false; start() }.store(in: &bag)

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .rightMouseDown, .scrollWheel]
        let seen: (NSEvent) -> Void = { [weak self] e in
            guard let self, isTracking, prefs.yieldToTrackpad, practice == nil,
                  !pointer.isOwn(e) else { return }
            pointer.yieldToUser()
            if Date().timeIntervalSince(lastSync) > 0.1 {
                lastSync = Date()
                let u = Displays.shared.unit(PointerDriver.cursor)
                pipeline.edit { $0.syncPointer(to: u) }
            }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: seen) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { seen($0); return $0 }) { monitors.append(m) }
    }

    private func activated(_ a: NSRunningApplication) {
        guard a.activationPolicy == .regular, let id = a.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
        runner.activated(a)
        frontApp = (id, a.localizedName ?? id)
        // A board that is open stays open.
        let drawing = mode == .draw && (prefs.board != .overlay || !ink.document.isEmpty)
        if let p = activeProfile, isTracking, !drawing { setMode(p.mode) }
        pushMap()
    }

    private func tick() {
        let ok = Permissions.accessibility
        if ok != accessibility { accessibility = ok; updateRoute() }
        recordUsage()
    }
    private func recordUsage() {
        let now = Date()
        if isTracking, trackingState == .active { analytics.use(mode, seconds: min(now.timeIntervalSince(lastTick), 5)) }
        lastTick = now
    }

    func setLaunchAtLogin(_ on: Bool) {
        do { try LaunchAtLogin.set(on) } catch { stage.toast("Launch at login", error.localizedDescription, symbol: "exclamationmark.triangle") }
        launchAtLogin = LaunchAtLogin.isOn
    }

    func quit() { stop(); savePreferences(); analytics.save() }
}

/// Sends pointer and window intents to the Mac. Used on the camera queue only, which is what makes it safe to share.
final class SystemRouter: @unchecked Sendable {
    let pointer: PointerDriver, windows: WindowControl
    var isOn = false
    init(_ p: PointerDriver, _ w: WindowControl) { pointer = p; windows = w }

    func send(_ intents: [Intent]) {
        guard isOn else { return }
        for i in intents {
            switch i {
            case .move(let p): pointer.move(to: Displays.shared.point(p))
            case .press(let p, let n): pointer.press(at: Displays.shared.point(p), clicks: n)
            case .release(let p): pointer.release(at: Displays.shared.point(p))
            case .rightClick(let p): pointer.rightClick(at: Displays.shared.point(p))
            case .scroll(let x, let y): pointer.scroll(dx: x, dy: y)
            case .grab(let p): windows.grab(at: Displays.shared.point(p))
            case .drag(let p): windows.drag(to: Displays.shared.point(p))
            case .drop(let p): windows.drop(at: Displays.shared.point(p))
            default: break
            }
        }
    }
}

enum Sounds {
    private static let click: NSSound? = { let s = NSSound(named: "Tink"); s?.volume = 0.35; return s }()
    static func tick() { click?.stop(); click?.play() }
}
