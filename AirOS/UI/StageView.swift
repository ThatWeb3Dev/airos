import SwiftUI

/// The transparent layer above other apps: wheel, messages, timer, confirmation.
struct StageView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var state: StageState
    @ObservedObject var wheel: WheelModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let r = state.snap {
                RoundedRectangle(cornerRadius: 14).fill(Palette.cyan.opacity(0.12)).strokeBorder(Palette.cyan.opacity(0.8), lineWidth: 2)
                    .frame(width: r.width - 16, height: r.height - 16).offset(x: r.minX + 8, y: r.minY + 8).transition(.opacity)
            }
            if wheel.isOpen {
                Color.black.opacity(0.001).onTapGesture { model.stage.closeWheel() }
                WheelView(wheel: wheel).position(wheel.center).transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            if state.showsTimer { TimerBadge(state: state).padding(.top, 42).padding(.leading, 20) }
            VStack(spacing: 10) {
                Spacer()
                if let a = model.pending { ConfirmView(action: a) }
                if let h = state.hold, !wheel.isOpen { HoldBadge(name: h.name, progress: h.progress) }
                if let t = state.toast { ToastView(toast: t).transition(.move(edge: .bottom).combined(with: .opacity)) }
            }.frame(maxWidth: .infinity).padding(.bottom, state.toolbarShown ? 176 : 96)
        }
        .opacity(state.hidden ? 0 : 1)
        .preferredColorScheme(.dark)
    }
}

struct GlassCapsule: ViewModifier {
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content.background(Color.black.opacity(0.55), in: .rect(cornerRadius: radius)).background(.ultraThinMaterial, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(LinearGradient(colors: [Palette.cyan.opacity(0.6), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom)))
    }
}
extension View { func glass(_ r: CGFloat = 18) -> some View { modifier(GlassCapsule(radius: r)) } }

private struct ToastView: View {
    let toast: StageState.Toast
    var body: some View {
        HStack(spacing: 13) {
            if let i = toast.icon { Image(nsImage: i).resizable().frame(width: 28, height: 28) }
            else { Image(systemName: toast.symbol).font(.system(size: 19)).foregroundStyle(Palette.cyan).frame(width: 28) }
            if let l = toast.level {
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.14)).overlay(alignment: .leading) { Capsule().fill(Palette.cyan).frame(width: max(6, g.size.width * l)) }
                }.frame(width: 190, height: 6)
                Text("\(Int((l * 100).rounded()))").font(.system(size: 15).monospacedDigit()).frame(width: 34, alignment: .trailing)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(toast.title).font(.system(size: 14, weight: .medium))
                    if let d = toast.detail { Text(d).font(.note).foregroundStyle(Palette.dim) }
                }
            }
        }.foregroundStyle(Palette.text).padding(.horizontal, 18).frame(minHeight: 52).glass(26)
    }
}

private struct HoldBadge: View {
    let name: String
    let progress: Double
    var body: some View {
        HStack(spacing: 10) {
            Circle().stroke(.white.opacity(0.15), lineWidth: 3).overlay { Circle().trim(from: 0, to: progress).stroke(Palette.cyan, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)) }.frame(width: 18, height: 18)
            Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
        }.padding(.horizontal, 14).frame(height: 38).glass(19)
    }
}

private struct ConfirmView: View {
    @EnvironmentObject var model: AppModel
    let action: Action
    var body: some View {
        VStack(spacing: 14) {
            Text("\(action.title)?").font(.system(size: 19, weight: .medium)).foregroundStyle(Palette.text)
            HStack(spacing: 26) {
                Button { model.confirmPending() } label: { choice(.thumbsUp, "Hold to confirm") }
                Button { model.cancelPending() } label: { choice(.thumbsDown, "Hold to cancel") }
            }.buttonStyle(.plain)
        }.padding(24).glass(20)
    }
    private func choice(_ p: Pose, _ t: String) -> some View {
        VStack(spacing: 6) { PoseGlyph(pose: p).frame(width: 74, height: 74); Text(t).font(.note).foregroundStyle(Palette.dim) }.contentShape(.rect)
    }
}

private struct TimerBadge: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var state: StageState
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let limit = Double(model.prefs.timerMinutes * 60), used = state.timerStart.map { t.date.timeIntervalSince($0) } ?? 0
            let left = limit - used
            HStack(spacing: 11) {
                Circle().stroke(.white.opacity(0.14), lineWidth: 3).overlay {
                    Circle().trim(from: 0, to: clamp(left / max(limit, 1), 0, 1)).stroke(left < 60 ? Palette.amber : Palette.cyan, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                }.frame(width: 22, height: 22)
                Text((left < 0 ? "+" : "") + clock(abs(left))).font(.system(size: 21, weight: .light).monospacedDigit()).foregroundStyle(left < 0 ? Palette.red : left < 60 ? Palette.amber : Palette.text)
            }.padding(.horizontal, 15).frame(height: 44).glass(22)
        }
    }
    private func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}

