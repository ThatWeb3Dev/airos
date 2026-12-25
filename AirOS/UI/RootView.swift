import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case command, mouse, presentation, draw, media, scroll, window, studio, profiles, analytics, guide, settings
    var id: String { rawValue }
    var mode: Mode? { Mode(rawValue: rawValue) }
    var title: String {
        switch self {
        case .command: "Command Center"; case .studio: "Gesture Studio"; case .profiles: "Application Profiles"
        case .analytics: "Analytics"; case .guide: "Gesture Guide"; case .settings: "Settings"
        default: mode!.title
        }
    }
    var symbol: String {
        switch self {
        case .command: "viewfinder"; case .studio: "hand.draw"; case .profiles: "square.stack.3d.up"
        case .analytics: "chart.bar"; case .guide: "hand.raised.fingers.spread"; case .settings: "gearshape"
        default: mode!.symbol
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ZStack {
            Palette.void.ignoresSafeArea()
            if !model.prefs.onboarded { Onboarding() }
            else if model.cinematic { CinematicView(live: model.live) }
            else { HStack(spacing: 0) { Sidebar(); Rectangle().fill(Palette.line).frame(width: 1).ignoresSafeArea(); page.frame(maxWidth: .infinity, maxHeight: .infinity) } }
        }
        .foregroundStyle(Palette.text).preferredColorScheme(.dark).tint(Palette.cyan)
        .frame(minWidth: 1020, minHeight: 660)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in model.cinematic = false }
    }
    @ViewBuilder private var page: some View {
        switch model.section {
        case .command: CommandCenter(live: model.live)
        case .mouse: MousePage()
        case .presentation: PresentationPage()
        case .draw: DrawPage(ink: model.ink)
        case .media: MediaPage()
        case .scroll: ScrollPage()
        case .window: WindowPage()
        case .studio: StudioPage()
        case .profiles: ProfilesPage()
        case .analytics: AnalyticsPage(store: model.analytics)
        case .guide: GuidePage()
        case .settings: SettingsPage()
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("AirOS").font(.system(size: 20, weight: .medium))
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "").font(.note).foregroundStyle(Palette.dim)
            }.padding(.leading, 12).padding(.top, 46).padding(.bottom, 16)
            ForEach(Section.allCases) { s in
                if s == .mouse || s == .studio { Separator().padding(.vertical, 8).padding(.horizontal, 12) }
                Button { model.section = s } label: {
                    HStack(spacing: 10) {
                        Image(systemName: s.symbol).font(.system(size: 13)).frame(width: 20).foregroundStyle(model.section == s ? Palette.cyan : Palette.dim)
                        Text(s.title).font(.body13).foregroundStyle(model.section == s ? Palette.text : Palette.dim)
                        Spacer()
                        if let m = s.mode, m == model.mode, model.isTracking { Circle().fill(Palette.cyan).frame(width: 6, height: 6).accessibilityLabel("Active mode") }
                    }.padding(.horizontal, 12).frame(height: 32).background(model.section == s ? Color.white.opacity(0.075) : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
                }.buttonStyle(.plain)
            }
            Spacer()
            Button(model.isTracking ? "Stop tracking" : "Start tracking") { model.toggleTracking() }
                .buttonStyle(PrimaryButton(danger: model.isTracking)).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6)
            Text("Emergency stop: \(model.prefs.shortcut(.emergency).title)").font(.system(size: 11)).foregroundStyle(Palette.dim).padding(.leading, 8).padding(.top, 8).padding(.bottom, 16)
        }.padding(.horizontal, 10).frame(width: 224).background(Color.black.opacity(0.35)).ignoresSafeArea()
    }
}

// MARK: - Command Center

struct CommandCenter: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var live: LiveState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Command Center").font(.pageTitle)
                    Spacer()
                    Button { model.cinematic = true; if let w = NSApp.keyWindow, !w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) } } label: { Label("Cinematic mode", systemImage: "arrow.up.left.and.arrow.down.right") }.buttonStyle(QuietButton())
                }
                if !model.accessibility { AccessibilityNotice() }
                SimplePanel()
                HStack(alignment: .top, spacing: 16) {
                    CameraStage(live: live).layoutPriority(1)
                    Readouts(live: live).frame(width: 236)
                }
                ModeStrip()
                HStack(spacing: 28) {
                    status("Camera", model.camera.title, good: model.camera == .running)
                    status("Accessibility", model.accessibility ? "Allowed" : "Not allowed", good: model.accessibility)
                    status("Front app", model.frontApp?.name ?? "None", good: nil)
                    status("Profile", model.activeProfile?.name ?? (model.prefs.autoProfiles && !model.prefs.simple ? "None for this app" : "Off"), good: nil)
                    Spacer()
                }.panel(15)
            }.padding(.horizontal, 26).padding(.top, 34).padding(.bottom, 24)
        }
    }
    private func status(_ t: String, _ v: String, good: Bool?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.note).foregroundStyle(Palette.dim)
            HStack(spacing: 6) {
                if let good { Circle().fill(good ? Color.green : Palette.amber).frame(width: 7, height: 7) }
                Text(v).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
        }
    }
}

