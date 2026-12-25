import SwiftUI

struct Onboarding: View {
    enum Step: Int, CaseIterable { case welcome, camera, accessibility, hand, area, click, scroll, swipe, ready }
    @EnvironmentObject var model: AppModel
    @Local private var step: Step
    @StateObject private var chooser = HandChooser()
    @StateObject private var calibrator = Calibrator()
    @StateObject private var pad = PracticePad()

    init(step: Step = .welcome) { _step = Local(wrappedValue: step) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) { ForEach(Step.allCases, id: \.self) { s in Capsule().fill(s.rawValue <= step.rawValue ? Palette.cyan : .white.opacity(0.13)).frame(height: 3) } }.frame(width: 360).padding(.top, 40)
                .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            Spacer(minLength: 20)
            content.frame(maxWidth: 760)
            Spacer(minLength: 20)
            HStack {
                if step != .welcome { Button("Back") { go(-1) }.buttonStyle(QuietButton()) }
                Spacer()
                if step != .ready && step != .welcome { Button("Skip") { go(1) }.buttonStyle(QuietButton()) }
                if step == .ready { Button("Activate AirOS") { finish() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction) }
                else { Button(step == .welcome ? "Set up AirOS" : "Continue") { go(1) }.buttonStyle(PrimaryButton()).disabled(!canContinue).keyboardShortcut(.defaultAction) }
            }.frame(maxWidth: 760).padding(.bottom, 34)
        }.padding(.horizontal, 40).onAppear { enter() }
    }

    private var canContinue: Bool {
        switch step {
        case .camera: Permissions.camera == .authorized && model.isTracking
        case .accessibility: model.accessibility
        case .hand: chooser.side != nil
        case .area: calibrator.region != nil
        case .click: pad.clicked >= 3
        case .scroll: pad.offset > 500
        case .swipe: pad.swipes >= 2
        default: true
        }
    }
    private func go(_ d: Int) {
        if d > 0, step == .area, let r = calibrator.region { model.prefs.region = r }
        if d > 0, step == .hand, let s = chooser.side { model.prefs.dominantHand = s }
        var next = step.rawValue + d
        while model.prefs.simple, let s = Step(rawValue: next), s == .area || s == .swipe { next += d }      // Simple controls need neither
        guard let s = Step(rawValue: next) else { return }
        withAnimation(.easeInOut(duration: 0.25)) { step = s }
        enter()
    }
    private func enter() {
        switch step {
        case .hand: model.start(); chooser.restart(); model.beginPractice(chooser)
        case .area: model.start(); calibrator.restart(); model.beginPractice(calibrator)
        case .click, .scroll, .swipe:
            model.start(); if step == .click { pad.reset() }
            model.beginPractice(pad); model.practiceMode(step == .click ? .mouse : step == .scroll ? .scroll : .presentation)
        default: if model.practice != nil { model.endPractice() }
        }
    }
    private func finish() { model.endPractice(); model.prefs.onboarded = true; model.stage.updateHUD(); model.start() }

    private func heading(_ t: String, _ d: String) -> some View {
        VStack(spacing: 9) { Text(t).font(.system(size: 31, weight: .light)); Text(d).font(.system(size: 14)).foregroundStyle(Palette.dim).multilineTextAlignment(.center).frame(maxWidth: 540).fixedSize(horizontal: false, vertical: true) }.padding(.bottom, 22)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            VStack(spacing: 0) {
                PoseGlyph(pose: .openPalm).frame(width: 210, height: 230).padding(.bottom, 28)
                heading("Your hands are the interface", "AirOS lets you point, click, scroll, present and draw by moving your hands in front of the camera. Setup takes about two minutes.")
            }
        case .camera:
            VStack(spacing: 0) {
                heading("Let AirOS see your hands", "The camera picture is analysed on this Mac and thrown away at once. It is never saved or sent anywhere. The green light next to the camera shows when it is on.")
                if model.isTracking { CameraStage(live: model.live).frame(maxWidth: 520) }
                else {
                    Button("Allow the camera") { model.start() }.buttonStyle(PrimaryButton())
                    if model.camera == .denied { Text("Access is off. Switch AirOS on in System Settings under Privacy & Security, Camera, then come back.").font(.body13).foregroundStyle(Palette.amber).padding(.top, 14) }
                }
            }
        case .accessibility:
            VStack(spacing: 0) {
                heading("Let AirOS move the cursor", "macOS protects the cursor and keyboard. In the window that opens, switch AirOS on in the list.")
                if model.accessibility { Label("Access allowed", systemImage: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(Palette.cyan) }
                else { Button("Open System Settings") { Permissions.requestAccessibility(); Permissions.open("Privacy_Accessibility") }.buttonStyle(PrimaryButton()); Text("AirOS notices on its own when access is on.").font(.note).foregroundStyle(Palette.dim).padding(.top, 12) }
            }
        case .hand:
            VStack(spacing: 0) {
                heading("Raise the hand you want to use", "Hold it open, palm towards the camera.")
                CameraStage(live: model.live).frame(maxWidth: 560)
                if let s = chooser.side {
                    HStack(spacing: 12) { Text("\(s.title) hand").font(.system(size: 17, weight: .medium)).foregroundStyle(Palette.cyan); Button("Use the \(s.other.rawValue) hand instead") { chooser.side = s.other }.buttonStyle(QuietButton()) }.padding(.top, 16)
                } else { Meter(value: chooser.progress).frame(width: 260).padding(.top, 22) }
            }
        case .area:
            VStack(spacing: 0) { heading("Find your comfortable area", "This decides how far you need to move to reach the corners of the screen."); CalibrationView(calibrator: calibrator, live: model.live) { go(1) }.frame(maxWidth: 580) }
        case .click:
            VStack(spacing: 0) {
                heading("Point and pinch", "Move the dot with your index finger. Touch your thumb with your index finger to click each circle in turn.")
                PadView(pad: pad) { size in
                    ForEach(pad.targets.indices, id: \.self) { i in
                        let done = i < pad.clicked, now = i == pad.clicked
                        Circle().fill(done ? Palette.cyan.opacity(0.3) : .clear).strokeBorder(now ? Palette.cyan : .white.opacity(done ? 0.1 : 0.25), lineWidth: now ? 2.5 : 1.5)
                            .overlay { if done { Image(systemName: "checkmark").foregroundStyle(Palette.cyan) } }.frame(width: 78, height: 78).position(x: pad.targets[i].x * size.width, y: pad.targets[i].y * size.height)
                    }
                }
            }
        case .scroll:
            VStack(spacing: 0) {
                heading(model.prefs.simple ? "Wave to scroll" : "Scroll with two fingers", model.prefs.simple ? "Open your hand and wave your fingers down to go down. Keep waving until you reach the end." : "Hold your index and middle finger together and move them up. Close your hand to bring it back down, then scroll again until you reach the end.")
                HStack(spacing: 24) {
                    PoseGlyph(pose: model.prefs.simple ? .openPalm : .twoFingers).frame(width: 110, height: 150)
                    VStack(spacing: 10) { ForEach(0..<14, id: \.self) { i in RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.06)).frame(height: 72).overlay(alignment: .leading) { Text(i == 13 ? "You made it" : "\(i + 1)").foregroundStyle(i == 13 ? Palette.cyan : Palette.dim).padding(.leading, 16) } } }
                        .offset(y: -pad.offset).frame(width: 400, height: 250, alignment: .top).clipped().animation(.easeOut(duration: 0.1), value: pad.offset).panel(12)
                }
            }
        case .swipe:
            VStack(spacing: 0) {
                heading("Swipe with an open hand", "Move your open hand quickly to the right for the next card, and to the left to go back.")
                HStack(spacing: 24) {
                    PoseGlyph(pose: .openPalm).frame(width: 120, height: 150)
                    ZStack { ForEach(0..<5, id: \.self) { i in RoundedRectangle(cornerRadius: 14).fill(Palette.raised).strokeBorder(Palette.cyan.opacity(i == pad.card ? 0.7 : 0.1)).overlay { Text("\(i + 1)").font(.system(size: 60, weight: .thin)) }.frame(width: 300, height: 190).offset(x: CGFloat(i - pad.card) * 325) } }
                        .frame(width: 400, height: 220).clipped().animation(.spring(duration: 0.4), value: pad.card)
                }
            }
        case .ready:
            VStack(spacing: 0) {
                heading("You are ready", (model.prefs.simple ? "" : "Hold a fist for a moment to switch control on or off. ") + "Press \(model.prefs.shortcut(.emergency).title) at any time to stop everything.")
                GestureList(lines: model.prefs.simple ? SimplePanel.lines : [(.point, "Point", "Move the cursor"), (.pinch, "Pinch", "Click, hold to drag"), (.twoFingers, "Two fingers", "Scroll"), (.fist, "Hold a fist", "Control on or off"), (model.prefs.wheelPose, "Hold \(model.prefs.wheelPose.title.lowercased())", "Command wheel"), (.openPalm, "Open hand", "Rest")]).panel(20)
                Text("Every gesture is in the Gesture Guide in the sidebar.").font(.body13).foregroundStyle(Palette.dim).padding(.top, 16)
            }
        }
    }
}

/// The practice surface with its own pointer.
private struct PadView<Content: View>: View {
    @ObservedObject var pad: PracticePad
    @ViewBuilder var content: (CGSize) -> Content
    var body: some View {
        GeometryReader { g in
            ZStack {
                FieldGrid()
                content(g.size)
                Circle().fill(pad.isDown ? Color.white : Palette.cyan).frame(width: pad.isDown ? 13 : 17, height: pad.isDown ? 13 : 17).shadow(color: Palette.cyan, radius: 10).position(x: pad.pointer.x * g.size.width, y: pad.pointer.y * g.size.height).animation(.linear(duration: 0.04), value: pad.pointer)
            }
        }.frame(height: 320).background(Palette.graphite, in: .rect(cornerRadius: 14)).clipShape(.rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.line))
    }
}