// MARK: - Wheel

struct WheelView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var wheel: WheelModel
    private let R = WheelModel.radius, inner: CGFloat = 74

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.62)).background(.ultraThinMaterial, in: .circle).frame(width: R * 2, height: R * 2)
            Circle().strokeBorder(AngularGradient(colors: [Palette.cyan, Palette.cyan.opacity(0.15), .white.opacity(0.5), Palette.cyan.opacity(0.15), Palette.cyan], center: .center), lineWidth: 1.4).frame(width: R * 2, height: R * 2)
            Circle().strokeBorder(Palette.cyan.opacity(0.12), lineWidth: 9).frame(width: R * 2 + 16, height: R * 2 + 16)
            if wheel.kind == .volume || wheel.kind == .brightness { dial } else { slices }
        }.frame(width: R * 2 + 30, height: R * 2 + 30)
    }

    private var slices: some View {
        ZStack {
            let n = wheel.items.count, step = 360 / Double(max(n, 1))
            if let s = wheel.selected {
                Slice(start: step * (Double(s) - 0.5), end: step * (Double(s) + 0.5), inner: inner / R)
                    .fill(RadialGradient(colors: [Palette.cyan.opacity(0.05), Palette.cyan.opacity(0.42)], center: .center, startRadius: inner, endRadius: R))
                    .overlay { Slice(start: step * (Double(s) - 0.5), end: step * (Double(s) + 0.5), inner: inner / R).stroke(Palette.cyan.opacity(0.9), lineWidth: 1.4) }
                    .frame(width: R * 2, height: R * 2)
            }
            ForEach(Array(wheel.items.enumerated()), id: \.element.id) { i, item in
                let a = (step * Double(i) - 90) * .pi / 180, on = wheel.selected == i
                Button { wheel.choose(i) } label: {
                    Group {
                        if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: 36, height: 36) }
                        else { Image(systemName: item.symbol).font(.system(size: 21)).foregroundStyle(item.color ?? (on ? .white : Palette.text)) }
                    }.frame(width: 52, height: 52).scaleEffect(on ? 1.2 : 1).contentShape(.circle)
                }.buttonStyle(.plain).accessibilityLabel(item.title)
                    .offset(x: cos(a) * (R + inner) / 2, y: sin(a) * (R + inner) / 2)
            }
            Circle().strokeBorder(.white.opacity(0.12)).frame(width: inner * 2, height: inner * 2)
            Text(wheel.selected.flatMap { wheel.items.indices.contains($0) ? wheel.items[$0].title : nil } ?? "Point, then pinch")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(wheel.selected == nil ? Palette.dim : Palette.text)
                .multilineTextAlignment(.center).lineLimit(3).frame(width: inner * 2 - 26)
            // Where the hand is, inside the middle of the wheel
            let d = min(wheel.hand.length / WheelSelector.deadZone, 1), len = max(wheel.hand.length, 0.001)
            Circle().fill(Palette.cyan).frame(width: 6, height: 6)
                .offset(x: wheel.hand.x / len * d * (inner - 7), y: wheel.hand.y / len * d * (inner - 7))
        }
    }

    private var dial: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75).stroke(.white.opacity(0.13), style: .init(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(135)).frame(width: R * 1.5)
            Circle().trim(from: 0, to: 0.75 * wheel.level).stroke(Palette.cyan, style: .init(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(135)).frame(width: R * 1.5)
            VStack(spacing: 5) {
                Image(systemName: wheel.kind == .volume ? "speaker.wave.2" : "sun.max").font(.system(size: 26)).foregroundStyle(Palette.cyan)
                if wheel.kind == .volume { Text("\(Int((wheel.level * 100).rounded()))").font(.system(size: 42, weight: .thin).monospacedDigit()).foregroundStyle(Palette.text) }
                Text("Raise or lower your hand.\nPinch when done.").font(.note).multilineTextAlignment(.center).foregroundStyle(Palette.dim)
            }
        }
    }
}

struct Slice: Shape {
    var start: Double, end: Double      // degrees clockwise from the top
    var inner: CGFloat                  // fraction of the radius
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), R = r.width / 2
        var p = Path()
        p.addArc(center: c, radius: R, startAngle: .degrees(start - 90), endAngle: .degrees(end - 90), clockwise: false)
        p.addArc(center: c, radius: R * inner, startAngle: .degrees(end - 90), endAngle: .degrees(start - 90), clockwise: true)
        p.closeSubpath()
        return p
    }
}

// MARK: - HUD and toolbar

