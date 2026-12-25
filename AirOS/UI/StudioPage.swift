import SwiftUI

struct StudioPage: View {
    @EnvironmentObject var model: AppModel
    @Local private var editing: CustomGesture? = nil
    @Local private var test: RecognitionTest? = nil

    var body: some View {
        Page(title: "Gesture Studio", detail: "Give your own hand signs an action. They work in every mode, unless the mode needs that sign for itself.") {
            HStack(spacing: 10) {
                Button("New gesture") { editing = CustomGesture(name: "", source: .pose(.call), action: .none) }.buttonStyle(PrimaryButton())
                Button("Test my gestures") { begin(RecognitionTest(model.prefs.customGestures.filter(\.isEnabled), analytics: model.analytics)) }.buttonStyle(QuietButton()).disabled(!model.prefs.customGestures.contains(where: \.isEnabled))
                Button("Test the built-in gestures") { begin(RecognitionTest(nil, analytics: model.analytics)) }.buttonStyle(QuietButton())
            }
            if let test { TestView(test: test, live: model.live) { self.test = nil; model.endPractice() } }
            ForEach($model.prefs.customGestures) { $g in
                HStack(spacing: 16) {
                    glyph(g).frame(width: 46, height: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) { Text(g.name).font(.system(size: 14, weight: .medium)); if g.isExperimental { Text("Experimental").font(.system(size: 11)).foregroundStyle(Palette.amber) } }
                        Text(g.action.title).font(.body13).foregroundStyle(Palette.dim)
                        if let c = conflict(g) { Text(c).font(.note).foregroundStyle(Palette.amber) }
                    }
                    Spacer()
                    Button("Edit") { editing = g }.buttonStyle(QuietButton())
                    Toggle("Enabled", isOn: $g.isEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Palette.cyan)
                }.panel(14)
            }
            Group_(title: "Built-in signs and recorded signs") {
                Text("Built-in signs are recognised by checking each finger and work for most people straight away.").font(.body13).foregroundStyle(Palette.dim)
                Text("Recorded signs are experimental. AirOS compares your hand with one recording, so they depend on the angle and distance you recorded at, they cover still hand shapes and not movements, and two similar shapes can be confused. Test a recorded sign before you rely on it.").font(.body13).foregroundStyle(Palette.dim)
            }
        }
        .sheet(item: $editing) { g in GestureEditor(gesture: g, isNew: !model.prefs.customGestures.contains { $0.id == g.id }).environmentObject(model) }
        .onDisappear { if test != nil { test = nil; model.endPractice() } }
    }
    private func begin(_ t: RecognitionTest) { model.start(); model.beginPractice(t); test = t }

    @ViewBuilder private func glyph(_ g: CustomGesture) -> some View {
        switch g.source { case .pose(let p): PoseGlyph(pose: p); case .recorded(let s): ShapeGlyph(shape: s) }
    }
    private func conflict(_ g: CustomGesture) -> String? {
        guard case .pose(let p) = g.source else { return nil }
        if p == model.prefs.wheelPose { return "Opens the command wheel instead. Change that in Settings." }
        let modes = Mode.allCases.filter { m in m.reserved.contains(p) || (model.prefs.bindings(m)[.pose(p)] ?? .none) != .none }.map(\.title)
        return modes.isEmpty ? nil : "Has another meaning in \(modes.formatted(.list(type: .and)))"
    }
}

struct ShapeGlyph: View {
    let shape: RecordedShape
    var body: some View {
        Canvas { c, size in
            let xs = shape.points.map(\.x), ys = shape.points.map(\.y)
            guard xs.count == 21 else { return }
            let w = xs.max()! - xs.min()!, h = ys.max()! - ys.min()!, k = min((size.width - 8) / max(w, 0.1), (size.height - 8) / max(h, 0.1))
            func at(_ j: Joint) -> CGPoint { let p = shape.points[j.rawValue]; return CGPoint(x: size.width / 2 + (p.x - xs.min()! - w / 2) * k, y: size.height / 2 + (p.y - ys.min()! - h / 2) * k) }
            for (a, b) in Joint.bones { var p = Path(); p.move(to: at(a)); p.addLine(to: at(b)); c.stroke(p, with: .color(Palette.amber.opacity(0.8)), style: .init(lineWidth: 1.6, lineCap: .round)) }
        }
    }
}

