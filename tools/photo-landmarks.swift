// Reads labelled hand photos, runs Apple's hand pose model on them and prints the landmarks as JSON.
import AppKit
import Vision
let dir = CommandLine.arguments[1]
let names: [VNHumanHandPoseObservation.JointName] = [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip, .indexMCP, .indexPIP, .indexDIP, .indexTip, .middleMCP, .middlePIP, .middleDIP, .middleTip, .ringMCP, .ringPIP, .ringDIP, .ringTip, .littleMCP, .littlePIP, .littleDIP, .littleTip]
var out: [[String: Any]] = []
func run(_ image: CGImage, _ label: String) {
    let r = VNDetectHumanHandPoseRequest(); r.maximumHandCount = 1
    let t = Date()
    do { try VNImageRequestHandler(cgImage: image).perform([r]) } catch { print("error", label, error); return }
    let ms = Date().timeIntervalSince(t) * 1000
    guard let o = r.results?.first, let p = try? o.recognizedPoints(.all) else { out.append(["label": label, "ms": ms]); return }
    out.append(["label": label, "ms": ms, "w": image.width, "h": image.height, "side": o.chirality.rawValue,
                "points": names.map { n in [p[n]?.location.x ?? 0, p[n]?.location.y ?? 0, Double(p[n]?.confidence ?? 0)] }])
}
func load(_ p: String) -> CGImage { var r = CGRect.zero; return NSImage(contentsOfFile: p)!.cgImage(forProposedRect: &r, context: nil, hints: nil)! }
for f in try! FileManager.default.contentsOfDirectory(atPath: dir).sorted() where f.hasSuffix(".png") || f.hasSuffix(".jpg") { run(load(dir + "/" + f), f) }
print(String(data: try! JSONSerialization.data(withJSONObject: out), encoding: .utf8)!)
