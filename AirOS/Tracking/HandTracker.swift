import Vision
import CoreMedia

/// Finds up to two hands with Apple's on-device hand pose model.
final class HandTracker {
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()
    var swapSides = false

    // Same order as Joint.
    private static let names: [VNHumanHandPoseObservation.JointName] = [
        .wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip, .indexMCP, .indexPIP, .indexDIP, .indexTip,
        .middleMCP, .middlePIP, .middleDIP, .middleTip, .ringMCP, .ringPIP, .ringDIP, .ringTip,
        .littleMCP, .littlePIP, .littleDIP, .littleTip,
    ]

    func hands(in buffer: CMSampleBuffer) throws -> (hands: [Hand], aspect: CGFloat) {
        guard let image = CMSampleBufferGetImageBuffer(buffer) else { return ([], 16 / 9) }
        return try hands(VNImageRequestHandler(cvPixelBuffer: image), size: CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image)))
    }

    func hands(in image: CGImage) throws -> (hands: [Hand], aspect: CGFloat) {
        try hands(VNImageRequestHandler(cgImage: image), size: CGSize(width: image.width, height: image.height))
    }

    private func hands(_ handler: VNImageRequestHandler, size: CGSize) throws -> (hands: [Hand], aspect: CGFloat) {
        let aspect = size.width / max(size.height, 1)
        try handler.perform([request])
        let hands = (request.results ?? []).compactMap { o -> Hand? in
            guard let found = try? o.recognizedPoints(.all) else { return nil }
            var points: [CGPoint] = [], confidences: [Float] = []
            for n in Self.names {
                let p = found[n]
                points.append(p.map { CGPoint(x: (1 - $0.location.x) * aspect, y: 1 - $0.location.y) } ?? .zero)
                confidences.append(p?.confidence ?? 0)
            }
            let right = (o.chirality != .left) != swapSides
            return Hand(side: right ? .right : .left, points: points, confidences: confidences)
        }
        return (hands, aspect)
    }
}
