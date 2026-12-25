import AVFoundation
import Charts
import SwiftUI

struct ProfilesPage: View {
    @EnvironmentObject var model: AppModel
    @Local private var open: String? = nil
    var body: some View {
        Page(title: "Application Profiles", detail: "AirOS switches to the right mode when you change apps.") {
            ToggleRow(title: "Switch modes automatically", isOn: $model.prefs.autoProfiles).panel(14)
            ForEach($model.prefs.profiles) { $p in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 13) {
                        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: p.bundleID) { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 32, height: 32) }
                        else { Image(systemName: "app.dashed").font(.system(size: 24)).foregroundStyle(Palette.faint).frame(width: 32) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.system(size: 14, weight: .medium))
                            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: p.bundleID) == nil { Text("Not installed").font(.note).foregroundStyle(Palette.dim) }
                            else if !p.bindings.isEmpty { Text("\(p.bindings.count) changed \(p.bindings.count == 1 ? "gesture" : "gestures")").font(.note).foregroundStyle(Palette.dim) }
                        }
                        Spacer()
                        Picker("Mode", selection: $p.mode) { ForEach(Mode.allCases) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 160)
                        Button(open == p.id ? "Done" : "Gestures") { open = open == p.id ? nil : p.id }.buttonStyle(QuietButton())
                        Toggle("Enabled", isOn: $p.isEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Palette.cyan)
                    }
                    if open == p.id {
                        Separator()
                        BindingsEditor(mode: p.mode, bindings: $p.bindings, inherited: model.prefs.bindings(p.mode))
                        HStack { Spacer(); Button("Remove profile") { let id = p.id; model.prefs.profiles.removeAll { $0.id == id } }.buttonStyle(PrimaryButton(danger: true)) }
                    }
                }.panel(14)
            }
            HStack(spacing: 10) {
                Button("Add an app") { if let a = AppPicker.choose(), !model.prefs.profiles.contains(where: { $0.bundleID == a.id }) { model.prefs.profiles.append(AppProfile(bundleID: a.id, name: a.name, mode: .mouse)); open = a.id } }.buttonStyle(QuietButton())
                Button("Restore defaults") { model.prefs.profiles = AppProfile.defaults }.buttonStyle(QuietButton())
            }
        }
    }
}

struct AnalyticsPage: View {
    @ObservedObject var store: AnalyticsStore
    @Local private var confirming = false
    private var recent: [DayStats] {
        let known = Dictionary(uniqueKeysWithValues: store.log.days.map { ($0.day, $0) })
        return (0..<14).reversed().map { i in let k = AnalyticsLog.key(Calendar.current.date(byAdding: .day, value: -i, to: Date())!); return known[k] ?? DayStats(day: k) }
    }
    var body: some View {
        Page(title: "Analytics", detail: "Counts and times, kept in one file on this Mac. No pictures and no record of what you did in other apps.") {
            if store.log.totalGestures == 0 {
                VStack(alignment: .leading, spacing: 6) { Text("Nothing recorded yet").font(.system(size: 16, weight: .medium)); Text("Start tracking and use a few gestures. They show up here right away.").font(.body13).foregroundStyle(Palette.dim) }.frame(maxWidth: .infinity, alignment: .leading).panel()
            } else {
                HStack(spacing: 0) {
                    figure("\(store.log.totalGestures)", "gestures in total")
                    figure(duration(recent.last?.seconds ?? 0), "used today")
                    figure(store.log.averageLatency.map { String(format: "%.0f ms", $0) } ?? "–", "average latency")
                    figure(store.log.testRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", store.log.tests.isEmpty ? "no tests done yet" : "recognised in \(store.log.tests.count) tests")
                }.panel()
                Group_(title: "Gestures per day") { chart(recent, y: { Double($0.total) }) }
                Group_(title: "Minutes of use per day") { chart(recent, y: { $0.seconds / 60 }) }
                HStack(alignment: .top, spacing: 16) {
                    Group_(title: "Most used gestures") { bars(store.log.topGestures.prefix(7).map { ($0.name, Double($0.count), "\($0.count)") }) }
                    Group_(title: "Most used modes") { bars(store.log.modeTotals.map { ($0.mode.title, $0.seconds, duration($0.seconds)) }) }
                }
                Group_(title: "Today by hour") {
                    Chart(Array((recent.last?.hours ?? []).enumerated()), id: \.offset) { h, n in BarMark(x: .value("Hour", h), y: .value("Gestures", n), width: 12).foregroundStyle(Palette.cyan).cornerRadius(3) }
                        .chartXScale(domain: -0.5...23.5).chartXAxis { AxisMarks(values: [0, 6, 12, 18, 23]) { v in AxisValueLabel { Text("\(v.as(Int.self) ?? 0):00") } } }.frame(height: 110)
                }
            }
            Button("Erase all statistics") { confirming = true }.buttonStyle(QuietButton())
                .confirmationDialog("Erase all statistics?", isPresented: $confirming) { Button("Erase", role: .destructive) { store.erase() } } message: { Text("This cannot be undone.") }
        }
    }
    private func figure(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(v).font(.system(size: 27, weight: .light).monospacedDigit()); Text(t).font(.note).foregroundStyle(Palette.dim) }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func duration(_ s: Double) -> String { s < 60 ? "\(Int(s)) s" : s < 3600 ? "\(Int(s / 60)) min" : String(format: "%d h %02d min", Int(s) / 3600, Int(s) / 60 % 60) }
    private func chart(_ d: [DayStats], y: @escaping (DayStats) -> Double) -> some View {
        Chart(d) { BarMark(x: .value("Day", String($0.day.suffix(5))), y: .value("Value", y($0)), width: 16).foregroundStyle(Palette.cyan).cornerRadius(3) }
            .chartXAxis { AxisMarks { AxisValueLabel() } }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(Palette.line); AxisValueLabel() } }.frame(height: 140)
    }
    private func bars(_ rows: [(String, Double, String)]) -> some View {
        let top = rows.map(\.1).max() ?? 1
        return VStack(spacing: 9) {
            ForEach(rows.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 4) { HStack { Text(rows[i].0); Spacer(); Text(rows[i].2).foregroundStyle(Palette.dim).monospacedDigit() }.font(.body13); Meter(value: rows[i].1 / max(top, 0.001)) }
            }
        }
    }
}

