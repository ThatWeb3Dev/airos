import AppKit
import AVFoundation
import ServiceManagement

enum Permissions {
    static var camera: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }
    static var accessibility: Bool { AXIsProcessTrusted() }

    static func requestCamera() async -> Bool {
        if camera == .notDetermined { return await AVCaptureDevice.requestAccess(for: .video) }
        if camera != .authorized { open("Privacy_Camera") }
        return camera == .authorized
    }
    /// macOS shows its own dialog, which leads to System Settings. The user switches AirOS on there.
    static func requestAccessibility() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

enum LaunchAtLogin {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) throws { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
}
