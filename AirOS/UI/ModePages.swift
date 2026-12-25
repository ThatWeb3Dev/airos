import SwiftUI

/// Header button that switches to a mode.
struct UseMode: View {
    @EnvironmentObject var model: AppModel
    let mode: Mode
    var body: some View {
        HStack(spacing: 12) {
            if model.mode == mode && model.isTracking { Label("In use now", systemImage: "checkmark").font(.body13).foregroundStyle(Palette.cyan).frame(height: 34) }
            else { Button("Use \(mode.title)") { model.setMode(mode); model.start() }.buttonStyle(PrimaryButton()) }
            if !model.accessibility { Button("Allow Accessibility access") { Permissions.requestAccessibility(); Permissions.open("Privacy_Accessibility") }.buttonStyle(QuietButton()) }
        }
    }
}

struct ActionMenu: View {
    @Binding var action: Action
    var choices = Action.choices
    @Local private var recording = false
    var body: some View {
        Menu {
            ForEach(choices) { a in Button(a.title) { action = a } }
            Divider()
            Button("Open an app…") { if let a = AppPicker.choose() { action = .openApp(bundleID: a.id, name: a.name) } }
            Button("Press a keyboard shortcut…") { recording = true }
        } label: { Text(action.title).frame(maxWidth: .infinity, alignment: .leading) }
            .frame(width: 220)
            .popover(isPresented: $recording) {
                VStack(spacing: 10) {
                    Text("Press the shortcut").font(.body13)
                    ShortcutField(value: nil) { s in action = .shortcut(s); recording = false }.frame(width: 170)
                }.padding(18)
            }
    }
}

/// Edits which action each free gesture runs in one mode or one app profile.
struct BindingsEditor: View {
    let mode: Mode
    @Binding var bindings: Bindings
    var inherited: Bindings?
    @EnvironmentObject var model: AppModel

    private var triggers: [Trigger] {
        Trigger.all.filter { if case .pose(let p) = $0 { return !mode.reserved.contains(p) && p != model.prefs.wheelPose } else { return true } }
    }
    var body: some View {
        VStack(spacing: 8) {
            ForEach(triggers) { t in
                Row(title: t.title) {
                    if inherited != nil, bindings[t] != nil { Button("Reset") { bindings[t] = nil }.buttonStyle(.link).font(.note) }
                    ActionMenu(action: Binding(get: { bindings[t] ?? inherited?[t] ?? .none }, set: { bindings[t] = $0 }))
                }
            }
        }
    }
}
struct ModeBindings: View {
    @EnvironmentObject var model: AppModel
    let mode: Mode
    @Local private var open = false
    var body: some View {
        Group_(title: "Gesture assignments", note: "Gestures that \(mode.title) uses for its own controls are not listed, so they cannot clash.") {
            DisclosureGroup(open ? "Hide assignments" : "Change assignments", isExpanded: $open) {
                BindingsEditor(mode: mode, bindings: Binding(get: { model.prefs.bindings(mode) }, set: { model.prefs.modeBindings[mode.rawValue] = $0 })).padding(.top, 10)
                HStack { Spacer(); Button("Restore defaults") { model.prefs.modeBindings[mode.rawValue] = nil }.buttonStyle(QuietButton()) }.padding(.top, 8)
            }.font(.body13)
        }
    }
}