struct GestureEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Local var gesture: CustomGesture
    let isNew: Bool
    @StateObject private var recorder = ShapeRecorder()
    @Local private var recording = false

    private var pose: Pose? { if case .pose(let p) = gesture.source { return p } else { return nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "New gesture" : "Edit gesture").font(.system(size: 19, weight: .medium))
            if recording { recordView } else {
                Row(title: "Name") { TextField("Name", text: $gesture.name).textFieldStyle(.roundedBorder).frame(width: 220) }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Hand sign").font(.body13)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        ForEach(Pose.bindable) { p in
                            Button { gesture.source = .pose(p); if gesture.name.isEmpty { gesture.name = p.title } } label: { tile(p.title, on: pose == p) { PoseGlyph(pose: p) } }.buttonStyle(.plain)
                        }
                        Button { model.start(); recorder.restart(); model.beginPractice(recorder); recording = true } label: {
                            tile("Record", on: pose == nil) { if case .recorded(let s) = gesture.source { ShapeGlyph(shape: s) } else { Image(systemName: "record.circle").font(.system(size: 24)).foregroundStyle(Palette.amber) } }
                        }.buttonStyle(.plain)
                    }
                }
                Row(title: "Action") { ActionMenu(action: $gesture.action) }
                SliderRow(title: "Minimum confidence", note: "Raise this if it fires by accident.", value: $gesture.threshold, range: 0.5...0.95)
                SliderRow(title: "Hold time", value: $gesture.holdTime, range: 0.3...2) { String(format: "%.1f s", $0) }
                HStack {
                    if !isNew { Button("Delete") { model.prefs.customGestures.removeAll { $0.id == gesture.id }; dismiss() }.buttonStyle(PrimaryButton(danger: true)) }
                    Spacer()
                    Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                    Button("Save gesture") { save() }.buttonStyle(PrimaryButton()).disabled(gesture.name.trimmingCharacters(in: .whitespaces).isEmpty || gesture.action == .none).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(24).frame(width: 560).background(Palette.void).foregroundStyle(Palette.text).preferredColorScheme(.dark)
            .onDisappear { if recording { model.endPractice() } }
    }
    private func tile(_ t: String, on: Bool, @ViewBuilder _ g: () -> some View) -> some View {
        VStack(spacing: 4) { g().frame(width: 46, height: 48); Text(t).font(.system(size: 11)).foregroundStyle(on ? Palette.text : Palette.dim).lineLimit(1) }
            .frame(maxWidth: .infinity).padding(.vertical, 8).background(on ? Palette.cyan.opacity(0.12) : Color.white.opacity(0.04), in: .rect(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Palette.cyan.opacity(0.7) : .clear)).contentShape(.rect)
    }
    private func save() {
        if let i = model.prefs.customGestures.firstIndex(where: { $0.id == gesture.id }) { model.prefs.customGestures[i] = gesture } else { model.prefs.customGestures.append(gesture) }
        dismiss()
    }
    private var recordView: some View {
        VStack(alignment: .leading, spacing: 14) {
            CameraStage(live: model.live)
            switch recorder.phase {
            case .countdown(let n): Text("Make the hand sign and hold it still. Recording starts in \(n).").font(.body13)
            case .recording(let p): Text("Recording. Hold still.").font(.body13).foregroundStyle(Palette.cyan); Meter(value: p)
            case .done: Text("Recorded.").font(.body13)
            case .failed(let why): Text(why).font(.body13).foregroundStyle(Palette.amber)
            }
            HStack {
                Spacer()
                Button("Cancel") { stopRecording() }.buttonStyle(QuietButton())
                if recorder.phase != .done { if case .failed = recorder.phase { Button("Record again") { recorder.restart() }.buttonStyle(PrimaryButton()) } }
                else {
                    Button("Record again") { recorder.restart() }.buttonStyle(QuietButton())
                    Button("Use this recording") { if let s = recorder.shape { gesture.source = .recorded(s); if gesture.name.isEmpty { gesture.name = "My gesture" } }; stopRecording() }.buttonStyle(PrimaryButton())
                }
            }
        }
    }
    private func stopRecording() { recording = false; model.endPractice() }
}

struct TestView: View {
    @ObservedObject var test: RecognitionTest
    @ObservedObject var live: LiveState
    let close: () -> Void
    var body: some View {
        Group_(title: test.isDone ? "Result" : "Show this sign", note: test.isDone ? nil : "Each sign has five seconds. Nothing on your Mac reacts during the test.") {
            if test.isDone {
                let ok = test.items.filter { $0.passed == true }.count
                Text("\(ok) of \(test.items.count) recognised").font(.system(size: 24, weight: .light))
                ForEach(test.items) { i in HStack(spacing: 8) { Image(systemName: i.passed == true ? "checkmark" : "xmark").foregroundStyle(i.passed == true ? Palette.cyan : Palette.amber).frame(width: 18); Text(i.name) }.font(.body13) }
            } else {
                let item = test.items[test.current]
                HStack(spacing: 20) {
                    VStack(spacing: 8) {
                        switch item.source { case .pose(let p): PoseGlyph(pose: p).frame(width: 130, height: 140); case .recorded(let s): ShapeGlyph(shape: s).frame(width: 130, height: 140) }
                        Text(item.name).font(.system(size: 16, weight: .medium))
                        Meter(value: test.match).frame(width: 130)
                        Text("\(test.current + 1) of \(test.items.count)").font(.note).foregroundStyle(Palette.dim)
                    }
                    CameraStage(live: live)
                }
                ProgressView(value: test.remaining).tint(Palette.dim)
            }
            Button(test.isDone ? "Close" : "Stop the test", action: close).buttonStyle(QuietButton())
        }
    }
}