/// The three gestures of Simple controls, and the switch for all the others.
struct SimplePanel: View {
    @EnvironmentObject var model: AppModel
    static let lines: [(Pose, String, String)] = [(.point, "Index finger only", "Move the cursor"), (.pinch, "Thumb and index finger touch", "Click"), (.openPalm, "Wave your open fingers up or down", "Scroll up or down")]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToggleRow(title: "Simple controls", note: model.prefs.simple ? "Only these three gestures work, in every app. Close your hand to rest or to reposition it." : "All gestures are on. Each mode has its own.", isOn: $model.prefs.simple)
            if model.prefs.simple { ToggleRow(title: "Also click by holding still", note: "Keep the cursor on one spot for a second. Helpful if pinching is hard.", isOn: $model.prefs.dwellClick) }
            if model.prefs.simple { HStack(spacing: 14) { ForEach(Self.lines.indices, id: \.self) { i in GestureLine(pose: Self.lines[i].0, gesture: Self.lines[i].1, result: Self.lines[i].2) } } }
        }.panel(15, lit: model.prefs.simple)
    }
}

struct AccessibilityNotice: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "lock.shield").font(.system(size: 20)).foregroundStyle(Palette.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text("AirOS can see your hands but cannot move the cursor yet").font(.system(size: 13, weight: .semibold))
                Text("Switch AirOS on under Privacy & Security, Accessibility. If it is already on, remove it from the list with the minus button and add it again.").font(.note).foregroundStyle(Palette.dim)
            }
            Spacer()
            Button("Allow access") { Permissions.requestAccessibility(); Permissions.open("Privacy_Accessibility") }.buttonStyle(QuietButton())
        }.panel(14)
    }
}

struct Readouts: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var live: LiveState
    var body: some View {
        let f = live.feedback, on = model.isTracking
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Gesture").font(.note).foregroundStyle(Palette.dim)
                Text(on ? model.gesture : "None").font(.system(size: 24, weight: .light)).foregroundStyle(model.gesture == "None" ? Palette.dim : Palette.text).lineLimit(1).minimumScaleFactor(0.7)
                Meter(value: on ? f.pose.confidence : 0)
            }
            line("Mode", model.mode.title)
            line("Status", model.trackingState.rawValue, color: model.trackingState == .active ? Palette.cyan : model.trackingState == .paused ? Palette.amber : Palette.text)
            Separator()
            hand(.left, f); hand(.right, f)
            Separator()
            HStack(alignment: .top) { number("Frames per second", on ? String(format: "%.0f", live.stats.fps) : "–"); Spacer(); number("Latency, ms", on && live.stats.latencyMS > 0 ? String(format: "%.0f", live.stats.latencyMS) : "–") }
            line("Hand model", on ? String(format: "%.1f ms", live.stats.trackingMS) : "–")
            if live.stats.idle && on { Text("Slowed down to save power. Raise a hand to wake it.").font(.note).foregroundStyle(Palette.dim) }
        }.frame(maxWidth: .infinity, alignment: .leading).panel(16)
    }
    private func line(_ t: String, _ v: String, color: Color = Palette.text) -> some View {
        HStack { Text(t).foregroundStyle(Palette.dim); Spacer(); Text(v).foregroundStyle(color).monospacedDigit().lineLimit(1) }.font(.body13)
    }
    private func number(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(v).font(.readout); Text(t).font(.system(size: 11)).foregroundStyle(Palette.dim) }
    }
    private func hand(_ s: Side, _ f: Feedback) -> some View {
        let h = f.hands.first { $0.side == s }
        return HStack(spacing: 8) {
            Text("\(s.title) hand").foregroundStyle(h == nil ? Palette.dim : Palette.text)
            Spacer()
            if let h { Text("\(h.palmFacesCamera ? "Palm" : "Back"), \(Int((h.confidence * 100).rounded()))%").foregroundStyle(f.primary == s ? Palette.cyan : Palette.text).monospacedDigit() }
            else { Text("Not seen").foregroundStyle(Palette.dim) }
        }.font(.body13)
    }
}