struct MousePage: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Page(title: "Air Mouse", detail: "Your index finger moves the cursor in every app.") {
            UseMode(mode: .mouse)
            SimplePanel()
            if !model.prefs.simple { Group_(title: "Gestures") {
                GestureList(lines: [
                    (.point, "Move your index finger", "Move the cursor"),
                    (.pinch, "Pinch index finger and thumb", "Click"),
                    (.pinch, "Pinch twice quickly", "Double-click"),
                    (.pinch, "Hold the pinch and move", "Drag and drop"),
                    (.middlePinch, "Pinch middle finger and thumb", "Right-click"),
                    (.twoFingers, "Index and middle finger together, move up, down or sideways", "Scroll"),
                    (.tripod, "Thumb, index and middle finger: spread or close. Or pinch with both hands and pull apart.", "Zoom in or out"),
                    (.openPalm, "Show your open hand", "Rest without moving the cursor"),
                    (.fist, "Hold a fist for a moment", "Switch control on or off"),
                ])
            } }
            Group_(title: "Cursor") {
                if !model.prefs.simple { PickerRow(title: "Movement", note: "Direct maps your hand area to the screen. Trackpad moves relative to where the cursor is, and an open hand lets you reposition.", value: $model.prefs.pointerStyle, options: PointerMapper.Style.allCases) { $0.title } }
                SliderRow(title: "Speed", value: $model.prefs.cursorSpeed, range: 0.5...2.5) { String(format: "%.1f×", $0) }
                if model.prefs.pointerStyle == .relative && !model.prefs.simple { SliderRow(title: "Acceleration", note: "Fast movements travel further.", value: $model.prefs.acceleration, range: 0...2) }
                if model.prefs.simple { SliderRow(title: "Scroll speed", value: $model.prefs.scrollSpeed, range: 0.3...3) { String(format: "%.1f×", $0) }; ToggleRow(title: "Wave down to go down the page", isOn: $model.prefs.naturalScroll) }
                SliderRow(title: "Stabilization", note: "Higher is steadier, lower reacts faster.", value: $model.prefs.stabilization)
                ToggleRow(title: "Precision mode", note: "Slows the cursor for small targets. Shortcut: \(model.prefs.shortcut(.precision).title)", isOn: $model.prefs.precision)
                ToggleRow(title: "Cover all displays", isOn: $model.prefs.allDisplays)
                ToggleRow(title: "Give way to the trackpad", note: "Hand control pauses for a moment whenever you touch the trackpad or mouse.", isOn: $model.prefs.yieldToTrackpad)
            }
            if !model.prefs.simple { CalibrationPanel(); ModeBindings(mode: .mouse) }
        }
    }
}

struct CalibrationPanel: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var calibrator = Calibrator()
    @Local private var running = false
    var body: some View {
        Group_(title: "Hand area", note: "The part of the camera picture that covers your whole screen.") {
            if running {
                CalibrationView(calibrator: calibrator, live: model.live) { finish() }.frame(maxWidth: 560)
                Button("Cancel") { finish() }.buttonStyle(QuietButton())
            } else {
                HStack(spacing: 10) {
                    Button("Calibrate") { model.start(); calibrator.restart(); model.beginPractice(calibrator); running = true }.buttonStyle(QuietButton())
                    Button("Use the default area") { model.prefs.region = Preferences().region }.buttonStyle(QuietButton())
                }
            }
        }.onDisappear { if running { finish() } }
    }
    private func finish() { running = false; model.endPractice() }
}

struct CalibrationView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var calibrator: Calibrator
    @ObservedObject var live: LiveState
    var done: () -> Void
    var body: some View {
        let aspect = live.aspect, trail = calibrator.trail
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                CameraStage(live: live)
                Canvas { c, s in
                    func at(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / aspect * s.width, y: p.y * s.height) }
                    var path = Path()
                    for (i, p) in trail.enumerated() { i == 0 ? path.move(to: at(p)) : path.addLine(to: at(p)) }
                    c.stroke(path, with: .color(Palette.cyan), style: .init(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }.allowsHitTesting(false)
                if let r = calibrator.region { RegionView(region: r, aspect: live.aspect) }
            }
            if let r = calibrator.region {
                HStack { Text("This area will cover your screen.").font(.body13); Spacer(); Button("Try again") { calibrator.restart() }.buttonStyle(QuietButton()); Button("Use this area") { model.prefs.region = r; done() }.buttonStyle(PrimaryButton()) }
            } else if calibrator.failed {
                HStack { Text("The movement was too small. Make bigger circles.").font(.body13); Spacer(); Button("Try again") { calibrator.restart() }.buttonStyle(PrimaryButton()) }
            } else {
                Text("Sit as you normally do. Point with your index finger and draw a large, comfortable circle over and over.").font(.body13).foregroundStyle(Palette.dim)
                Meter(value: calibrator.progress)
            }
        }
    }
}

struct PresentationPage: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Page(title: "Air Presentation", detail: "Works in PowerPoint, Keynote, PDF viewers and browser slides, because it uses their arrow keys. Keep the slide show in front.") {
            UseMode(mode: .presentation)
            Group_(title: "Gestures") {
                GestureList(lines: [
                    (.openPalm, "Swipe your open hand to the right", "Next slide"),
                    (.openPalm, "Swipe your open hand to the left", "Previous slide"),
                    (.point, "Point with your index finger", "Laser pointer"),
                    (.pinch, "Pinch and move", "Draw on the slide"),
                    (.fist, "Make a fist briefly", "Clear the drawings"),
                    (.fist, "Hold a still fist for 1.6 seconds", "Switch control off"),
                ])
            }
            Group_(title: "Timer") {
                ToggleRow(title: "Show the timer over the slides", isOn: $model.prefs.showTimer)
                Row(title: "Length", note: "Starts with the first slide change. Turns amber in the last minute.") {
                    Stepper("\(model.prefs.timerMinutes) minutes", value: $model.prefs.timerMinutes, in: 1...180).font(.body13)
                }
                HStack(spacing: 10) {
                    Button("Start now") { model.stage.resetTimer(); model.stage.startTimer() }.buttonStyle(QuietButton())
                    Button("Reset") { model.stage.resetTimer() }.buttonStyle(QuietButton())
                }
            }
            ModeBindings(mode: .presentation)
        }
    }
}

