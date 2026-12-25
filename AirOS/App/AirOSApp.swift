import SwiftUI

@main struct AirOSApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("AirOS", id: "main") { RootView().environmentObject(model) }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1200, height: 780)
        MenuBarExtra { MenuContent().environmentObject(model) } label: {
            Image(systemName: model.isTracking ? "hand.raised.fingers.spread.fill" : "hand.raised.fingers.spread").accessibilityLabel(model.isTracking ? "AirOS, camera on" : "AirOS")
        }
    }
}

struct MenuContent: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(model.isTracking ? "Camera on, \(model.mode.title)" : "Camera off")
        Button(model.isTracking ? "Stop AirOS" : "Start AirOS") { model.toggleTracking() }
        Divider()
        Picker("Mode", selection: Binding(get: { model.mode }, set: { model.setMode($0) })) { ForEach(Mode.allCases) { Text($0.title).tag($0) } }
        Toggle("Precision mode", isOn: $model.prefs.precision)
        Toggle("Floating HUD", isOn: $model.prefs.showHUD)
        Button("Open the drawing canvas") { model.stage.openBoard() }
        Button("Clear annotations") { model.ink.clear() }.disabled(model.ink.document.isEmpty)
        Divider()
        Button("Open AirOS") { openWindow(id: "main"); NSApp.activate() }
        Button("Quit AirOS") { NSApp.terminate(nil) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        AppModel.shared.launch()
        #if DEBUG
        SelfTest.runIfRequested()
        #endif
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ n: Notification) { AppModel.shared.quit() }
}