struct Meter: View {
    let value: Double
    var body: some View {
        GeometryReader { g in Capsule().fill(.white.opacity(0.1)).overlay(alignment: .leading) { Capsule().fill(Palette.cyan).frame(width: g.size.width * clamp(value, 0, 1)) } }.frame(height: 3)
            .accessibilityLabel("Confidence \(Int(value * 100)) percent")
    }
}

struct ModeStrip: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Mode.allCases) { m in
                let on = model.mode == m
                Button { model.setMode(m) } label: {
                    VStack(spacing: 8) { Image(systemName: m.symbol).font(.system(size: 18)); Text(m.title).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                        .foregroundStyle(on ? Palette.cyan : Palette.dim).frame(maxWidth: .infinity).frame(height: 68)
                        .background(on ? Palette.cyan.opacity(0.1) : Palette.graphite, in: .rect(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Palette.cyan.opacity(0.6) : Palette.line)).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// MARK: - Cinematic mode

struct CinematicView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var live: LiveState
    @AppStorage("showVideo") private var showVideo = true

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                if model.isTracking && model.camera == .running {
                    let fit = max(g.size.width / live.aspect, g.size.height), size = CGSize(width: fit * live.aspect, height: fit)
                    ZStack {
                        if showVideo { CameraPreview(session: model.pipeline.camera.session).opacity(0.28) } else { FieldGrid() }
                        SkeletonView(hands: live.feedback.hands, primary: live.feedback.primary, aspect: live.aspect, pinch: live.feedback.pinch, effects: model.prefs.effects)
                    }.frame(width: size.width, height: size.height).position(x: g.size.width / 2, y: g.size.height / 2)
                } else {
                    FieldGrid()
                    Button("Start tracking") { model.start() }.buttonStyle(PrimaryButton())
                }
                Reticle(live: live).allowsHitTesting(false)
                VStack {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.gesture == "None" ? "Ready" : model.gesture).font(.system(size: 46, weight: .thin))
                            Text("\(model.mode.title), \(model.trackingState.rawValue.lowercased())").font(.system(size: 16)).foregroundStyle(Palette.cyan)
                        }
                        Spacer()
                        Button("Leave cinematic mode") { model.cinematic = false; if let w = NSApp.keyWindow, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) } }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                    }
                    Spacer()
                    HStack(alignment: .bottom, spacing: 44) {
                        reading(String(format: "%.0f", live.stats.fps), "frames per second")
                        reading(String(format: "%.0f", live.stats.latencyMS), "ms latency")
                        reading("\(Int((live.feedback.pose.confidence * 100).rounded()))", "% confidence")
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) { Text(model.lastAction).font(.system(size: 22, weight: .light)); Text("Last action").font(.note).foregroundStyle(Palette.dim) }
                    }
                }.padding(44)
            }.frame(width: g.size.width, height: g.size.height).clipped()
        }.ignoresSafeArea()
    }
    private func reading(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(v).font(.system(size: 38, weight: .thin).monospacedDigit()); Text(t).font(.note).foregroundStyle(Palette.dim) }
    }
}

/// A ring around the controlling palm. The arc shows confidence, and the tick shows how far the hand is turned.
private struct Reticle: View {
    @ObservedObject var live: LiveState
    var body: some View {
        let f = live.feedback, aspect = live.aspect
        Canvas { c, size in
            guard let h = f.hands.first(where: { $0.side == f.primary }) else { return }
            let fit = max(size.width / aspect, size.height)
            let o = CGPoint(x: (size.width - fit * aspect) / 2, y: (size.height - fit) / 2)
            let p = CGPoint(x: o.x + h.palmCenter.x * fit, y: o.y + h.palmCenter.y * fit), r = h.scale * fit * 1.75
            func arc(_ r: CGFloat, _ a: Double, _ b: Double) -> Path { Path { $0.addArc(center: p, radius: r, startAngle: .degrees(a), endAngle: .degrees(b), clockwise: false) } }
            c.stroke(arc(r, 0, 360), with: .color(Palette.cyan.opacity(0.18)), lineWidth: 1)
            c.stroke(arc(r, -90, -90 + 360 * f.pose.confidence), with: .color(Palette.cyan.opacity(0.9)), style: .init(lineWidth: 2.5, lineCap: .round))
            for i in 0..<72 { let a = Double(i) * 5; c.stroke(arc(r + 14, a, a + (i % 6 == 0 ? 1.2 : 0.5)), with: .color(.white.opacity(i % 6 == 0 ? 0.5 : 0.22)), lineWidth: 9) }
            let turn = h.roll * 180 / .pi - 90
            c.stroke(arc(r + 28, turn - 3, turn + 3), with: .color(Palette.cyan), lineWidth: 4)
        }
    }
}
