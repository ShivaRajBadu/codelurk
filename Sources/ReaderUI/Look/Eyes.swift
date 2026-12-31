import AppKit

/// The eyes from the icon. They follow the pointer, and blink now and then.
final class Eyes: NSView {
    enum Mood { case calm, wide, happy }
    var mood = Mood.calm { didSet { needsDisplay = true } }
    /// Where the pupils are, from −1 to 1 in both directions.
    private(set) var gaze = NSPoint.zero
    private(set) var isBlinking = false
    private var monitor: Any?, blinks: Timer?
    /// Someone who asked the Mac for less movement gets none here.
    private var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard let window, !isStill else { return }
        window.acceptsMouseMovedEvents = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in
            if let self, e.window === self.window, !self.isHiddenOrHasHiddenAncestor { self.look(at: self.convert(e.locationInWindow, from: nil)) }
            return e
        }
        let t = Timer(timeInterval: 4.3, repeats: true) { [weak self] _ in self?.blink() }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        blinks = t
    }
    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        blinks?.invalidate()
        blinks = nil
    }
    deinit { stop() }

    func look(at p: NSPoint) {
        let dx = p.x - bounds.midX, dy = p.y - bounds.midY, far = max(1, hypot(dx, dy)), reach = min(1, far / 160)
        let new = NSPoint(x: dx / far * reach, y: dy / far * reach)
        if abs(new.x - gaze.x) + abs(new.y - gaze.y) > 0.02 { gaze = new; needsDisplay = true }
    }
    private func blink() {
        if isHiddenOrHasHiddenAncestor || window?.occlusionState.contains(.visible) != true { return }
        isBlinking = true
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in self?.isBlinking = false; self?.needsDisplay = true }
    }

    override func draw(_ dirty: NSRect) {
        // As in the icon: a dark tile with lines of code, two of them changed, and eyes between those.
        let s = min(bounds.width, bounds.height), k = s / 824, x0 = bounds.midX - s / 2, y0 = bounds.midY - s / 2
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x0 + (x - 100) * k, y: y0 + (924 - y - h) * k, width: w * k, height: h * k) }
        func fill(_ r: NSRect, _ radius: CGFloat, _ color: UInt32) {
            NSColor(srgbRed: CGFloat(color >> 16 & 255) / 255, green: CGFloat(color >> 8 & 255) / 255, blue: CGFloat(color & 255) / 255, alpha: 1).setFill()
            NSBezierPath(roundedRect: r, xRadius: radius * k, yRadius: radius * k).fill()
        }
        let tile = box(100, 100, 824, 824)
        fill(tile, 185, 0x14171C)
        NSColor(white: 0.5, alpha: 0.4).setStroke()
        let edge = NSBezierPath(roundedRect: tile.insetBy(dx: 0.5, dy: 0.5), xRadius: 185 * k, yRadius: 185 * k)
        edge.stroke()
        fill(box(192, 216, 392, 66), 33, 0x454D5B)
        fill(box(192, 742, 300, 66), 33, 0x454D5B)
        let open: CGFloat = mood == .wide ? 40 : 0
        fill(box(192, 324 - open, 640, 72), 36, 0xF0625A)
        fill(box(192, 628 + open, 640, 72), 36, 0x3FB950)
        for middle in [CGFloat(360), 664] {
            if isBlinking || mood == .happy {
                let lid = NSBezierPath(), c = box(middle - 80, 460, 160, 100)
                lid.move(to: NSPoint(x: c.minX, y: c.midY - (mood == .happy ? c.height * 0.3 : 0)))
                lid.curve(to: NSPoint(x: c.maxX, y: c.midY - (mood == .happy ? c.height * 0.3 : 0)), controlPoint1: NSPoint(x: c.minX + c.width * 0.25, y: mood == .happy ? c.maxY : c.midY), controlPoint2: NSPoint(x: c.maxX - c.width * 0.25, y: mood == .happy ? c.maxY : c.midY))
                lid.lineWidth = 34 * k
                lid.lineCapStyle = .round
                NSColor(srgbRed: 0.96, green: 0.95, blue: 0.92, alpha: 1).setStroke()
                lid.stroke()
                continue
            }
            fill(box(middle - 136, 414 - open, 272, 196 + 2 * open), 110, 0xF5F2EA)
            let size: CGFloat = mood == .wide ? 92 : 116
            fill(box(middle - size / 2 + gaze.x * 66, 512 - size / 2 - gaze.y * (34 + open), size, size), size / 2, 0x14171C)
        }
    }
    override func isAccessibilityElement() -> Bool { false }
}

/// Paper snippets in the colours of added and removed lines. Gone after a few seconds.
enum Confetti {
    static func burst(over view: NSView) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        view.wantsLayer = true
        let e = CAEmitterLayer()
        e.frame = view.bounds
        e.emitterPosition = CGPoint(x: view.bounds.midX, y: view.isFlipped ? 0 : view.bounds.maxY)
        e.emitterSize = CGSize(width: view.bounds.width, height: 1)
        e.emitterShape = .line
        e.emitterCells = [0x57C26E, 0xF47067, 0xFFD75E, 0x4FB3FF, 0xE08BDB].map { (v: UInt32) in
            let c = CAEmitterCell()
            c.contents = NSImage(size: NSSize(width: 14, height: 5), flipped: false) { NSColor.white.setFill(); NSBezierPath(roundedRect: $0, xRadius: 2.5, yRadius: 2.5).fill(); return true }.cgImage(forProposedRect: nil, context: nil, hints: nil)
            c.color = CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
            c.birthRate = 26
            c.lifetime = 5
            c.velocity = 190
            c.velocityRange = 90
            c.emissionLongitude = view.isFlipped ? .pi / 2 : -.pi / 2
            c.emissionRange = .pi / 5
            c.yAcceleration = view.isFlipped ? 120 : -120
            c.spin = 3
            c.spinRange = 5
            c.scale = 0.8
            c.scaleRange = 0.4
            return c
        }
        view.layer?.addSublayer(e)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { e.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { e.removeFromSuperlayer() }
    }
}
