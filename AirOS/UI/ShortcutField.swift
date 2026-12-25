import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A button that records the next key combination.
struct ShortcutField: View {
    let value: KeyShortcut?
    let onRecord: (KeyShortcut) -> Void
    @Local private var listening = false
    @Local private var monitor: Any? = nil

    var body: some View {
        Button { listening ? stop() : listen() } label: {
            Text(listening ? "Press keys" : value?.title ?? "Record").font(.system(size: 13, weight: .medium)).foregroundStyle(listening ? Palette.cyan : Palette.text)
                .frame(maxWidth: .infinity).frame(height: 28).background(.white.opacity(0.07), in: .rect(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(listening ? Palette.cyan : Palette.line)).contentShape(.rect)
        }.buttonStyle(.plain).onDisappear { stop() }
    }
    private func listen() {
        listening = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let f = e.modifierFlags
            let s = KeyShortcut(keyCode: e.keyCode, command: f.contains(.command), option: f.contains(.option), control: f.contains(.control), shift: f.contains(.shift), label: Self.label(e))
            stop(); onRecord(s)
            return nil
        }
    }
    private func stop() { listening = false; if let m = monitor { NSEvent.removeMonitor(m); monitor = nil } }

    static func label(_ e: NSEvent) -> String {
        let names: [Int: String] = [kVK_Return: "↩", kVK_Escape: "⎋", kVK_Space: "Space", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                                    kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_Home: "↖", kVK_End: "↘", kVK_ForwardDelete: "⌦",
                                    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        return names[Int(e.keyCode)] ?? (e.charactersIgnoringModifiers ?? "").uppercased()
    }
}
