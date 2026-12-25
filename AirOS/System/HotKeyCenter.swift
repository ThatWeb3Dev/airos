import AppKit
import Carbon.HIToolbox

/// System-wide keyboard shortcuts. They need no permission and work while any app is in front.
@MainActor final class HotKeyCenter {
    var onPress: ((HotKey) -> Void)?
    private var refs: [EventHotKeyRef] = []
    private var installed = false
    private(set) var failed: Set<HotKey> = []

    func register(_ keys: [HotKey: KeyShortcut]) {
        install()
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []; failed = []
        for (i, k) in HotKey.allCases.enumerated() {
            guard let s = keys[k] else { continue }
            var mods = 0
            if s.command { mods |= cmdKey }; if s.option { mods |= optionKey }
            if s.control { mods |= controlKey }; if s.shift { mods |= shiftKey }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x4149524F, id: UInt32(i))
            if RegisterEventHotKey(UInt32(s.keyCode), UInt32(mods), id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref { refs.append(ref) } else { failed.insert(k) }
        }
    }

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context!).takeUnretainedValue()
            let index = Int(id.id)
            MainActor.assumeIsolated { if HotKey.allCases.indices.contains(index) { center.onPress?(HotKey.allCases[index]) } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }
}
