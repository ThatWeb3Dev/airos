import AppKit
import AudioToolbox
import CoreAudio

enum MediaControl {
    enum Key: Int { case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7, play = 16, next = 17, previous = 18 }

    /// Presses one of the special keys of an Apple keyboard. The app that is playing receives it.
    static func press(_ k: Key) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data = (k.rawValue << 16) | ((down ? 0xA : 0xB) << 8)
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                               subtype: 8, data1: data, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Volume, through Core Audio

    private static func output() -> AudioDeviceID? {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr && id != 0 ? id : nil
    }
    private static var volumeAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    /// 0...1, or nil when the output, such as an HDMI display, has no software volume.
    static var volume: Double? {
        get {
            guard let d = output(), AudioObjectHasProperty(d, &volumeAddress) else { return nil }
            var v = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
            return AudioObjectGetPropertyData(d, &volumeAddress, 0, nil, &size, &v) == noErr ? Double(v) : nil
        }
        set {
            guard let d = output(), let n = newValue else { return }
            var v = Float32(clamp(n, 0, 1))
            AudioObjectSetPropertyData(d, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
            if v > 0 { isMuted = false }
        }
    }
    static var isMuted: Bool {
        get {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var v = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
            guard let d = output(), AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr else { return false }
            return v != 0
        }
        set {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var v: UInt32 = newValue ? 1 : 0
            guard let d = output(), AudioObjectHasProperty(d, &a) else { return }
            AudioObjectSetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
        }
    }

    // MARK: Playback position

    /// Spotify and Music take an exact position through Apple Events. In other apps the arrow keys seek.
    @MainActor static func seek(_ seconds: Int) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let players = ["com.spotify.client", "com.apple.Music"]
        let browserOrVideo = front.map { !players.contains($0) && $0 != "com.apple.finder" && $0 != Bundle.main.bundleIdentifier } ?? false
        guard let id = players.first(where: { $0 == front }) ?? (browserOrVideo ? nil : players.first(where: running.contains)) else {
            Keyboard.press(seconds > 0 ? Keyboard.right : Keyboard.left)
            return
        }
        let script = "tell application id \"\(id)\" to set player position to (player position + \(seconds))"
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            p.standardError = nil
            try? p.run()
        }
    }
}