struct GuidePage: View {
    @EnvironmentObject var model: AppModel
    private let basics: [(Pose, String, String)] = [
        (.point, "Index finger out, the others closed", "Move"), (.pinch, "Index finger and thumb touch", "Click, drag or draw"),
        (.middlePinch, "Middle finger and thumb touch", "Right-click"), (.twoFingers, "Index and middle finger side by side", "Scroll"),
        (.tripod, "Thumb, index and middle finger apart", "Zoom"), (.openPalm, "All fingers out", "Rest, or swipe"),
        (.fist, "All fingers closed, held still", "Control on or off"),
    ]
    var body: some View {
        Page(title: "Gesture Guide", detail: "Shown for the right hand. The left hand works the same way, mirrored.") {
            SimplePanel()
            if model.prefs.simple { Text("The gestures below work when Simple controls are off.").font(.body13).foregroundStyle(Palette.dim) }
            Group_(title: "The basics") { GestureList(lines: basics) }
            Group_(title: "Command wheel") {
                GestureList(lines: [(model.prefs.wheelPose, "Hold for half a second", "Open the wheel"), (.point, "Move towards an item", "Choose"), (.pinch, "Pinch", "Run it"), (.openPalm, "Hold your open hand", "Close the wheel")])
            }
            ForEach(Mode.allCases) { m in
                let b = model.prefs.bindings(m).filter { $0.value != .none }.sorted { $0.key.title < $1.key.title }
                if !b.isEmpty { Group_(title: m.title) { GestureList(lines: b.map { (glyph($0.key), $0.key.title, $0.value.title) }) } }
            }
            Group_(title: "Your own gestures") {
                GestureList(lines: model.prefs.customGestures.filter(\.isEnabled).map { g in if case .pose(let p) = g.source { return (p, g.name, g.action.title) } else { return (.none, "\(g.name), recorded", g.action.title) } })
            }
            Group_(title: "For the best tracking") {
                Text("Sit 40 to 80 cm from the camera with light on your hands, not behind you. Keep your whole hand in the picture and show your palm. Relax your hand between gestures: a loose, half-open hand does nothing.").font(.body13).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            }
            Button("Repeat the introduction") { model.prefs.onboarded = false }.buttonStyle(QuietButton())
        }
    }
    private func glyph(_ t: Trigger) -> Pose { switch t { case .pose(let p): p; case .swipe: .openPalm; case .swipe3: .three } }
}

