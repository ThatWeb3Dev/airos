import AppKit
import QuartzCore

/// Draws ink, laser, eraser and cursor effects with Core Animation, so the GPU does the work and
/// finished strokes cost nothing.
@MainActor final class InkView: NSView {
    private unowned let model: AppModel
    private let origin: CGPoint            // of this display, in global top-left points
    private let ink = CALayer(), liveLayer = CALayer(), effects = CALayer()
    private var strokeLayers: [UUID: CALayer] = [:]
    private var liveShapes: [CAShapeLayer] = []
    private var liveID: UUID?
    private let laser = CALayer(), hover = CAShapeLayer(), eraser = CAShapeLayer(), sparks = CAEmitterLayer(), ring = CAShapeLayer()
    private var trail: [CAShapeLayer] = [], trailPoints: [CGPoint] = []
    private var trailTimer: Timer?

    override var isFlipped: Bool { true }

    init(model: AppModel, frame: CGRect, origin: CGPoint) {
        self.model = model; self.origin = origin
        super.init(frame: frame)
        wantsLayer = true
        for l in [ink, liveLayer, effects] { l.frame = bounds; layer?.addSublayer(l) }
        setUpEffects()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func local(_ p: CGPoint) -> CGPoint { p - origin }

    private func setUpEffects() {
        let red = CGColor(srgbRed: 1, green: 0.2, blue: 0.25, alpha: 1)
        for i in 0..<12 {
            let l = CAShapeLayer()
            l.strokeColor = red; l.fillColor = nil; l.lineCap = .round
            l.opacity = Float(i + 1) / 16; l.lineWidth = 2 + CGFloat(i) * 0.7
            effects.addSublayer(l); trail.append(l)
        }
        for (size, alpha) in [(46.0, 0.12), (28.0, 0.25), (14.0, 1.0)] {
            let d = CALayer()
            d.bounds = CGRect(x: 0, y: 0, width: size, height: size); d.cornerRadius = size / 2
            d.backgroundColor = red.copy(alpha: alpha); laser.addSublayer(d)
        }
        let core = CALayer(); core.bounds = CGRect(x: 0, y: 0, width: 5, height: 5); core.cornerRadius = 2.5
        core.backgroundColor = CGColor(gray: 1, alpha: 1); laser.addSublayer(core)
        laser.isHidden = true; effects.addSublayer(laser)

        hover.fillColor = nil; hover.lineWidth = 1.5; hover.isHidden = true; effects.addSublayer(hover)
        eraser.path = CGPath(ellipseIn: CGRect(x: -InkModel.eraserRadius, y: -InkModel.eraserRadius, width: InkModel.eraserRadius * 2, height: InkModel.eraserRadius * 2), transform: nil)
        eraser.fillColor = CGColor(gray: 1, alpha: 0.08); eraser.strokeColor = CGColor(gray: 0.75, alpha: 0.9); eraser.lineWidth = 1.5
        eraser.lineDashPattern = [5, 4]; eraser.isHidden = true; effects.addSublayer(eraser)

        ring.path = CGPath(ellipseIn: CGRect(x: -17, y: -17, width: 34, height: 34), transform: nil)
        ring.fillColor = Palette.cyanCG.copy(alpha: 0.10); ring.strokeColor = Palette.cyanCG.copy(alpha: 0.7); ring.lineWidth = 1.5
        ring.opacity = 0; effects.addSublayer(ring)

        let dot = CAEmitterCell()
        dot.contents = Self.spark; dot.birthRate = 70; dot.lifetime = 0.7; dot.lifetimeRange = 0.3
        dot.velocity = 26; dot.velocityRange = 30; dot.emissionRange = 2 * .pi; dot.yAcceleration = 24
        dot.scale = 0.11; dot.scaleRange = 0.07; dot.scaleSpeed = -0.12; dot.alphaSpeed = -1.3
        dot.name = "dot"
        sparks.emitterCells = [dot]; sparks.emitterShape = .point; sparks.birthRate = 0; sparks.renderMode = .additive
        sparks.frame = bounds; effects.addSublayer(sparks)
    }
    private static let spark: CGImage? = {
        let c = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let g = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)] as CFArray, locations: nil)!
        c.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
        return c.makeImage()
    }()

    // MARK: Strokes

    /// Glow is made of wider, fainter copies of the line. That is much cheaper than a blurred shadow.
    private func shapes(for s: Stroke) -> [CAShapeLayer] {
        let glows = model.prefs.effects && model.prefs.board != .whiteboard && s.tool == .pen
        let passes: [(CGFloat, Float)] = s.tool == .highlighter ? [(1, 0.35)] : glows ? [(4.2, 0.07), (2.6, 0.14), (1.6, 0.3), (1, 1)] : [(1, 1)]
        var out = passes.map { w, a -> CAShapeLayer in
            let l = CAShapeLayer()
            l.fillColor = nil; l.strokeColor = s.color.cgColor; l.lineCap = .round; l.lineJoin = .round
            l.lineWidth = s.width * w; l.opacity = a
            return l
        }
        if glows {      // a bright filament in the middle of the line
            let l = CAShapeLayer()
            l.fillColor = nil; l.strokeColor = CGColor(gray: 1, alpha: 1); l.lineCap = .round; l.lineJoin = .round
            l.lineWidth = s.width * 0.35; l.opacity = 0.75
            out.append(l)
        }
        return out
    }
    private func path(_ s: Stroke) -> CGPath {
        var t = CGAffineTransform(translationX: -origin.x, y: -origin.y)
        return s.path.copy(using: &t) ?? s.path
    }

    func refresh() {
        let m = model.ink
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let wanted = Set(m.document.strokes.map(\.id))
        for (id, l) in strokeLayers where !wanted.contains(id) { fadeOut(l); strokeLayers[id] = nil }
        for s in m.document.strokes where strokeLayers[s.id] == nil {
            let group = CALayer(); group.frame = bounds
            for l in shapes(for: s) { l.path = path(s); group.addSublayer(l) }
            ink.addSublayer(group); strokeLayers[s.id] = group
        }
        if let s = m.live {
            if liveID != s.id {
                liveShapes.forEach { $0.removeFromSuperlayer() }
                liveShapes = shapes(for: s); liveShapes.forEach(liveLayer.addSublayer); liveID = s.id
                (sparks.emitterCells?.first)?.color = s.color.cgColor
            }
            let p = path(s)
            liveShapes.forEach { $0.path = p }
            if model.prefs.effects && model.prefs.particles, let tip = s.points.last { sparks.emitterPosition = local(tip); sparks.birthRate = 1 }
        } else {
            liveShapes.forEach { $0.removeFromSuperlayer() }; liveShapes = []; liveID = nil
            sparks.birthRate = 0
        }

        laser.isHidden = m.laserPoint == nil
        if let p = m.laserPoint { laser.position = local(p); trailPoints.append(local(p)); if trailPoints.count > 13 { trailPoints.removeFirst() } ; keepTrailMoving() }
        else { trailPoints = [] }
        drawTrail()

        hover.isHidden = m.hoverPoint == nil
        if let p = m.hoverPoint {
            let r = max(4, model.prefs.inkWidth * (model.prefs.inkTool == .highlighter ? 2 : 0.5) + 3)
            hover.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), transform: nil)
            hover.strokeColor = model.prefs.inkColor.cgColor; hover.fillColor = model.prefs.inkColor.cgColor.copy(alpha: 0.25)
            hover.position = local(p)
        }
        eraser.isHidden = m.erasePoint == nil
        if let p = m.erasePoint { eraser.position = local(p) }
        CATransaction.commit()
    }

    private func fadeOut(_ l: CALayer) {
        CATransaction.begin(); CATransaction.setDisableActions(false); CATransaction.setAnimationDuration(0.22)
        CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        l.opacity = 0
        CATransaction.commit()
    }
    private func drawTrail() {
        for (i, l) in trail.enumerated() {
            let k = trailPoints.count - 1 - (trail.count - i)
            guard model.prefs.effects, k >= 0 else { l.path = nil; continue }
            let p = CGMutablePath(); p.move(to: trailPoints[k]); p.addLine(to: trailPoints[k + 1]); l.path = p
        }
    }
    /// Shortens the laser trail while the hand rests.
    private func keepTrailMoving() {
        guard trailTimer == nil else { return }
        trailTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.trailPoints.count > 1 else { t.invalidate(); self?.trailTimer = nil; return }
                self.trailPoints.removeFirst()
                CATransaction.begin(); CATransaction.setDisableActions(true); self.drawTrail(); CATransaction.commit()
            }
        }
    }

    // MARK: Cursor glow

    /// A ring that closes around the cursor while the fingers come together.
    func approach(at p: CGPoint?, _ closeness: Double) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if let p, closeness > 0.15 {
            let k = 1.7 - 1.15 * closeness
            ring.position = local(p); ring.transform = CATransform3DMakeScale(k, k, 1); ring.opacity = Float(0.25 + 0.75 * closeness)
        } else { ring.opacity = 0; ring.transform = CATransform3DIdentity }
        CATransaction.commit()
    }
    func glow(at p: CGPoint?) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if let p { ring.position = local(p); ring.opacity = 0.55 }
        CATransaction.commit()
        if p == nil { ring.opacity = 0 }
    }
    func pulse(at p: CGPoint) {
        let l = CAShapeLayer()
        l.path = ring.path; l.fillColor = nil; l.strokeColor = Palette.cyanCG; l.lineWidth = 2.5; l.position = local(p); l.opacity = 0
        effects.addSublayer(l)
        let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.45; grow.toValue = 1.9
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
        let g = CAAnimationGroup(); g.animations = [grow, fade]; g.duration = 0.42; g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin(); CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        l.add(g, forKey: nil)
        CATransaction.commit()
    }

    // MARK: Drawing with the mouse or trackpad, when the overlay takes clicks

    private func global(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) + origin }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) {
        if e.keyCode == Keyboard.escape { model.stage.closeBoard() }
        else if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers?.lowercased() == "z" { e.modifierFlags.contains(.shift) ? model.ink.redo() : model.ink.undo() }
        else { super.keyDown(with: e) }
    }
    override func mouseDown(with e: NSEvent) { model.ink.begin(global(e)) }
    override func mouseDragged(with e: NSEvent) { model.ink.move(global(e)) }
    override func mouseUp(with e: NSEvent) { model.ink.end() }
    override func rightMouseDragged(with e: NSEvent) { model.ink.erase(global(e)) }
    override func rightMouseUp(with e: NSEvent) { model.ink.hover(nil) }
}
