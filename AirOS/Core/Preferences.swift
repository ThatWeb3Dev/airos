import Foundation
import CoreGraphics

enum PerformanceMode: String, Codable, CaseIterable, Identifiable {
    case saver, balanced, performance
    var id: String { rawValue }
    var title: String { switch self { case .saver: "Energy Saver"; case .balanced: "Balanced"; case .performance: "Performance" } }
    var activeFPS: Double { switch self { case .saver: 20; case .balanced: 30; case .performance: 60 } }
    var idleFPS: Double { switch self { case .saver: 4; case .balanced: 8; case .performance: 15 } }
    var idleAfter: TimeInterval { switch self { case .saver: 2; case .balanced: 5; case .performance: 15 } }
    var detail: String {
        switch self {
        case .saver: "Up to 20 frames per second. Best on battery."
        case .balanced: "Up to 30 frames per second."
        case .performance: "Up to 60 frames per second if the camera supports it."
        }
    }
}

struct AppProfile: Codable, Identifiable, Hashable {
    var bundleID: String
    var name: String
    var mode: Mode
    var isEnabled = true
    var bindings: Bindings = [:]
    var id: String { bundleID }

    static let defaults: [AppProfile] = [
        AppProfile(bundleID: "com.microsoft.Powerpoint", name: "PowerPoint", mode: .presentation),
        AppProfile(bundleID: "com.apple.iWork.Keynote", name: "Keynote", mode: .presentation),
        AppProfile(bundleID: "com.apple.Safari", name: "Safari", mode: .scroll),
        AppProfile(bundleID: "com.google.Chrome", name: "Google Chrome", mode: .scroll),
        AppProfile(bundleID: "com.spotify.client", name: "Spotify", mode: .media),
        AppProfile(bundleID: "com.apple.Music", name: "Music", mode: .media),
        AppProfile(bundleID: "com.apple.Preview", name: "Preview", mode: .scroll,
                   bindings: [.swipe(.right): .pageUp, .swipe(.left): .pageDown]),
        AppProfile(bundleID: "com.apple.Notes", name: "Notes", mode: .mouse, bindings: [.pose(.three): .mode(.draw)]),
        AppProfile(bundleID: "com.apple.finder", name: "Finder and desktop", mode: .window),
    ]
}

enum Board: String, Codable, CaseIterable, Identifiable {
    case overlay, blackboard, whiteboard
    var id: String { rawValue }
    var title: String { switch self { case .overlay: "Over the screen"; case .blackboard: "Blackboard"; case .whiteboard: "Whiteboard" } }
}

enum HUDCorner: String, Codable, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .topLeft: "Top left"; case .topRight: "Top right"; case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"; case .custom: "Where I dragged it"
        }
    }
}

enum HotKey: String, Codable, CaseIterable, Identifiable {
    case emergency, toggle, precision, wheel, clear, hud
    var id: String { rawValue }
    var title: String {
        switch self {
        case .emergency: "Emergency stop"
        case .toggle: "Start or stop tracking"
        case .precision: "Precision mode"
        case .wheel: "Command wheel"
        case .clear: "Clear annotations"
        case .hud: "Show or hide the HUD"
        }
    }
    var standard: KeyShortcut {
        func s(_ code: UInt16, _ l: String) -> KeyShortcut { KeyShortcut(keyCode: code, command: true, option: true, control: true, label: l) }
        switch self {
        case .emergency: return s(7, "X"); case .toggle: return s(0, "A"); case .precision: return s(35, "P")
        case .wheel: return s(13, "W"); case .clear: return s(8, "C"); case .hud: return s(4, "H")
        }
    }
}

struct Preferences: Codable {
    var onboarded = false
    var simple = true
    var dwellClick = false
    var dominantHand = Side.right
    var swapSides = false
    var sensitivity = 0.5
    var pointerStyle = PointerMapper.Style.direct
    var cursorSpeed = 1.0
    var acceleration = 0.5
    var stabilization = 0.5
    var precision = false
    var region = CGRect(x: 0.35, y: 0.2, width: 1.0, height: 0.55)
    var allDisplays = false
    var yieldToTrackpad = true
    var scrollSpeed = 1.0
    var naturalScroll = true
    var minimumConfidence = 0.45
    var cooldown = 0.6
    var cameraID: String?
    var performance = PerformanceMode.balanced
    var showHUD = true
    var hudCorner = HUDCorner.topRight
    var sound = true
    var effects = true
    var particles = true
    var autoProfiles = true
    var wheelPose = Pose.horns
    var hotKeys: [String: KeyShortcut] = [:]
    var modeBindings: [String: Bindings] = [:]
    var profiles = AppProfile.defaults
    var customGestures = CustomGesture.defaults
    var launcherApps: [String] = ["com.apple.finder", "com.apple.Safari", "com.google.Chrome", "com.apple.Notes", "com.apple.mail", "com.spotify.client", "com.apple.iCal", "com.apple.systempreferences"]
    var mode = Mode.mouse
    // Drawing
    var board = Board.overlay
    var inkColor = InkColor.palette[0].color
    var inkWidth = 6.0
    var inkTool = InkTool.pen
    var correctShapes = true
    var overlayOpacity = 1.0
    var clickThrough = true
    // Presentation
    var showTimer = true
    var timerMinutes = 10

