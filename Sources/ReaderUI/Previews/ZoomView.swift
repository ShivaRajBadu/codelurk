import AppKit

/// One picture that can be made bigger: with a pinch, ⌘ and scrolling, a double click, or the keys +, − and 0.
final class ZoomView: NSView {
    /// Keeps a picture smaller than the window in the middle.
    private final class MiddleClip: NSClipView {
        override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
            var r = super.constrainBoundsRect(proposed)
            guard let d = documentView?.frame else { return r }
            if r.width > d.width { r.origin.x = (d.width - r.width) / 2 }
            if r.height > d.height { r.origin.y = (d.height - r.height) / 2 }
            return r
        }
    }
    private final class Scroll: NSScrollView {
        var onZoom: ((CGFloat, NSEvent) -> Void)?
        var onScroll: (() -> Void)?
        override func scrollWheel(with e: NSEvent) {
            if e.modifierFlags.contains(.command) { onScroll?(); onZoom?(exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.01 : 0.1)), e) } else { onScroll?(); super.scrollWheel(with: e) }
        }
    }
    private final class PictureView: NSView {
        var image: NSImage? { didSet { needsDisplay = true } }
        var onDoubleClick: ((NSEvent) -> Void)?
        override var isFlipped: Bool { true }
        override func draw(_ dirty: NSRect) { image?.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue]) }
        override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { onDoubleClick?(e) } else { super.mouseDown(with: e) } }
    }

    private let scroll = Scroll(), picture = PictureView()
    private let button = HandButton(title: "Close", target: nil, action: nil)
    /// Closes the view. Without it, there is no button.
    var onClose: (() -> Void)? { didSet { button.isHidden = onClose == nil } }
    private var isFitted = true
    /// Nobody has zoomed or moved yet.
    private var isStarting = false
    var magnification: CGFloat { scroll.magnification }

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.contentView = MiddleClip()
        scroll.documentView = picture
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = Theme.background
        scroll.allowsMagnification = true
        scroll.frame = bounds
        scroll.autoresizingMask = [.width, .height]
        scroll.onZoom = { [weak self] by, e in self?.zoom(by: by, at: e) }
        scroll.onScroll = { [weak self] in self?.isStarting = false }
        picture.onDoubleClick = { [weak self] in self?.switchSize(at: $0) }
        picture.setAccessibilityElement(true)
        picture.setAccessibilityRole(.image)
        button.target = self
        button.action = #selector(close)
        button.isHidden = true
        button.toolTip = "Back to the page (Escape)"
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        addSubview(button)
        NSLayoutConstraint.activate([button.topAnchor.constraint(equalTo: topAnchor, constant: 12), button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20)])
        NotificationCenter.default.addObserver(self, selector: #selector(pinched), name: NSScrollView.willStartLiveMagnifyNotification, object: scroll)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Shows a picture. One that replaces another of the same size stays where it is.
    func show(_ image: NSImage, keepPlace: Bool = false) {
        let isSame = keepPlace && picture.frame.size == image.size
        picture.image = image
        picture.setAccessibilityLabel(image.accessibilityDescription ?? "Picture")
        picture.setFrameSize(image.size)
        if !isSame { start() }
    }

    private var share: (width: CGFloat, height: CGFloat) {
        guard picture.frame.width > 0, picture.frame.height > 0 else { return (1, 1) }
        return ((bounds.width - 48) / picture.frame.width, (bounds.height - 48) / picture.frame.height)
    }
    private var fitting: CGFloat { max(0.001, min(1, share.width, share.height)) }
    /// Shows the whole picture, or the beginning of a long one that would be too small to read.
    private func start() {
        fit()
        isStarting = true
        let readable = min(1, max(share.width, share.height))
        guard fitting < 0.5, readable > fitting * 1.5 else { return }
        scroll.magnification = readable
        isFitted = false
        let clip = scroll.contentView
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: .zero, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }
    /// As big as the window allows, but never enlarged.
    private func fit() {
        scroll.minMagnification = min(0.1, fitting)
        scroll.maxMagnification = 16
        scroll.magnification = fitting
        isFitted = true
        isStarting = false
    }
    private var laidOut = NSSize.zero
    override func layout() {
        let old = laidOut
        super.layout()
        laidOut = bounds.size
        if bounds.size == old { return }
        if isStarting { start() } else if isFitted { fit() }
    }
    @objc private func pinched() { isFitted = false; isStarting = false }

    private func zoom(by factor: CGFloat, at e: NSEvent? = nil) {
        let middle = NSPoint(x: scroll.contentView.bounds.midX, y: scroll.contentView.bounds.midY)
        isFitted = false
        isStarting = false
        scroll.setMagnification(min(scroll.maxMagnification, max(scroll.minMagnification, scroll.magnification * factor)), centeredAt: e.map { scroll.contentView.convert($0.locationInWindow, from: nil) } ?? middle)
    }
    /// Between the whole picture and its real size, or twice that if it fits.
    private func switchSize(at e: NSEvent) {
        if isFitted { zoom(by: (fitting < 0.99 ? 1 : 2) / scroll.magnification, at: e) } else { fit() }
    }
    @objc private func close() { onClose?() }

    override var acceptsFirstResponder: Bool { true }
    override func cancelOperation(_ sender: Any?) { onClose?() }
    override func keyDown(with e: NSEvent) {
        func move(_ x: CGFloat, _ y: CGFloat) {
            isStarting = false
            let clip = scroll.contentView, step = 60 / scroll.magnification
            clip.scroll(to: clip.constrainBoundsRect(clip.bounds.offsetBy(dx: x * step, dy: y * step)).origin)
            scroll.reflectScrolledClipView(clip)
        }
        guard e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { super.keyDown(with: e); return }
        switch e.charactersIgnoringModifiers {
        case "+", "=": zoom(by: 1.25)
        case "-": zoom(by: 0.8)
        case "0": fit()
        case "\u{1B}": if let onClose { onClose() } else { super.keyDown(with: e) }
        default:
            switch e.specialKey {
            case .leftArrow?: move(-1, 0)
            case .rightArrow?: move(1, 0)
            case .upArrow?: move(0, -1)
            case .downArrow?: move(0, 1)
            default: super.keyDown(with: e)
            }
        }
    }
}
