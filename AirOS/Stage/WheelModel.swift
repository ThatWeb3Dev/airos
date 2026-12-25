import SwiftUI

/// The holographic wheel: commands, apps, brushes, or a dial for volume and brightness.
@MainActor final class WheelModel: ObservableObject {
    enum Kind: Equatable { case commands, apps, brush, volume, brightness }
    struct Item: Identifiable { let id = UUID(); var title: String; var symbol: String; var icon: NSImage?; var color: Color?; var run: () -> Void }

    static let radius: CGFloat = 178
    weak var model: AppModel?
    @Published private(set) var isOpen = false
    @Published private(set) var kind = Kind.commands
    @Published private(set) var items: [Item] = []
    @Published private(set) var selected: Int?
    @Published private(set) var center = CGPoint.zero
    @Published private(set) var hand = CGPoint.zero
    @Published private(set) var level = 0.0
    private var levelStart = 0.0, offsetStart: CGFloat?, steps = 0

    func open(_ k: Kind, at p: CGPoint) {
        center = p
        load(k)
        withAnimation(.spring(duration: 0.35, bounce: 0.25)) { isOpen = true }
    }
    func close() { withAnimation(.easeIn(duration: 0.16)) { isOpen = false }; selected = nil }

    private func load(_ k: Kind) {
        kind = k; selected = nil; hand = .zero; offsetStart = nil; steps = 0
        guard let m = model else { return }
        func command(_ t: String, _ s: String, _ a: Action) -> Item { Item(title: t, symbol: s) { m.runner.run(a) } }
        switch k {
        case .commands:
            items = [
                Item(title: "Apps", symbol: "square.grid.2x2") { [weak self] in self?.enter(.apps) },
                command("Screenshot", "camera.viewfinder", .screenshot),
                Item(title: "Volume", symbol: "speaker.wave.2") { [weak self] in self?.enter(.volume) },
                Item(title: "Brightness", symbol: "sun.max") { [weak self] in self?.enter(.brightness) },
                command("Switch app", "square.stack", .nextApp),
                command("Spotlight", "magnifyingglass", .spotlight),
                command("Air Draw", Mode.draw.symbol, .mode(.draw)),
                command("Presentation", Mode.presentation.symbol, .mode(.presentation)),
                command("Air Mouse", Mode.mouse.symbol, .mode(.mouse)),
                command("Play or pause", "playpause", .playPause),
                command("Lock screen", "lock", .lockScreen),
            ]
        case .apps:
            items = m.prefs.launcherApps.prefix(12).compactMap { id in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
                let name = FileManager.default.displayName(atPath: url.path)
                return Item(title: name, symbol: "app", icon: NSWorkspace.shared.icon(forFile: url.path)) { m.runner.openApp(id, name) }
            }
        case .brush:
            items = InkColor.palette.map { n, c in Item(title: n, symbol: "circle.fill", color: Color(cgColor: c.cgColor)) { m.prefs.inkColor = c } }
            items += [("Fine", 3.0, "line.diagonal"), ("Medium", 6, "scribble"), ("Bold", 14, "paintbrush.pointed.fill")].map { n, w, s in Item(title: n, symbol: s) { m.prefs.inkWidth = w } }
            items.append(Item(title: m.prefs.inkTool == .pen ? "Highlighter" : "Pen", symbol: m.prefs.inkTool == .pen ? "highlighter" : "pencil.tip") { m.prefs.inkTool = m.prefs.inkTool == .pen ? .highlighter : .pen })
        case .volume, .brightness:
            items = []
            levelStart = MediaControl.volume ?? 0.5; level = k == .volume ? levelStart : 0.5
        }
    }
    /// Goes one level deeper. The engine keeps the wheel open for this.
    private func enter(_ k: Kind) {
        withAnimation(.spring(duration: 0.3)) { load(k) }
        model?.pipeline.edit { $0.openWheel() }
        model?.stage.update()
    }

    /// `v` is the hand's offset since the wheel opened, in palm sizes.
    func move(_ v: CGPoint) {
        guard isOpen else { return }
        hand = v
        if kind == .volume || kind == .brightness {
            if offsetStart == nil { offsetStart = v.y }
            let up = Double(offsetStart! - v.y)
            if kind == .volume {
                level = clamp(levelStart + up * 0.4, 0, 1)
                MediaControl.volume = level
            } else {
                let s = Int((up / 0.14).rounded(.towardZero))
                if s != steps { for _ in 0..<abs(s - steps) { MediaControl.press(s > steps ? .brightnessUp : .brightnessDown) }; steps = s; level = clamp(0.5 + Double(s) / 16, 0, 1) }
            }
            return
        }
        let i = WheelSelector.index(offset: v, count: items.count, current: selected)
        if i != selected { withAnimation(.easeOut(duration: 0.12)) { selected = i } }
    }
    func select() {
        guard isOpen else { return }
        if kind == .volume || kind == .brightness { model?.stage.closeWheel(); return }
        if let i = selected { choose(i) }
    }
    func choose(_ i: Int) {
        guard items.indices.contains(i) else { return }
        let run = items[i].run, was = kind
        if model?.prefs.sound == true { Sounds.tick() }
        run()
        if kind == was { model?.stage.closeWheel() }      // still the same menu, so it was a final choice
    }
}
