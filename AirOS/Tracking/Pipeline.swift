import AVFoundation

struct FrameStats {
    var fps = 0.0
    var trackingMS = 0.0       // time the hand model took
    var latencyMS = 0.0        // from the moment the camera took the picture to the moment the gesture was known
    var idle = false
}

/// Camera frame in, engine output out. Everything here runs on the camera queue.
final class Pipeline {
    let camera = CameraController()
    let tracker = HandTracker()
    let engine = GestureEngine()
    var performance = PerformanceMode.balanced
    var onOutput: ((EngineOutput, HandFrame, FrameStats) -> Void)?

    private var stats = FrameStats()
    private var processed: [TimeInterval] = []
    private var lastRun: TimeInterval = 0, lastHand: TimeInterval = 0

    init() { camera.onFrame = { [weak self] in self?.handle($0) } }

    /// Changes the engine safely while frames are being processed.
    func edit(_ change: @escaping (GestureEngine) -> Void) { camera.queue.async { change(self.engine) } }

    func start(deviceID: String?) {
        camera.queue.async { self.processed = []; self.lastHand = CACurrentMediaTime(); self.stats = FrameStats() }
        camera.start(deviceID: deviceID, mode: performance)
    }

    private func handle(_ buffer: CMSampleBuffer) {
        let begin = CACurrentMediaTime()
        // With nobody gesturing, most frames are skipped. The first frame with a hand brings back the full rate.
        let idle = begin - lastHand > performance.idleAfter
        let rate = idle ? performance.idleFPS : performance.activeFPS
        guard begin - lastRun >= 1 / rate * 0.8 else { return }
        lastRun = begin

        let found = (try? tracker.hands(in: buffer)) ?? (hands: [], aspect: 16 / 9)
        let tracked = CACurrentMediaTime()
        if !found.hands.isEmpty { lastHand = tracked }

        let host = CMClockGetHostTimeClock()
        let taken = CMSyncConvertTime(CMSampleBufferGetPresentationTimeStamp(buffer), from: camera.session.synchronizationClock ?? host, to: host).seconds
        let frame = HandFrame(time: taken.isFinite ? taken : begin, aspect: found.aspect, hands: found.hands)
        let out = engine.process(frame)

        let end = CACurrentMediaTime()
        processed.append(end); processed.removeAll { end - $0 > 1.5 }
        stats.fps = processed.count > 1 ? Double(processed.count - 1) / max(end - processed[0], 0.001) : 0
        stats.trackingMS += ((tracked - begin) * 1000 - stats.trackingMS) * 0.15
        if taken.isFinite, end > taken { stats.latencyMS += ((end - taken) * 1000 - stats.latencyMS) * 0.15 }
        stats.idle = idle
        onOutput?(out, frame, stats)
    }
}