struct SettingsPage: View {
    @EnvironmentObject var model: AppModel
    @Local private var cameras: [AVCaptureDevice] = []
    var body: some View {
        Page(title: "Settings", detail: "Changes apply right away.") {
            Group_(title: "Hands and gestures") {
                PickerRow(title: "Dominant hand", note: "Used when both hands are in view.", value: $model.prefs.dominantHand, options: Side.allCases) { $0.title }
                ToggleRow(title: "Swap left and right", note: "Only if AirOS keeps mixing up your hands.", isOn: $model.prefs.swapSides)
                SliderRow(title: "Gesture sensitivity", note: "Higher reacts to smaller pinches and shorter swipes.", value: $model.prefs.sensitivity)
                SliderRow(title: "Tracking confidence", note: "Below this, AirOS pauses all control.", value: $model.prefs.minimumConfidence, range: 0.2...0.85)
                SliderRow(title: "Gesture cooldown", note: "Pause between two commands.", value: $model.prefs.cooldown, range: 0.2...2) { String(format: "%.1f s", $0) }
                PickerRow(title: "Command wheel sign", value: $model.prefs.wheelPose, options: Pose.wheelChoices) { $0.title }
            }
            Group_(title: "Cursor and scrolling") {
                SliderRow(title: "Cursor speed", value: $model.prefs.cursorSpeed, range: 0.5...2.5) { String(format: "%.1f×", $0) }
                SliderRow(title: "Scroll speed", value: $model.prefs.scrollSpeed, range: 0.3...3) { String(format: "%.1f×", $0) }
            }
            Group_(title: "Camera and performance") {
                Row(title: "Camera") {
                    Picker("Camera", selection: $model.prefs.cameraID) { Text("Automatic").tag(String?.none); ForEach(cameras, id: \.uniqueID) { Text($0.localizedName).tag(String?.some($0.uniqueID)) } }.labelsHidden().frame(width: 210)
                }
                PickerRow(title: "Performance", note: model.prefs.performance.detail + " All modes slow down when no hand is in view.", value: $model.prefs.performance, options: PerformanceMode.allCases) { $0.title }
                if model.isTracking { Text("This camera delivers up to \(Int(model.pipeline.camera.deviceMaxFPS.rounded())) frames per second in the current format.").font(.note).foregroundStyle(Palette.dim) }
            }
            Group_(title: "Appearance and sound") {
                ToggleRow(title: "Floating HUD", note: "Drag it anywhere, or drag its edge to resize it.", isOn: $model.prefs.showHUD)
                PickerRow(title: "HUD position", value: $model.prefs.hudCorner, options: HUDCorner.allCases) { $0.title }
                ToggleRow(title: "Visual effects", note: "Glow, trails and cursor rings.", isOn: $model.prefs.effects)
                ToggleRow(title: "Sound feedback", isOn: $model.prefs.sound)
            }
            Group_(title: "Global keyboard shortcuts", note: "These work in every app, even without Accessibility access.") {
                ForEach(HotKey.allCases) { k in
                    Row(title: k.title, note: model.failedHotKeys.contains(k) ? "Another app already uses this shortcut." : nil) {
                        if model.prefs.hotKeys[k.rawValue] != nil { Button("Reset") { model.prefs.hotKeys[k.rawValue] = nil }.buttonStyle(.link).font(.note) }
                        ShortcutField(value: model.prefs.shortcut(k)) { model.prefs.hotKeys[k.rawValue] = $0 }.frame(width: 130)
                    }
                }
            }
            Group_(title: "System") {
                Row(title: "Launch at login", note: "Move AirOS to your Applications folder first.") { Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) })).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Palette.cyan) }
                ToggleRow(title: "Automatic application profiles", isOn: $model.prefs.autoProfiles)
                Row(title: "Accessibility access", note: model.accessibility ? "Allowed" : "Needed to move the cursor and press keys") { Button("Open System Settings") { Permissions.requestAccessibility(); Permissions.open("Privacy_Accessibility") }.buttonStyle(QuietButton()) }
            }
            Group_(title: "Privacy") {
                Text("Camera frames are analysed in memory on this Mac and thrown away. AirOS never saves or sends them, and it contains no networking code. The camera stops when you stop tracking, lock the screen or put the Mac to sleep.").font(.body13).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            }
        }.onAppear { cameras = CameraController.devices }
    }
}
