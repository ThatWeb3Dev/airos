import Foundation

/// Keeps the counts in one JSON file in Application Support.
@MainActor final class AnalyticsStore: ObservableObject {
    @Published private(set) var log: AnalyticsLog
    private var latencySum = 0.0, frames = 0, lastFlush = Date(), dirty = false
    static let url: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AirOS", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("analytics.json")
    }()

    init() { log = (try? Data(contentsOf: Self.url)).flatMap { try? JSONDecoder().decode(AnalyticsLog.self, from: $0) } ?? AnalyticsLog() }

    func gesture(_ name: String) { log.gesture(name, at: Date()); dirty = true }
    func use(_ m: Mode, seconds: Double) { log.use(m, seconds: seconds, at: Date()); dirty = true }
    func test(_ name: String, success: Bool) { log.test(name, success: success, at: Date()); dirty = true; save() }
    func latency(_ ms: Double) {
        guard ms > 0 else { return }
        latencySum += ms; frames += 1
        if Date().timeIntervalSince(lastFlush) > 15 { save() }
    }
    func save() {
        lastFlush = Date()
        if frames > 0 { log.latency(latencySum / Double(frames), frames: frames, at: Date()); latencySum = 0; frames = 0; dirty = true }
        guard dirty else { return }
        dirty = false
        if let d = try? JSONEncoder().encode(log) { try? d.write(to: Self.url, options: .atomic) }
    }
    func erase() { log = AnalyticsLog(); dirty = true; save() }
}
