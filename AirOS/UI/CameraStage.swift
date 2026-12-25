import AVFoundation
import SwiftUI

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    final class PreviewView: NSView {
        let preview: AVCaptureVideoPreviewLayer
        init(_ s: AVCaptureSession) {
            preview = AVCaptureVideoPreviewLayer(session: s)
            super.init(frame: .zero)
            wantsLayer = true
            preview.videoGravity = .resizeAspectFill
            layer?.addSublayer(preview)
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true); preview.frame = bounds; CATransaction.commit()
            mirror()
        }
        func mirror() {
            guard let c = preview.connection, c.isVideoMirroringSupported else { return }
            c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true
        }
    }
    func makeNSView(context: Context) -> PreviewView { PreviewView(session) }
    func updateNSView(_ v: PreviewView, context: Context) { v.mirror() }
}

/// The glowing hand skeleton. Bones near the fingertips are brighter, and joints dim when the camera is unsure of them.
struct SkeletonView: View {
    let hands: [Hand]
    let primary: Side?
    let aspect: CGFloat
    let pinch: Double
    var effects = true

    var body: some View {
        Canvas { c, size in
            for h in hands {
                let main = h.side == primary
                let tint = main ? Palette.cyan : Color.white
                func at(_ j: Joint) -> CGPoint { CGPoint(x: h[j].x / aspect * size.width, y: h[j].y * size.height) }
                let unit = h.scale * size.height
                for (a, b) in Joint.bones {
                    var p = Path(); p.move(to: at(a)); p.addLine(to: at(b))
                    let sure = Double(min(h.confidences[a.rawValue], h.confidences[b.rawValue]))
                    let k = (main ? 1 : 0.6) * (0.25 + 0.75 * sure)
                    if effects { c.stroke(p, with: .color(tint.opacity(0.13 * k)), style: .init(lineWidth: max(8, unit * 0.13), lineCap: .round)) }
                    c.stroke(p, with: .color(tint.opacity(0.85 * k)), style: .init(lineWidth: max(1.5, unit * 0.018), lineCap: .round))
                }
                for j in Joint.allCases {
                    let r = max(2, unit * (j.isTip ? 0.04 : 0.024)), p = at(j)
                    if j.isTip && effects { c.fill(Path(ellipseIn: CGRect(x: p.x - r * 2.6, y: p.y - r * 2.6, width: r * 5.2, height: r * 5.2)), with: .color(tint.opacity(0.18))) }
                    c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(j.isTip ? .white : tint))
                }
                // The line between thumb and index finger shows how close a pinch is.
                if main && pinch > 0.05 {
                    var p = Path(); p.move(to: at(.thumbTip)); p.addLine(to: at(.indexTip))
                    c.stroke(p, with: .color(.white.opacity(pinch)), style: .init(lineWidth: 1 + 2 * pinch, lineCap: .round, dash: pinch >= 1 ? [] : [3, 5]))
                }
            }
        }.allowsHitTesting(false)
    }
}

/// Live camera picture with the skeleton, or a way to start when the camera is off.
struct CameraStage: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var live: LiveState
    var showsRegion = false
    @AppStorage("showVideo") private var showVideo = true

    var body: some View {
        ZStack {
            Color.black
            if model.isTracking && model.camera == .running {
                if showVideo { CameraPreview(session: model.pipeline.camera.session).opacity(0.62) } else { FieldGrid() }
                if showsRegion { RegionView(region: model.prefs.region, aspect: live.aspect) }
                SkeletonView(hands: live.feedback.hands, primary: live.feedback.primary, aspect: live.aspect, pinch: live.feedback.pinch, effects: model.prefs.effects)
                VStack {
                    HStack {
                        Label("Camera on", systemImage: "circle.fill").labelStyle(CameraBadge())
                        Spacer()
                        Button { showVideo.toggle() } label: { Image(systemName: showVideo ? "eye" : "eye.slash").frame(width: 26, height: 26).background(.black.opacity(0.5), in: .circle) }
                            .buttonStyle(.plain).foregroundStyle(Palette.text).help(showVideo ? "Hide the camera picture" : "Show the camera picture")
                    }
                    Spacer()
                }.padding(12)
            } else { FieldGrid(); prompt }
        }
        .aspectRatio(model.isTracking ? live.aspect : 16 / 9, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(LinearGradient(colors: [Palette.cyan.opacity(model.trackingState == .active ? 0.8 : 0.22), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
    }

    @ViewBuilder private var prompt: some View {
        VStack(spacing: 14) {
            switch model.camera {
            case .starting:
                ProgressView().controlSize(.small); Text("Starting the camera").font(.body13).foregroundStyle(Palette.dim)
            case .denied:
                Text("AirOS cannot use the camera").font(.system(size: 16, weight: .medium))
                Text("Switch AirOS on under Privacy & Security, Camera.").font(.body13).foregroundStyle(Palette.dim)
                Button("Open System Settings") { Permissions.open("Privacy_Camera") }.buttonStyle(PrimaryButton())
            case .unavailable(let why):
                Text(why).font(.system(size: 15, weight: .medium)).multilineTextAlignment(.center)
                Button("Try again") { model.stop(); model.start() }.buttonStyle(PrimaryButton())
            default:
                Text("Raise a hand to control your Mac").font(.system(size: 17, weight: .light))
                Button("Start tracking") { model.start() }.buttonStyle(PrimaryButton())
                Text("The picture stays on this Mac and is never saved.").font(.note).foregroundStyle(Palette.dim)
            }
        }.foregroundStyle(Palette.text).padding(24)
    }
}

private struct CameraBadge: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View {
        HStack(spacing: 6) { c.icon.font(.system(size: 7)).foregroundStyle(.green); c.title.font(.system(size: 11, weight: .medium)) }
            .foregroundStyle(Palette.text).padding(.horizontal, 10).frame(height: 24).background(.black.opacity(0.5), in: .capsule)
    }
}

/// A faint field of points: the empty space that the hands move in.
struct FieldGrid: View {
    var body: some View {
        Canvas { c, s in
            let step: CGFloat = 26, mid = CGPoint(x: s.width / 2, y: s.height / 2), far = hypot(mid.x, mid.y)
            for x in stride(from: step / 2, to: s.width, by: step) {
                for y in stride(from: step / 2, to: s.height, by: step) {
                    let d = hypot(x - mid.x, y - mid.y) / far
                    c.fill(Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)), with: .color(Palette.cyan.opacity(0.08 + 0.26 * d * d)))
                }
            }
        }
    }
}

struct RegionView: View {
    let region: CGRect
    let aspect: CGFloat
    var body: some View {
        GeometryReader { g in
            let r = CGRect(x: region.minX / aspect * g.size.width, y: region.minY * g.size.height, width: region.width / aspect * g.size.width, height: region.height * g.size.height)
            RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.cyan.opacity(0.55), style: .init(lineWidth: 1.2, dash: [6, 5])).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
        }.allowsHitTesting(false)
    }
}
