import AppKit
import SwiftUI

/// What the floating layer above other apps shows, apart from ink.
@MainActor final class StageState: ObservableObject {
    struct Toast: Identifiable { let id = UUID(); var title: String; var detail: String?; var symbol: String; var icon: NSImage?; var level: Double? }
    @Published var toast: Toast?
    @Published var hold: (name: String, progress: Double)?
    @Published var snap: CGRect?
    @Published var timerStart: Date?
    @Published var showsTimer = false
    @Published var hidden = false
    @Published var toolbarShown = false
}

final class FloatingPanel: NSPanel {
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    convenience init(frame: CGRect, level: NSWindow.Level, clickThrough: Bool, resizable: Bool = false) {
        self.init(contentRect: frame, styleMask: resizable ? [.borderless, .nonactivatingPanel, .resizable] : [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = clickThrough
        hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
}

/// Owns every window that floats above other apps: ink on each display, the wheel, messages, the HUD and the drawing toolbar.
@MainActor final class Stage: NSObject, NSWindowDelegate {
    let state = StageState()
    let wheel = WheelModel()
    private unowned var model: AppModel!
    private var inkPanels: [(panel: FloatingPanel, view: InkView, frame: CGRect)] = []
    private var stagePanel: FloatingPanel!
    private var hud: FloatingPanel?
    private var toolbar: FloatingPanel?
    private var toastTask: Task<Void, Never>?
    private var placingHUD = false, ownWindowActive = false
    private var glowing = false

    func setUp(_ m: AppModel) {
        model = m
        wheel.model = m
        m.ink.changed = { [weak self] in self?.inkPanels.forEach { $0.view.refresh() } }
        rebuild()
    }

    /// Creates one ink window per display. Runs again when displays change.
    func rebuild() {
        inkPanels.forEach { $0.panel.close() }
        let height = NSScreen.screens.first?.frame.height ?? 0
        inkPanels = NSScreen.screens.map { s in
            let p = FloatingPanel(frame: s.frame, level: .screenSaver, clickThrough: true)
            let top = CGPoint(x: s.frame.minX, y: height - s.frame.maxY)
            let v = InkView(model: model, frame: CGRect(origin: .zero, size: s.frame.size), origin: top)
            p.contentView = v
            return (p, v, CGRect(origin: top, size: s.frame.size))
        }
        stagePanel?.close()
        let frame = NSScreen.screens.first?.frame ?? .zero
        stagePanel = FloatingPanel(frame: frame, level: .screenSaver + 1, clickThrough: true)
        stagePanel.contentView = NSHostingView(rootView: StageView(state: state, wheel: wheel).environmentObject(model))
        update(); updateHUD()
        inkPanels.forEach { $0.view.refresh() }
    }

    /// Shows, hides and restyles the windows to match the current mode and settings.
    func update() {
        guard model != nil else { return }
        let m = model!, drawing = m.mode == .draw && m.isTracking || boardIsOpen
        let board = drawing ? m.prefs.board : .overlay
        let needed = m.isTracking || drawing || !m.ink.document.isEmpty
        for (p, v, _) in inkPanels {
            let takesClicks = drawing && (board != .overlay || !m.prefs.clickThrough || !m.isTracking)
            p.ignoresMouseEvents = !takesClicks
            p.allowsKey = takesClicks
            v.layer?.backgroundColor = InkModel.background(board)
            p.alphaValue = board == .overlay ? m.prefs.overlayOpacity : 1
            if needed { p.orderFrontRegardless() } else { p.orderOut(nil) }
        }
        state.showsTimer = m.isTracking && m.mode == .presentation && m.prefs.showTimer
        if needed || wheel.isOpen || state.toast != nil || m.pending != nil { stagePanel.orderFrontRegardless() } else { stagePanel.orderOut(nil) }
        stagePanel.ignoresMouseEvents = !wheel.isOpen && m.pending == nil
        updateToolbar(visible: drawing)
        if hud?.isVisible == true { hud?.orderFrontRegardless() }
    }

    /// Opens the drawing surface from the app, also while tracking is off, so it can be used with the trackpad.
    private(set) var boardIsOpen = false
    func openBoard() {
        boardIsOpen = true
        if model.isTracking { model.setMode(.draw, announce: false) }
        update()
        if let p = inkPanels.first?.panel, p.allowsKey { p.makeKey(); p.makeFirstResponder(p.contentView) }     // so that Escape closes it
    }
    func closeBoard() {
        boardIsOpen = false
        model.ink.endAll()
        if model.mode == .draw { model.setMode(.mouse, announce: false) }
        update()
    }

    // MARK: Messages

    func toast(_ title: String, _ detail: String?, symbol: String, icon: NSImage? = nil) { show(.init(title: title, detail: detail, symbol: symbol, icon: icon)) }
    func level(_ title: String, _ v: Double, symbol: String) {
        if state.toast?.title == title, state.toast?.level != nil { state.toast?.level = v; state.toast?.symbol = symbol; expireToast() }
        else { show(.init(title: title, symbol: symbol, level: v)) }
    }
    private func show(_ t: StageState.Toast) {
        withAnimation(.spring(duration: 0.28)) { state.toast = t }
        stagePanel?.orderFrontRegardless()
        expireToast()
    }
    private func expireToast() {
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { state.toast = nil }
            try? await Task.sleep(for: .seconds(0.3))
            if !Task.isCancelled { update() }
        }
    }
    func hold(_ h: (name: String, progress: Double)?) {
        if h == nil && state.hold == nil { return }
        state.hold = h
    }
    func startTimer() { if state.timerStart == nil { state.timerStart = Date() } }
    func resetTimer() { state.timerStart = nil }

    // MARK: Cursor effects

    private func view(at p: CGPoint) -> InkView? { inkPanels.first { $0.frame.contains(p) }?.view }
    func pulse(at p: CGPoint, held: Bool = false) { if model.prefs.effects { view(at: p)?.pulse(at: p) }; if held { glowing = true } }
    func cursor(at p: CGPoint) {
        guard model.prefs.effects else { return }
        // The ring follows the cursor only while a pinch is held, so it stays out of the way otherwise.
        if glowing { inkPanels.forEach { $0.view.glow(at: $0.frame.contains(p) ? p : nil) } }
    }
    private var approaching = false
    func approach(_ closeness: Double) {
        let on = closeness > 0.15 && model.prefs.effects
        guard on || approaching else { return }
        approaching = on
        let c = PointerDriver.cursor
        inkPanels.forEach { $0.view.approach(at: on && $0.frame.contains(c) ? c : nil, closeness) }
    }
    func cursorReleased() { glowing = false; inkPanels.forEach { $0.view.glow(at: nil) } }

    func snapHint(_ z: WindowControl.Place?, at p: CGPoint) {
        guard let z, let d = Displays.shared.containing(p), let screen = NSScreen.screens.first else { if state.snap != nil { withAnimation { state.snap = nil } }; return }
        var r = d.visible
        if z != .full { r.size.width /= 2 }
        if z == .right { r.origin.x += r.width }
        guard CGRect(origin: .zero, size: screen.frame.size).intersects(r), state.snap != r else { return }
        withAnimation(.easeOut(duration: 0.15)) { state.snap = r }
    }

    // MARK: Wheel

    func openWheel(_ kind: WheelModel.Kind) {
        let size = NSScreen.screens.first?.frame.size ?? .zero, c = PointerDriver.cursor
        let r = WheelModel.radius + 60
        wheel.open(kind, at: CGPoint(x: clamp(c.x, r, max(r, size.width - r)), y: clamp(c.y, r, max(r, size.height - r))))
        update()
    }
    func selectWheel() { wheel.select() }
    func closeWheel() {
        guard wheel.isOpen else { return }
        wheel.close()
        model.pipeline.edit { $0.closeWheel() }
        update()
    }

    // MARK: Screenshots keep the ink and hide everything else

    func hideForScreenshot() { state.hidden = true; hud?.alphaValue = 0; toolbar?.alphaValue = 0 }
    func showAfterScreenshot() { state.hidden = false; hud?.alphaValue = 1; toolbar?.alphaValue = 1; toast("Screenshot taken", nil, symbol: "camera.viewfinder") }

    // MARK: HUD

    func updateHUD() {
        guard model != nil, model.prefs.showHUD, model.prefs.onboarded, !ownWindowActive else { hud?.orderOut(nil); return }
        if hud == nil {
            let p = FloatingPanel(frame: CGRect(x: 0, y: 0, width: 268, height: 122), level: .statusBar, clickThrough: false, resizable: true)
            p.minSize = CGSize(width: 210, height: 58); p.maxSize = CGSize(width: 460, height: 200)
            p.isMovableByWindowBackground = true
            p.contentView = NSHostingView(rootView: HUDView().environmentObject(model))
            p.delegate = self
            hud = p
            if model.prefs.hudCorner == .custom, let s = UserDefaults.standard.string(forKey: "hudFrame") { p.setFrame(NSRectFromString(s), display: false) }
        }
        if model.prefs.hudCorner != .custom, let v = NSScreen.screens.first?.visibleFrame, let p = hud {
            let s = p.frame.size, g: CGFloat = 16
            let left = model.prefs.hudCorner == .topLeft || model.prefs.hudCorner == .bottomLeft
            let top = model.prefs.hudCorner == .topLeft || model.prefs.hudCorner == .topRight
            placingHUD = true
            p.setFrameOrigin(CGPoint(x: left ? v.minX + g : v.maxX - s.width - g, y: top ? v.maxY - s.height - g : v.minY + g))
            placingHUD = false
        }
        hud?.orderFrontRegardless()
    }
    func windowDidMove(_ n: Notification) { hudChanged(moved: true) }
    func windowDidEndLiveResize(_ n: Notification) { hudChanged(moved: true) }
    private func hudChanged(moved: Bool) {
        guard !placingHUD, let p = hud, p.isVisible, NSEvent.pressedMouseButtons != 0 || p.inLiveResize else { return }
        UserDefaults.standard.set(NSStringFromRect(p.frame), forKey: "hudFrame")
        if model.prefs.hudCorner != .custom { model.prefs.hudCorner = .custom }
    }

    // MARK: Drawing toolbar

    private func updateToolbar(visible: Bool) {
        if state.toolbarShown != visible { state.toolbarShown = visible }
        guard visible else { toolbar?.orderOut(nil); return }
        if toolbar == nil {
            let p = FloatingPanel(frame: .zero, level: .screenSaver + 1, clickThrough: false)
            p.isMovableByWindowBackground = true
            // The bar grows upwards when recognised text is shown, so the panel has room for it and the bar sits at its bottom.
            let host = NSHostingView(rootView: InkToolbar(ink: model.ink).environmentObject(model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom))
            host.sizingOptions = []
            p.contentView = host
            toolbar = p
            if let v = NSScreen.screens.first?.visibleFrame {
                let w = min(InkToolbar.width, v.width)
                p.setFrame(CGRect(x: v.midX - w / 2, y: v.minY + 14, width: w, height: 220), display: true)
            }
        }
        toolbar?.orderFrontRegardless()
    }

    /// The HUD would only cover AirOS's own window, so it steps aside while that window is in use.
    func appActivated(_ active: Bool) {
        ownWindowActive = active && NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
        updateHUD()
    }
}

func + (l: NSWindow.Level, n: Int) -> NSWindow.Level { NSWindow.Level(rawValue: l.rawValue + n) }
