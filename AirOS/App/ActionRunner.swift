import AppKit

/// Carries out discrete actions.
@MainActor final class ActionRunner {
    private unowned let model: AppModel
    private var recent: [NSRunningApplication] = []      // most recently used first
    private var cycle: (apps: [NSRunningApplication], index: Int, time: Date)?

    init(model: AppModel) { self.model = model }

    func activated(_ a: NSRunningApplication) {
        guard a.activationPolicy == .regular else { return }
        if let c = cycle, Date().timeIntervalSince(c.time) < 2.5 { return }   // do not reorder while swiping through apps
        recent.removeAll { $0 == a }; recent.insert(a, at: 0)
    }

    func run(_ a: Action, confirmed: Bool = false) {
        if a.needsConfirmation && !confirmed { model.ask(a); return }
        let needsAccess: Bool
        switch a {
        case .none, .openApp, .mode, .undo, .redo, .clearInk, .commandWheel, .appLauncher, .missionControl, .mute: needsAccess = false
        default: needsAccess = true
        }
        if needsAccess && !model.accessibility {
            model.stage.toast("Accessibility is off", "Switch AirOS on in System Settings", symbol: "lock.shield")
            return
        }
        model.did(nil, a.title, at: nil)
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        var symbol = "hand.tap"

        switch a {
        case .none: return
        case .nextSlide: Keyboard.press(Keyboard.right); symbol = "chevron.right"; model.stage.startTimer()
        case .previousSlide: Keyboard.press(Keyboard.left); symbol = "chevron.left"
        case .startSlideshow:
            switch front {
            case "com.apple.iWork.Keynote": Keyboard.press(35, [.maskCommand, .maskAlternate])     // ⌥⌘P
            case "com.apple.Preview": Keyboard.press(3, [.maskCommand, .maskShift])                // ⇧⌘F
            default: Keyboard.press(Keyboard.returnKey, .maskCommand)                              // PowerPoint and Google Slides
            }
            model.stage.startTimer(); symbol = "play.rectangle"
        case .endSlideshow: Keyboard.press(Keyboard.escape); symbol = "stop"
        case .playPause: MediaControl.press(.play); symbol = "playpause.fill"
        case .nextTrack: MediaControl.press(.next); symbol = "forward.end.fill"
        case .previousTrack: MediaControl.press(.previous); symbol = "backward.end.fill"
        case .volumeUp: model.adjust(.volume, 3); return
        case .volumeDown: model.adjust(.volume, -3); return
        case .mute: MediaControl.isMuted.toggle(); symbol = MediaControl.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
        case .brightnessUp: model.adjust(.brightness, 1); return
        case .brightnessDown: model.adjust(.brightness, -1); return
        case .pageDown: Keyboard.press(Keyboard.pageDown); symbol = "arrow.down.doc"
        case .pageUp: Keyboard.press(Keyboard.pageUp); symbol = "arrow.up.doc"
        case .goBack: Keyboard.press(33, .maskCommand); symbol = "arrow.left"
        case .goForward: Keyboard.press(30, .maskCommand); symbol = "arrow.right"
        case .nextApp: switchApp(1); return
        case .previousApp: switchApp(-1); return
        case .nextDesktop: Keyboard.press(Keyboard.right, .maskControl); symbol = "rectangle.righthalf.inset.filled.arrow.right"
        case .previousDesktop: Keyboard.press(Keyboard.left, .maskControl); symbol = "rectangle.lefthalf.inset.filled.arrow.left"
        case .missionControl: open(path: "/System/Applications/Mission Control.app"); symbol = "rectangle.3.group"
        case .appLauncher: model.pipeline.edit { $0.openWheel() }; model.stage.openWheel(.apps); return
        case .commandWheel: model.pipeline.edit { $0.openWheel() }; model.stage.openWheel(.commands); return
        case .snapLeft: model.windows.place(.left, done: report("Snap left")); return
        case .snapRight: model.windows.place(.right, done: report("Snap right")); return
        case .maximize: model.windows.place(.full, done: report("Maximize")); return
        case .minimize: model.windows.minimize(done: report("Minimize")); return
        case .closeWindow: model.windows.close(done: report("Close window")); return
        case .spotlight: Keyboard.press(Keyboard.space, .maskCommand); symbol = "magnifyingglass"
        case .screenshot:
            // ⇧⌘3 saves the picture with the user's own screenshot settings. Annotations are on screen, so they are included.
            model.stage.hideForScreenshot()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                Keyboard.press(20, [.maskCommand, .maskShift])
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.model.stage.showAfterScreenshot() }
            }
            return
        case .lockScreen: Keyboard.press(12, [.maskCommand, .maskControl]); return
        case .confirm: Keyboard.press(Keyboard.returnKey); symbol = "return"
        case .cancel: Keyboard.press(Keyboard.escape); symbol = "escape"
        case .undo: if model.ink.isInUse { model.ink.undo() } else if model.accessibility { Keyboard.press(6, .maskCommand) }; symbol = "arrow.uturn.backward"
        case .redo: if model.ink.isInUse { model.ink.redo() } else if model.accessibility { Keyboard.press(6, [.maskCommand, .maskShift]) }; symbol = "arrow.uturn.forward"
        case .clearInk: model.ink.clear(); symbol = "eraser"
        case .mode(let m): model.setMode(m); return
        case .openApp(let id, let name): openApp(id, name); return
        case .shortcut(let s): Keyboard.press(s); symbol = "keyboard"
        }
        model.stage.toast(a.title, nil, symbol: symbol)
    }

    private func report(_ name: String) -> (Bool) -> Void {
        { [weak self] ok in self?.model.stage.toast(name, ok ? nil : "This window does not allow it", symbol: ok ? "macwindow" : "exclamationmark.triangle") }
    }

    func openApp(_ id: String, _ name: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            model.stage.toast(name, "Not installed on this Mac", symbol: "questionmark.app"); return
        }
        model.stage.toast(name, nil, symbol: "arrow.up.forward.app")
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] app, error in
            DispatchQueue.main.async {
                if let app { self?.model.windows.activate(app) }
                if let error { self?.model.stage.toast(name, error.localizedDescription, symbol: "exclamationmark.triangle") }
            }
        }
    }
    private func open(path: String) { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init()) }

    /// Goes through apps in the order they were last used, like holding ⌘ and pressing Tab.
    private func switchApp(_ step: Int) {
        if cycle == nil || Date().timeIntervalSince(cycle!.time) > 2.5 {
            let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0 != .current }
            let known = recent.filter(running.contains)
            cycle = (known + running.filter { !known.contains($0) }, 0, Date())
        }
        guard var c = cycle, c.apps.count > 1 else { return }
        c.index = (c.index + step + c.apps.count) % c.apps.count
        c.time = Date()
        cycle = c
        let app = c.apps[c.index]
        model.windows.activate(app)
        model.stage.toast(app.localizedName ?? "App", nil, symbol: "square.stack", icon: app.icon)
    }
}