    func shortcut(_ k: HotKey) -> KeyShortcut { hotKeys[k.rawValue] ?? k.standard }
    func bindings(_ m: Mode) -> Bindings { modeBindings[m.rawValue] ?? DefaultBindings.forMode(m) }

    func engineConfig() -> EngineConfig {
        var c = EngineConfig()
        c.apply(sensitivity: sensitivity)
        c.preferredSide = dominantHand
        c.minimumConfidence = minimumConfidence
        c.stabilization = stabilization
        c.cooldown = cooldown
        c.scrollSpeed = scrollSpeed
        c.naturalScroll = naturalScroll
        c.mapper.region = region
        c.mapper.style = pointerStyle
        c.mapper.speed = cursorSpeed
        c.mapper.acceleration = acceleration
        c.mapper.precision = precision
        c.simple = simple
        c.dwellClick = dwellClick
        if simple {      // a calm pointer that moves from where it is, like a trackpad
            c.mapper.style = .relative
            c.mapper.region = CGRect(x: 0, y: 0, width: 1, height: 0.62)
            c.mapper.speed = 0.55 * cursorSpeed
            c.mapper.acceleration = 0.9
            c.stabilization = max(stabilization, 0.6)
            c.pinchThreshold = max(c.pinchThreshold, 0.38)
        }
        return c
    }

    init() {}
    /// Missing or unreadable values fall back to the default, so an update never wipes the settings.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ path: WritableKeyPath<Preferences, T>, _ p: inout Preferences) {
            if let v = try? c.decodeIfPresent(T.self, forKey: k) { p[keyPath: path] = v }
        }
        var p = Preferences()
        get(.dwellClick, \.dwellClick, &p)
        get(.simple, \.simple, &p)
        get(.onboarded, \.onboarded, &p)
        get(.dominantHand, \.dominantHand, &p)
        get(.swapSides, \.swapSides, &p)
        get(.sensitivity, \.sensitivity, &p)
        get(.pointerStyle, \.pointerStyle, &p)
        get(.cursorSpeed, \.cursorSpeed, &p)
        get(.acceleration, \.acceleration, &p)
        get(.stabilization, \.stabilization, &p)
        get(.precision, \.precision, &p)
        get(.region, \.region, &p)
        get(.allDisplays, \.allDisplays, &p)
        get(.yieldToTrackpad, \.yieldToTrackpad, &p)
        get(.scrollSpeed, \.scrollSpeed, &p)
        get(.naturalScroll, \.naturalScroll, &p)
        get(.minimumConfidence, \.minimumConfidence, &p)
        get(.cooldown, \.cooldown, &p)
        get(.cameraID, \.cameraID, &p)
        get(.performance, \.performance, &p)
        get(.showHUD, \.showHUD, &p)
        get(.hudCorner, \.hudCorner, &p)
        get(.sound, \.sound, &p)
        get(.effects, \.effects, &p)
        get(.particles, \.particles, &p)
        get(.autoProfiles, \.autoProfiles, &p)
        get(.wheelPose, \.wheelPose, &p)
        get(.hotKeys, \.hotKeys, &p)
        get(.modeBindings, \.modeBindings, &p)
        get(.profiles, \.profiles, &p)
        get(.customGestures, \.customGestures, &p)
        get(.launcherApps, \.launcherApps, &p)
        get(.mode, \.mode, &p)
        get(.board, \.board, &p)
        get(.inkColor, \.inkColor, &p)
        get(.inkWidth, \.inkWidth, &p)
        get(.inkTool, \.inkTool, &p)
        get(.correctShapes, \.correctShapes, &p)
        get(.overlayOpacity, \.overlayOpacity, &p)
        get(.clickThrough, \.clickThrough, &p)
        get(.showTimer, \.showTimer, &p)
        get(.timerMinutes, \.timerMinutes, &p)
        self = p
    }
}