struct DrawPage: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var ink: InkModel
    var body: some View {
        Page(title: "Air Draw", detail: "Write and draw in the air, on a board or straight over other apps.") {
            HStack(spacing: 10) {
                Button("Open the canvas") { model.stage.openBoard() }.buttonStyle(PrimaryButton())
                Button("Export PNG") { ink.export(.png) }.buttonStyle(QuietButton()).disabled(ink.document.isEmpty)
                Button("Export PDF") { ink.export(.pdf) }.buttonStyle(QuietButton()).disabled(ink.document.isEmpty)
            }
            Group_(title: "Gestures") {
                GestureList(lines: [
                    (.point, "Move your index finger", "Move the brush"),
                    (.pinch, "Pinch to start, open to stop", "Draw"),
                    (.fist, "Make a fist and move it", "Erase"),
                    (.peace, "Hold a peace sign, point at a colour or size, then pinch", "Brush menu"),
                    (.openPalm, "Swipe your open hand left or right", "Undo or redo"),
                    (.thumbsDown, "Hold for one second", "Clear everything"),
                ])
            }
            Group_(title: "Surface and overlay") {
                PickerRow(title: "Draw on", value: $model.prefs.board, options: Board.allCases) { $0.title }
                SliderRow(title: "Overlay opacity", value: $model.prefs.overlayOpacity, range: 0.2...1)
                ToggleRow(title: "Click through the overlay", note: "When this is off, the overlay takes clicks and you can also draw with the trackpad.", isOn: $model.prefs.clickThrough)
                Row(title: "Annotated screenshot", note: "Saves the screen together with your drawing, where your screenshots normally go.") { Button("Take screenshot") { model.runner.run(.screenshot) }.buttonStyle(QuietButton()) }
                Row(title: "Clear annotations", note: "Shortcut: \(model.prefs.shortcut(.clear).title)") { Button("Clear") { ink.clear() }.buttonStyle(QuietButton()).disabled(ink.document.isEmpty) }
            }
            Group_(title: "Ink") {
                PickerRow(title: "Tool", note: "The highlighter draws a wide, see-through line.", value: $model.prefs.inkTool, options: InkTool.allCases) { $0.title }
                SliderRow(title: "Thickness", value: $model.prefs.inkWidth, range: 2...24) { "\(Int($0)) pt" }
                ToggleRow(title: "Correct shapes", note: "Large lines, arrows, circles, ellipses, triangles and rectangles become clean shapes. Handwriting stays as it is.", isOn: $model.prefs.correctShapes)
                ToggleRow(title: "Particles", isOn: $model.prefs.particles)
            }
            Group_(title: "Handwriting", note: "Reads your writing on this Mac. It handles clear words well. Formulas and symbols often come out wrong.") {
                HStack(spacing: 10) { Button(ink.isReading ? "Reading" : "Read handwriting") { ink.readHandwriting() }.buttonStyle(QuietButton()).disabled(ink.document.isEmpty || ink.isReading) }
                if let t = ink.recognizedText { Text(t).font(.system(size: 14)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12).background(.white.opacity(0.05), in: .rect(cornerRadius: 8)) }
            }
            ModeBindings(mode: .draw)
        }
    }
}

