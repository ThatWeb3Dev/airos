import AppKit
import SwiftUI
import Vision
import UniformTypeIdentifiers

/// Everything drawn over the screen. Points are global screen points with the origin at the top left.
@MainActor final class InkModel: ObservableObject {
    weak var model: AppModel?
    @Published private(set) var document = InkDocument()
    @Published private(set) var recognizedText: String?
    @Published private(set) var isReading = false
    private(set) var live: Stroke?
    private(set) var laserPoint: CGPoint?
    private(set) var hoverPoint: CGPoint?
    private(set) var erasePoint: CGPoint?
    static let eraserRadius: CGFloat = 34
    /// Redraws the overlay views.
    var changed: (() -> Void)?

    var isInUse: Bool { model?.mode == .draw || model?.mode == .presentation || !document.isEmpty }
    private var prefs: Preferences { model?.prefs ?? Preferences() }

    // MARK: Pen

    func begin(_ p: CGPoint, quick: Bool = false) {
        laserPoint = nil; hoverPoint = nil; erasePoint = nil
        let tool = quick ? InkTool.pen : prefs.inkTool
        live = Stroke(points: [p], color: prefs.inkColor, width: tool == .highlighter ? prefs.inkWidth * 4 : prefs.inkWidth, tool: tool)
        model?.stage.update()
        changed?()
    }
    func move(_ p: CGPoint) {
        guard var s = live, let last = s.points.last, last.distance(to: p) > 1.5 else { return }
        // Long gaps between camera frames are filled in, so that fast strokes stay round.
        let n = min(Int(last.distance(to: p) / 14), 6)
        if n > 1, s.points.count > 1 {
            let before = s.points[s.points.count - 2], pull = (last - before) * 0.35
            for i in 1..<n {
                let t = CGFloat(i) / CGFloat(n)
                s.points.append(last.lerp(to: last + pull, t).lerp(to: p, t))
            }
        }
        s.points.append(p); live = s
        changed?()
    }
    func end() {
        guard var s = live else { return }
        live = nil
        if prefs.correctShapes, s.tool == .pen, let shape = ShapeCorrector.correct(s.points, minimumSize: 130) {
            s.points = shape.points; s.isShape = true
            model?.stage.toast(shape.kind.rawValue.capitalized, nil, symbol: "wand.and.stars")
        }
        document.add(s)
        changed?()
    }
    func hover(_ p: CGPoint?) { hoverPoint = p; laserPoint = nil; erasePoint = nil; changed?() }
    func laser(_ p: CGPoint?) { let switched = (p == nil) != (laserPoint == nil); laserPoint = p; hoverPoint = nil; if switched { model?.stage.update() }; changed?() }
    func erase(_ p: CGPoint) { hoverPoint = nil; laserPoint = nil; erasePoint = p; document.erase(at: p, radius: Self.eraserRadius); changed?() }
    func endAll() { end(); laserPoint = nil; hoverPoint = nil; erasePoint = nil; changed?() }
    func clear() { live = nil; document.clear(); recognizedText = nil; changed?(); model?.stage.update() }
    func undo() { document.undo(); changed?() }
    func redo() { document.redo(); changed?() }

    // MARK: Export

    private var area: CGRect { Displays.shared.controlled }

    private func draw(in c: CGContext, size: CGSize, background: CGColor?, forceBlack: Bool = false) {
        if let background { c.setFillColor(background); c.fill(CGRect(origin: .zero, size: size)) }
        c.translateBy(x: 0, y: size.height); c.scaleBy(x: 1, y: -1)       // top-left origin
        c.translateBy(x: -area.minX, y: -area.minY)
        for s in document.strokes {
            c.saveGState()
            c.addPath(s.path)
            c.setLineWidth(s.width); c.setLineCap(.round); c.setLineJoin(.round)
            c.setAlpha(s.tool == .highlighter && !forceBlack ? 0.35 : 1)
            c.setStrokeColor(forceBlack ? CGColor(gray: 0, alpha: 1) : s.color.cgColor)
            c.strokePath()
            c.restoreGState()
        }
    }
    static func background(_ b: Board) -> CGColor? {
        switch b {
        case .overlay: nil
        case .blackboard: CGColor(srgbRed: 0.035, green: 0.045, blue: 0.055, alpha: 1)
        case .whiteboard: CGColor(srgbRed: 0.97, green: 0.98, blue: 0.98, alpha: 1)
        }
    }
    func image(scale: CGFloat = 2, background: CGColor?, forceBlack: Bool = false) -> CGImage? {
        let size = area.size
        guard let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: scale, y: scale)
        draw(in: c, size: size, background: background, forceBlack: forceBlack)
        return c.makeImage()
    }
    func pngData() -> Data? { image(background: Self.background(prefs.board)).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) } }
    func pdfData() -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: area.size)
        guard let consumer = CGDataConsumer(data: data), let c = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        c.beginPDFPage(nil)
        draw(in: c, size: box.size, background: Self.background(prefs.board))
        c.endPDFPage(); c.closePDF()
        return data as Data
    }
    func export(_ type: UTType) {
        guard !document.isEmpty, let data = type == .pdf ? pdfData() : pngData() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = "Air Draw"
        panel.level = .screenSaver + 2
        NSApp.activate()
        panel.begin { r in
            guard r == .OK, let url = panel.url else { return }
            do { try data.write(to: url) } catch { NSAlert(error: error).runModal() }
        }
    }

    /// Reads handwriting on this Mac with Vision. It is made for text and is weak at formulas.
    func readHandwriting() {
        guard !document.isEmpty, !isReading, let img = image(background: CGColor(gray: 1, alpha: 1), forceBlack: true) else { return }
        isReading = true
        Task.detached(priority: .userInitiated) {
            let r = VNRecognizeTextRequest()
            r.recognitionLevel = .accurate; r.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: img).perform([r])
            let text = (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            await MainActor.run { self.recognizedText = text.isEmpty ? "No text found" : text; self.isReading = false }
        }
    }
    func dismissText() { recognizedText = nil }
}
