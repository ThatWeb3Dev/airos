import Foundation

enum Mode: String, Codable, CaseIterable, Identifiable {
    case mouse, presentation, draw, media, scroll, window
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mouse: "Air Mouse"
        case .presentation: "Air Presentation"
        case .draw: "Air Draw"
        case .media: "Air Media"
        case .scroll: "Air Scroll"
        case .window: "Air Window"
        }
    }
    var symbol: String {
        switch self {
        case .mouse: "cursorarrow.motionlines"
        case .presentation: "play.rectangle"
        case .draw: "scribble.variable"
        case .media: "speaker.wave.2"
        case .scroll: "arrow.up.and.down.text.horizontal"
        case .window: "macwindow.on.rectangle"
        }
    }
    /// Poses the mode uses for its own continuous controls. They cannot be bound to an action.
    var reserved: Set<Pose> {
        switch self {
        case .mouse: [.point, .lShape, .twoFingers, .tripod, .openPalm, .fist, .pinch, .middlePinch]
        case .presentation: [.point, .lShape, .fist, .openPalm, .pinch, .middlePinch]
        case .draw: [.point, .lShape, .fist, .openPalm, .pinch, .middlePinch, .peace]
        case .media: [.openPalm, .twoFingers, .lShape, .fist, .pinch, .middlePinch]
        case .scroll: [.point, .lShape, .twoFingers, .openPalm, .fist, .pinch, .middlePinch]
        case .window: [.point, .lShape, .openPalm, .fist, .pinch, .middlePinch]
        }
    }
}

/// Something discrete the user can do with a hand.
enum Trigger: Hashable, Codable, Identifiable {
    case pose(Pose)
    case swipe(Direction)
    case swipe3(Direction)

    var id: String {
        switch self {
        case .pose(let p): "pose.\(p.rawValue)"
        case .swipe(let d): "swipe.\(d.rawValue)"
        case .swipe3(let d): "swipe3.\(d.rawValue)"
        }
    }
    var title: String {
        switch self {
        case .pose(let p): p.title
        case .swipe(let d): "Swipe \(d.rawValue)"
        case .swipe3(let d): "Three-finger swipe \(d.rawValue)"
        }
    }
    static let all: [Trigger] = Direction.allCases.map { .swipe($0) } + Direction.allCases.map { .swipe3($0) } + Pose.bindable.map { .pose($0) }
}

struct KeyShortcut: Codable, Hashable {
    var keyCode: UInt16
    var command = false, option = false, control = false, shift = false
    var label: String
    var title: String { (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + label }
}

enum Action: Hashable, Codable, Identifiable {
    case none
    case nextSlide, previousSlide, startSlideshow, endSlideshow
    case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute, brightnessUp, brightnessDown
    case pageDown, pageUp, goBack, goForward
    case nextApp, previousApp, nextDesktop, previousDesktop, missionControl, appLauncher
    case snapLeft, snapRight, maximize, minimize, closeWindow
    case spotlight, screenshot, lockScreen, commandWheel
    case confirm, cancel
    case undo, redo, clearInk
    case mode(Mode)
    case openApp(bundleID: String, name: String)
    case shortcut(KeyShortcut)

    var id: String { title }
    var title: String {
        switch self {
        case .none: "Nothing"
        case .nextSlide: "Next slide"
        case .previousSlide: "Previous slide"
        case .startSlideshow: "Start slide show"
        case .endSlideshow: "End slide show"
        case .playPause: "Play or pause"
        case .nextTrack: "Next track"
        case .previousTrack: "Previous track"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        case .brightnessUp: "Brightness up"
        case .brightnessDown: "Brightness down"
        case .pageDown: "Page down"
        case .pageUp: "Page up"
        case .goBack: "Go back"
        case .goForward: "Go forward"
        case .nextApp: "Next app"
        case .previousApp: "Previous app"
        case .nextDesktop: "Next desktop"
        case .previousDesktop: "Previous desktop"
        case .missionControl: "Mission Control"
        case .appLauncher: "App launcher"
        case .snapLeft: "Snap window left"
        case .snapRight: "Snap window right"
        case .maximize: "Maximize window"
        case .minimize: "Minimize window"
        case .closeWindow: "Close window"
        case .spotlight: "Spotlight"
        case .screenshot: "Take screenshot"
        case .lockScreen: "Lock screen"
        case .commandWheel: "Command wheel"
        case .confirm: "Confirm (Return)"
        case .cancel: "Cancel (Escape)"
        case .undo: "Undo"
        case .redo: "Redo"
        case .clearInk: "Clear drawing"
        case .mode(let m): m.title
        case .openApp(_, let name): "Open \(name)"
        case .shortcut(let s): "Press \(s.title)"
        }
    }
    /// Sensitive actions wait for a thumbs up before they run.
    var needsConfirmation: Bool { self == .lockScreen || self == .closeWindow }

    static let choices: [Action] = [
        .none, .nextSlide, .previousSlide, .startSlideshow, .endSlideshow,
        .playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute, .brightnessUp, .brightnessDown,
        .pageDown, .pageUp, .goBack, .goForward,
        .nextApp, .previousApp, .nextDesktop, .previousDesktop, .missionControl, .appLauncher,
        .snapLeft, .snapRight, .maximize, .minimize, .closeWindow,
        .spotlight, .screenshot, .lockScreen, .commandWheel, .confirm, .cancel, .undo, .redo, .clearInk,
    ] + Mode.allCases.map { .mode($0) }
}

typealias Bindings = [Trigger: Action]

enum DefaultBindings {
    static func forMode(_ m: Mode) -> Bindings {
        switch m {
        case .mouse: [:]
        case .presentation: [.swipe(.right): .nextSlide, .swipe(.left): .previousSlide]
        case .draw: [.swipe(.left): .undo, .swipe(.right): .redo, .pose(.thumbsDown): .clearInk]
        case .media: [.swipe(.right): .nextTrack, .swipe(.left): .previousTrack]
        case .scroll: [.swipe(.right): .goForward, .swipe(.left): .goBack, .swipe(.up): .pageDown, .swipe(.down): .pageUp]
        case .window: [.swipe(.right): .nextApp, .swipe(.left): .previousApp, .swipe(.up): .missionControl,
                       .swipe3(.right): .nextDesktop, .swipe3(.left): .previousDesktop,
                       .pose(.thumbsUp): .maximize, .pose(.thumbsDown): .minimize, .pose(.call): .appLauncher]
        }
    }
}

/// Resolves which action a trigger runs. The mode's own controls win, then the app profile,
/// then the mode's bindings, then the user's global shortcuts.
struct GestureMap {
    var mode: Mode
    var modeBindings: Bindings = [:]
    var profileBindings: Bindings = [:]
    var globalBindings: Bindings = [:]
    var wheelPose: Pose = .horns

    func action(for t: Trigger) -> Action? {
        if case .pose(let p) = t, mode.reserved.contains(p) || p == wheelPose { return nil }
        for map in [profileBindings, modeBindings, globalBindings] {
            if let a = map[t] { return a == .none ? nil : a }
        }
        return nil
    }
}