struct MediaPage: View {
    var body: some View {
        Page(title: "Air Media", detail: "Controls whatever is playing: Spotify, Music, or a video in the browser.") {
            UseMode(mode: .media)
            Group_(title: "Gestures") {
                GestureList(lines: [
                    (.openPalm, "Hold your open hand still, then raise or lower it", "Volume"),
                    (.twoFingers, "Two fingers together, raise or lower them", "Brightness"),
                    (.pinch, "Pinch and hold still for a moment", "Play or pause"),
                    (.openPalm, "Swipe right", "Next track"),
                    (.openPalm, "Swipe left", "Previous track"),
                    (.lShape, "Thumb and index finger out, turn your hand like a dial", "Skip in 5-second steps"),
                ])
            }
            Group_(title: "What works where") {
                note("Volume", "Works on the built-in speakers and most headphones. Displays connected by HDMI often have no volume that software can change.")
                note("Brightness", "Presses the brightness keys, so it works on the built-in display and Apple displays. macOS gives apps no supported way to read or set an exact value.")
                note("Skipping", "Spotify and Music jump by exact seconds, and macOS asks once for permission. Other players get the left and right arrow keys, which most of them use for skipping.")
            }
            ModeBindings(mode: .media)
        }
    }
    private func note(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(t).font(.system(size: 13, weight: .medium)); Text(d).font(.note).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true) }
    }
}

struct ScrollPage: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Page(title: "Air Scroll", detail: "Hands-free reading for articles, textbooks and PDFs.") {
            UseMode(mode: .scroll)
            Group_(title: "Gestures") {
                GestureList(lines: [
                    (.twoFingers, "Index and middle finger together, move up or down. Faster movement scrolls further, and a still hand stops.", "Scroll"),
                    (.twoFingers, "Move sideways", "Scroll sideways"),
                    (.openPalm, "Swipe up or down", "One page down or up"),
                    (.openPalm, "Swipe left or right", "Back or forward in the browser"),
                    (.point, "Point and pinch", "Move the cursor and click links"),
                ])
            }
            Group_(title: "Scrolling", note: "To scroll a long way, scroll, close your hand, move it back, and scroll again.") {
                SliderRow(title: "Speed", value: $model.prefs.scrollSpeed, range: 0.3...3) { String(format: "%.1f×", $0) }
                ToggleRow(title: "Content follows the hand", note: "Raising your hand moves the page up, as on a touch screen.", isOn: $model.prefs.naturalScroll)
            }
            ModeBindings(mode: .scroll)
        }
    }
}

struct WindowPage: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Page(title: "Air Window", detail: "Move, snap and switch windows.") {
            UseMode(mode: .window)
            Group_(title: "Gestures") {
                GestureList(lines: [
                    (.pinch, "Pinch anywhere on a window and move", "Move the window"),
                    (.pinch, "Let go at the left, right or top edge", "Snap to half or full screen"),
                    (.pinch, "Pinch without moving", "Click"),
                    (.openPalm, "Swipe left or right", "Switch between apps"),
                    (.three, "Swipe left or right with three fingers", "Switch desktops"),
                    (.openPalm, "Swipe up", "Mission Control"),
                    (.thumbsUp, "Hold", "Maximize"),
                    (.thumbsDown, "Hold", "Minimize"),
                    (.call, "Hold thumb and little finger out", "App launcher"),
                ])
            }
            Group_(title: "App launcher", note: "These apps appear in the launcher and in the command wheel.") { AppList(ids: $model.prefs.launcherApps, limit: 12) }
            Group_(title: "Good to know") {
                Text("Desktop switching presses ⌃← and ⌃→. If nothing happens, switch these on in System Settings under Keyboard, Keyboard Shortcuts, Mission Control. Some apps do not allow their windows to be resized.").font(.body13).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            }
            ModeBindings(mode: .window)
        }
    }
}

struct AppList: View {
    @Binding var ids: [String]
    let limit: Int
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 10)], alignment: .leading, spacing: 8) {
            ForEach(ids, id: \.self) { id in
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                HStack(spacing: 9) {
                    if let url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24) } else { Image(systemName: "questionmark.app").frame(width: 24) }
                    Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? "\(id), not installed").font(.body13).lineLimit(1)
                    Spacer(minLength: 0)
                    Button { ids.removeAll { $0 == id } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 20, height: 20) }.buttonStyle(.plain).foregroundStyle(Palette.dim).help("Remove")
                }.padding(.horizontal, 10).frame(height: 38).background(.white.opacity(0.05), in: .rect(cornerRadius: 8)).opacity(url == nil ? 0.5 : 1)
            }
        }
        Button("Add an app") { if let a = AppPicker.choose(), !ids.contains(a.id) { ids.append(a.id) } }.buttonStyle(QuietButton()).disabled(ids.count >= limit)
    }
}

enum AppPicker {
    @MainActor static func choose() -> (id: String, name: String)? {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications"); p.allowedContentTypes = [.application]; p.prompt = "Choose"
        guard p.runModal() == .OK, let u = p.url, let id = Bundle(url: u)?.bundleIdentifier else { return nil }
        return (id, FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: ""))
    }
}
