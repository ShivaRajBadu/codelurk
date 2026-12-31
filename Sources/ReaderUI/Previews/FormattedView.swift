import AppKit

/// Formatted text at a readable width.
final class FormattedView: NSView, PreviewView, NSTextViewDelegate {
    private let text: NSTextView
    var textView: NSTextView? { text }
    private let scroll = NSScrollView()
    private let host: PreviewHost

    init(host: PreviewHost) {
        self.host = host
        // TextKit 1 draws tables and code backgrounds.
        let storage = NSTextStorage(), layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        text = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: container)
        super.init(frame: .zero)
        text.isEditable = false
        text.isVerticallyResizable = true
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.backgroundColor = Theme.background
        text.delegate = self
        text.setAccessibilityLabel("Formatted document")
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = Theme.background
        scroll.autoresizingMask = [.width, .height]
        scroll.frame = bounds
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Keeps lines at a readable length in a wide window.
    override func layout() {
        super.layout()
        let width = scroll.contentSize.width, side = max(24, (width - 780) / 2)
        if text.frame.width != width { text.setFrameSize(NSSize(width: width, height: text.frame.height)) }
        if text.textContainerInset.width != side { text.textContainerInset = NSSize(width: side, height: 24) }
    }

    func show(_ page: NSAttributedString, keepPosition: Bool) {
        let y = scroll.contentView.bounds.minY
        text.setSelectedRange(NSRange(location: 0, length: 0))
        text.textStorage?.setAttributedString(page)
        layoutSubtreeIfNeeded()
        text.layoutManager?.ensureLayout(for: text.textContainer!)
        text.sizeToFit()
        let clip = scroll.contentView
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: keepPosition ? y : 0), size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    func textView(_ t: NSTextView, clickedOnLink link: Any, at index: Int) -> Bool {
        if let url = link as? URL ?? (link as? String).flatMap(URL.init(string:)) { host.onLink?(url) }
        return true // Never let the system open an arbitrary link type.
    }
}
