import AVFoundation

enum CameraState: Equatable {
    case off, starting, running, denied, unavailable(String)
    var title: String {
        switch self {
        case .off: "Off"
        case .starting: "Starting"
        case .running: "On"
        case .denied: "No permission"
        case .unavailable(let why): why
        }
    }
}

/// Owns the webcam. Frames go straight to a callback and are never written anywhere.
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "airos.camera", qos: .userInteractive)
    var onFrame: ((CMSampleBuffer) -> Void)?
    var onState: ((CameraState) -> Void)?
    private let output = AVCaptureVideoDataOutput()
    private var observers: [NSObjectProtocol] = []
    private(set) var deviceMaxFPS = 30.0

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        output.setSampleBufferDelegate(self, queue: queue)
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .AVCaptureSessionRuntimeError, object: session, queue: .main) { [weak self] n in
            let e = n.userInfo?[AVCaptureSessionErrorKey] as? Error
            self?.onState?(.unavailable(e?.localizedDescription ?? "Camera error"))
        })
        observers.append(nc.addObserver(forName: .AVCaptureDeviceWasDisconnected, object: nil, queue: .main) { [weak self] n in
            guard let self, let d = n.object as? AVCaptureDevice,
                  self.session.inputs.contains(where: { ($0 as? AVCaptureDeviceInput)?.device == d }) else { return }
            self.onState?(.unavailable("Camera disconnected"))
        })
    }

    static var devices: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video, position: .unspecified).devices
    }

    func start(deviceID: String?, mode: PerformanceMode) {
        onState?(.starting)
        queue.async { [self] in
            guard let device = Self.devices.first(where: { $0.uniqueID == deviceID }) ?? Self.devices.first else { report(.unavailable("No camera found")); return }
            do {
                session.beginConfiguration()
                session.inputs.forEach(session.removeInput)
                let input = try AVCaptureDeviceInput(device: device)
                guard session.canAddInput(input) else { session.commitConfiguration(); report(.unavailable("The camera cannot be used")); return }
                session.addInput(input)
                // The hand model works on a small picture, so a larger one only costs power.
                let presets: [AVCaptureSession.Preset] = mode == .saver ? [.vga640x480, .hd1280x720, .high] : [.hd1280x720, .vga640x480, .high]
                if let p = presets.first(where: session.canSetSessionPreset) { session.sessionPreset = p }
                if !session.outputs.contains(output), session.canAddOutput(output) { session.addOutput(output) }
                session.commitConfiguration()
                session.startRunning()
                setRate(device, mode.activeFPS)
                report(session.isRunning ? .running : .unavailable("The camera did not start. Another app may be using it."))
            } catch {
                session.commitConfiguration()
                report(.unavailable(error.localizedDescription))
            }
        }
    }

    /// Asks for the wanted rate, limited to what the camera's current format supports.
    private func setRate(_ device: AVCaptureDevice, _ fps: Double) {
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        deviceMaxFPS = ranges.map(\.maxFrameRate).max() ?? 30
        guard let range = ranges.first(where: { $0.minFrameRate <= fps && fps <= $0.maxFrameRate + 0.01 }) ?? ranges.max(by: { $0.maxFrameRate < $1.maxFrameRate }),
              (try? device.lockForConfiguration()) != nil else { return }
        let rate = min(max(fps, range.minFrameRate), range.maxFrameRate)
        // The exact limits come from the range itself, because AVFoundation rejects a value that is even slightly outside.
        let duration = abs(rate - range.maxFrameRate) < 0.05 ? range.minFrameDuration : abs(rate - range.minFrameRate) < 0.05 ? range.maxFrameDuration : CMTime(value: 1000, timescale: CMTimeScale(rate * 1000))
        device.activeVideoMinFrameDuration = duration
        device.unlockForConfiguration()
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
            session.beginConfiguration(); session.inputs.forEach(session.removeInput); session.commitConfiguration()
            report(.off)
        }
    }

    private func report(_ s: CameraState) { DispatchQueue.main.async { self.onState?(s) } }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) { onFrame?(buffer) }
}
