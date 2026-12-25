import Foundation

/// Counts only. AirOS never records pictures, positions or what the user was doing.
struct DayStats: Codable, Identifiable {
    var day: String                       // yyyy-MM-dd
    var gestures: [String: Int] = [:]
    var modeSeconds: [String: Double] = [:]
    var hours: [Int] = Array(repeating: 0, count: 24)
    var latencySum = 0.0, latencyCount = 0
    var id: String { day }
    var total: Int { gestures.values.reduce(0, +) }
    var seconds: Double { modeSeconds.values.reduce(0, +) }
}

struct TestResult: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var gesture: String
    var success: Bool
}

struct AnalyticsLog: Codable {
    var days: [DayStats] = []
    var tests: [TestResult] = []

    static func key(_ date: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    private mutating func edit(_ date: Date, _ change: (inout DayStats) -> Void) {
        let k = Self.key(date)
        if days.last?.day != k {
            if let i = days.firstIndex(where: { $0.day == k }) { change(&days[i]); return }
            days.append(DayStats(day: k)); if days.count > 365 { days.removeFirst() }
        }
        change(&days[days.count - 1])
    }
    mutating func gesture(_ name: String, at date: Date) {
        edit(date) { $0.gestures[name, default: 0] += 1; $0.hours[Calendar.current.component(.hour, from: date)] += 1 }
    }
    mutating func use(_ mode: Mode, seconds: Double, at date: Date) { edit(date) { $0.modeSeconds[mode.rawValue, default: 0] += seconds } }
    mutating func latency(_ ms: Double, frames: Int, at date: Date) { edit(date) { $0.latencySum += ms * Double(frames); $0.latencyCount += frames } }
    mutating func test(_ gesture: String, success: Bool, at date: Date) {
        tests.append(TestResult(date: date, gesture: gesture, success: success))
        if tests.count > 500 { tests.removeFirst() }
    }

    var totalGestures: Int { days.map(\.total).reduce(0, +) }
    var averageLatency: Double? {
        let n = days.map(\.latencyCount).reduce(0, +)
        return n == 0 ? nil : days.map(\.latencySum).reduce(0, +) / Double(n)
    }
    var testRate: Double? { tests.isEmpty ? nil : Double(tests.filter(\.success).count) / Double(tests.count) }
    var topGestures: [(name: String, count: Int)] {
        days.reduce(into: [String: Int]()) { r, d in r.merge(d.gestures, uniquingKeysWith: +) }
            .map { ($0.key, $0.value) }.sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }
    var modeTotals: [(mode: Mode, seconds: Double)] {
        let all = days.reduce(into: [String: Double]()) { r, d in r.merge(d.modeSeconds, uniquingKeysWith: +) }
        return Mode.allCases.compactMap { m in all[m.rawValue].map { (m, $0) } }.sorted { $0.seconds > $1.seconds }
    }
}