struct HUDView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < 96
            VStack(alignment: .leading, spacing: compact ? 3 : 7) {
                HStack(spacing: 7) {
                    Circle().fill(color).frame(width: 7, height: 7)
                    Text(model.trackingState == .active ? model.mode.title : model.trackingState.rawValue).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.dim)
                    Spacer()
                    Button { model.toggleTracking() } label: { Image(systemName: model.isTracking ? "stop.fill" : "play.fill").font(.system(size: 10)).frame(width: 22, height: 22).background(.white.opacity(0.1), in: .circle) }
                        .help(model.isTracking ? "Stop tracking" : "Start tracking")
                    Button { model.prefs.showHUD = false } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 22, height: 22).background(.white.opacity(0.1), in: .circle) }.help("Hide")
                }.buttonStyle(.plain).foregroundStyle(Palette.text)
                Text(model.gesture == "None" ? "No gesture" : model.gesture).font(.system(size: compact ? 15 : 20, weight: .light)).foregroundStyle(model.gesture == "None" ? Palette.dim : Palette.text).lineLimit(1)
                if !compact {
                    Spacer(minLength: 0)
                    HStack(spacing: 6) { Text("Last action").foregroundStyle(Palette.dim); Text(model.lastAction).foregroundStyle(Palette.cyan).lineLimit(1) }.font(.note)
                }
            }.padding(13).frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }.glass(16).preferredColorScheme(.dark)
    }
    private var color: Color {
        switch model.trackingState { case .active: Palette.cyan; case .standby, .paused: Palette.amber; case .searching: .white.opacity(0.5); case .off: .white.opacity(0.25) }
    }
}

struct InkToolbar: View {
    static let width: CGFloat = 900
    @EnvironmentObject var model: AppModel
    @ObservedObject var ink: InkModel
    var body: some View {
        VStack(spacing: 10) {
            if let t = ink.recognizedText {
                HStack(alignment: .top, spacing: 12) {
                    ScrollView { Text(t).font(.system(size: 14)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 110)
                    Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string) }.buttonStyle(QuietButton())
                    Button { ink.dismissText() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).padding(.top, 9)
                }.padding(14).frame(width: 520).glass(16)
            }
            HStack(spacing: 12) {
                Picker("Surface", selection: $model.prefs.board) { ForEach(Board.allCases) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 136)
                HStack(spacing: 5) {
                    ForEach(InkColor.palette, id: \.name) { n, c in
                        Button { model.prefs.inkColor = c } label: {
                            Circle().fill(Color(cgColor: c.cgColor)).frame(width: 17, height: 17).overlay(Circle().strokeBorder(.white.opacity(0.35)))
                                .padding(3).overlay(Circle().strokeBorder(model.prefs.inkColor == c ? Palette.cyan : .clear, lineWidth: 2))
                        }.accessibilityLabel(n).help(n)
                    }
                }
                Slider(value: $model.prefs.inkWidth, in: 2...24) { Text("Thickness") }.labelsHidden().frame(width: 84).tint(Palette.cyan).help("Thickness")
                icon(model.prefs.inkTool == .pen ? "pencil.tip" : "highlighter", model.prefs.inkTool == .pen ? "Pen. Click for highlighter" : "Highlighter. Click for pen") { model.prefs.inkTool = model.prefs.inkTool == .pen ? .highlighter : .pen }
                icon("square.on.circle", "Correct shapes", on: model.prefs.correctShapes) { model.prefs.correctShapes.toggle() }
                Divider().frame(height: 22)
                icon("arrow.uturn.backward", "Undo", enabled: ink.document.canUndo) { ink.undo() }
                icon("arrow.uturn.forward", "Redo", enabled: ink.document.canRedo) { ink.redo() }
                icon("trash", "Clear", enabled: !ink.document.isEmpty) { ink.clear() }
                Divider().frame(height: 22)
                icon("text.viewfinder", "Read handwriting", enabled: !ink.document.isEmpty && !ink.isReading) { ink.readHandwriting() }
                Menu { Button("Export as PNG") { ink.export(.png) }; Button("Export as PDF") { ink.export(.pdf) } } label: { Image(systemName: "square.and.arrow.up") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26).disabled(ink.document.isEmpty).help("Export")
                Button("Done") { model.stage.closeBoard() }.buttonStyle(PrimaryButton())
            }.buttonStyle(.plain).padding(.horizontal, 14).frame(height: 54).glass(16).fixedSize()
        }.foregroundStyle(Palette.text).preferredColorScheme(.dark)
    }
    private func icon(_ s: String, _ help: String, on: Bool = false, enabled: Bool = true, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: s).font(.system(size: 14)).frame(width: 27, height: 27).foregroundStyle(on ? Palette.cyan : Palette.text).contentShape(.rect) }.disabled(!enabled).opacity(enabled ? 1 : 0.35).help(help).accessibilityLabel(help)
    }
}
