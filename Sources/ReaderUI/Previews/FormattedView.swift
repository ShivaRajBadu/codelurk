import AppKit
import ReaderCore

/// Formatted text at a readable width. Diagrams are drawn after it is on screen.
final class FormattedView: NSView, PreviewView, NSTextViewDelegate {
    private final class PageText: NSTextView {
        /// The free space on both sides.
        var side: CGFloat = 24
        var onOpen: (() -> Bool)?
        override var textContainerOrigin: NSPoint { NSPoint(x: side, y: textContainerInset.height) }
        /// A picture at the side that the mouse went down on.
        private var pressed: PageContainer.Side?
        private func place(_ s: PageContainer.Side) -> NSRect { (s.frame ?? .zero).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y) }
        private func picture(under e: NSEvent) -> PageContainer.Side? { let p = convert(e.locationInWindow, from: nil); return (textContainer as? PageContainer)?.sides.first { place($0).contains(p) } }

        override func drawBackground(in r: NSRect) {
            super.drawBackground(in: r)
            for s in (textContainer as? PageContainer)?.sides ?? [] where place(s).intersects(r) { s.cell.draw(withFrame: place(s), in: self) }
        }
        /// Pictures can be clicked. Those at the side aren’t part of the text, so the system doesn’t know about them.
        private func showsHand(_ e: NSEvent) -> Bool {
            let p = convert(e.locationInWindow, from: nil), layout = layoutManager!, place = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
            if picture(under: e) != nil { NSCursor.pointingHand.set(); return true }
            guard textStorage!.length > 0, visibleRect.contains(p), case let glyph = layout.glyphIndex(for: place, in: textContainer!), textStorage!.mutableString.character(at: layout.characterIndexForGlyph(at: glyph)) == 0xFFFC, layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer!).contains(place) else { return false }
            NSCursor.pointingHand.set()
            return true
        }
        override func mouseMoved(with e: NSEvent) { if !showsHand(e) { super.mouseMoved(with: e) } }
        override func cursorUpdate(with e: NSEvent) { if !showsHand(e) { super.cursorUpdate(with: e) } }
        override func mouseDown(with e: NSEvent) {
            pressed = picture(under: e)
            if pressed != nil { return }
            if e.modifierFlags.contains(.control) { rightMouseDown(with: e); return }
            super.mouseDown(with: e) // Comes back after the button is up again.
            if window != nil, selectedRange().length > 0 { asking?.selected(NSApp.currentEvent ?? e) }
        }
        weak var asking: Asking?
        /// Inside the selection it is about that, and elsewhere about the word under the pointer.
        override func rightMouseDown(with e: NSEvent) {
            guard let asking, textStorage!.length > 0 else { super.rightMouseDown(with: e); return }
            window?.makeFirstResponder(self)
            let at = characterIndexForInsertion(at: convert(e.locationInWindow, from: nil)), now = selectedRange()
            if !NSLocationInRange(at, now) { setSelectedRange(selectionRange(forProposedRange: NSRange(location: min(at, textStorage!.length - 1), length: 0), granularity: .selectByWord)) }
            asking.openMenu(e)
        }
        @objc override func paste(_ sender: Any?) { asking?.paste() }
        override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool { item.action == #selector(paste(_:)) ? asking?.canPaste == true : super.validateUserInterfaceItem(item) }
        override func mouseUp(with e: NSEvent) {
            guard let s = pressed else { super.mouseUp(with: e); return }
            pressed = nil
            if picture(under: e)?.at == s.at { delegate?.textView?(self, clickedOn: s.cell, in: place(s), at: s.at) }
        }
        override func keyDown(with e: NSEvent) {
            if e.charactersIgnoringModifiers == "\r" || e.charactersIgnoringModifiers == " ", e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, onOpen?() == true { return }
            if let asking, e.isText { asking.typed(e) } else { super.keyDown(with: e) }
        }
    }
    /// Lets the drawing of diagrams stop when the page is gone.
    private final class Job {
        private let lock = NSLock()
        private var stopped = false
        func stop() { lock.lock(); stopped = true; lock.unlock() }
        var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    }

    private(set) var page = MarkdownPage(size: 14)
    private var text: PageText!
    var textView: NSTextView? { text }
    private let scroll = NSScrollView(), host: PreviewHost
    private var job: Job?
    /// A picture opened on top of the page, and its place in the text.
    private(set) var zoom: ZoomView?
    private var zoomed: Int?

    init(host: PreviewHost) {
        self.host = host
        super.init(frame: .zero)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = Theme.background
        scroll.autoresizingMask = [.width, .height]
        addSubview(scroll)
        page.layOut(width: 600)
        showText()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Keeps lines at a readable length in a wide window.
    static func column(_ width: CGFloat) -> CGFloat { min(780, max(120, width - 48)) }

    override func layout() {
        super.layout()
        fit()
    }

    private func fit() {
        let room = scroll.contentSize.width, column = Self.column(room), place = column != page.width ? self.place : nil
        page.layOut(width: column)
        let side = max(24, (room - column) / 2), width = max(room, side + page.container.size.width + 24)
        if text.side != side || text.frame.width != width {
            text.side = side
            text.setFrameSize(NSSize(width: width, height: text.frame.height))
        }
        if place != nil { text.sizeToFit() }
        if let place { scroll(to: place) }
    }

    /// A new view for every page, since the page was laid out before it came here and a view can't change its layout.
    private func showText() {
        let hadFocus = text != nil && window?.firstResponder === text
        text = PageText(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: page.container)
        text.isEditable = false
        text.isVerticallyResizable = true
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainerInset = NSSize(width: 0, height: 24)
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.backgroundColor = Theme.background
        text.delegate = self
        text.onOpen = { [weak self] in self?.openPicture() ?? false }
        text.asking = host.asking
        text.setAccessibilityLabel("Formatted document")
        scroll.documentView = text
        fit()
        text.sizeToFit()
        if hadFocus { window?.makeFirstResponder(text) }
    }

    func show(_ new: MarkdownPage, keepPosition: Bool) {
        let old = page, place: Place = keepPosition ? self.place : (0, 0)
        job?.stop()
        page = new
        showText()
        layoutSubtreeIfNeeded()
        if keepPosition {
            let moved = Self.moved([place.at, zoomed ?? 0], from: old.text.mutableString, to: new.text.mutableString)
            scroll(to: (moved[0], place.offset))
            if zoomed != nil { zoomed = moved[1]; refreshZoom() }
        } else {
            closePicture()
            scroll(to: place)
        }
        drawDiagrams()
    }

    func close() { job?.stop() }

    // MARK: Places

    private typealias Place = (at: Int, offset: CGFloat)

    /// The first letter on screen, and how far below the edge it is.
    private var place: Place {
        let top = scroll.contentView.bounds.minY, layout = page.layout
        guard top > 0, page.text.length > 0 else { return (0, 0) }
        let glyph = layout.glyphIndex(for: NSPoint(x: 0, y: top + 1 - text.textContainerOrigin.y), in: page.container)
        return (layout.characterIndexForGlyph(at: glyph), layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + text.textContainerOrigin.y - top)
    }

    private func scroll(to place: Place) {
        var y: CGFloat = 0
        if place != (0, 0), page.text.length > 0 {
            let glyph = page.layout.glyphIndexForCharacter(at: min(max(place.at, 0), page.text.length - 1))
            y = page.layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + text.textContainerOrigin.y - place.offset
        }
        let clip = scroll.contentView
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: clip.bounds.minX, y: max(0, y)), size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    /// Where places in a text are after an edit: what comes before and after the part that differs stays the same.
    static func moved(_ places: [Int], from old: NSString, to new: NSString) -> [Int] {
        func units(_ s: NSString) -> [unichar] { var u = [unichar](repeating: 0, count: s.length); s.getCharacters(&u); return u }
        let a = units(old), b = units(new), most = min(a.count, b.count)
        var same = 0, tail = 0
        a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            while same < most, a[same] == b[same] { same += 1 }
            while tail < most - same, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        } }
        return places.map { $0 < same ? $0 : $0 >= a.count - tail ? $0 + b.count - a.count : min($0, max(same, b.count - tail - 1)) }
    }

    var topLine: Int? {
        let place = place
        return place == (0, 0) ? 0 : lines(at: place.at)?.lowerBound ?? 0
    }
    private func lines(at place: Int) -> ClosedRange<Int>? { place < page.text.length ? Markdown.lines(page.text.attribute(.sourceLines, at: place, effectiveRange: nil)) : nil }

    /// Where a line of the file is on the page. Lines that aren't shown, such as empty ones, give the text before them.
    private func range(ofLine line: Int) -> NSRange? {
        var best: (line: Int, range: NSRange)?
        page.text.enumerateAttribute(.sourceLines, in: NSRange(location: 0, length: page.text.length)) { value, range, stop in
            guard let lines = Markdown.lines(value), lines.lowerBound <= line else { return }
            if best == nil || lines.lowerBound > best!.line { best = (lines.lowerBound, range) }
            if lines.lowerBound == line { stop.pointee = true }
        }
        return best?.range
    }

    func show(line: Int, isJump: Bool) -> Bool {
        closePicture()
        guard line > 0 || isJump else { scroll(to: (0, 0)); return true }
        guard let range = range(ofLine: line) else { return page.text.length > 0 }
        isJump ? jump(to: range.location) : scroll(to: (range.location, 0))
        return true
    }
    func show(part: String) -> Bool {
        closePicture()
        guard let at = page.parts[part] ?? page.parts[part.lowercased()] else { return false }
        jump(to: at)
        return true
    }
    /// Shows a place near the top, and marks its line for a moment.
    private func jump(to at: Int) {
        scroll(to: (at, 16))
        guard at < page.text.length else { return }
        let line = page.text.mutableString.paragraphRange(for: NSRange(location: at, length: 0))
        text.setSelectedRange(NSRange(location: at, length: 0))
        if line.length > 1 { text.showFindIndicator(for: NSRange(location: line.location, length: line.length - 1)) }
    }
    var headings: [Heading]? { page.headings }

    /// The selection, or else the paragraph that was clicked. If that isn't on screen, the first one that is.
    func selectedLines() -> (lines: ClosedRange<Int>, view: NSView, place: NSRect?)? {
        guard page.text.length > 0 else { return nil }
        if let zoom, let zoomed, let lines = lines(at: zoomed) { return (lines, zoom, NSRect(x: zoom.bounds.midX, y: zoom.bounds.midY, width: 1, height: 1)) }
        let visible = text.visibleRect
        func frame(_ r: NSRect) -> NSRect { r.offsetBy(dx: text.side, dy: text.textContainerOrigin.y) }
        func place(_ r: NSRange) -> NSRect { frame(page.layout.boundingRect(forGlyphRange: page.layout.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: page.container)) }
        var range = text.selectedRange()
        if range.length == 0 {
            range = page.text.mutableString.paragraphRange(for: NSRange(location: min(range.location, page.text.length - 1), length: 0))
            if !place(range).intersects(visible) { range = page.text.mutableString.paragraphRange(for: NSRange(location: min(self.place.at, page.text.length - 1), length: 0)) }
            if range.length > 1 { range.length -= 1 }
            text.setSelectedRange(range)
        }
        var lines: ClosedRange<Int>?
        page.text.enumerateAttribute(.sourceLines, in: range) { value, _, _ in
            guard let l = Markdown.lines(value) else { return }
            lines = lines.map { min($0.lowerBound, l.lowerBound)...max($0.upperBound, l.upperBound) } ?? l
        }
        let shown = place(range).intersection(visible)
        return lines.map { ($0, text, shown.isEmpty ? nil : shown) }
    }

    // MARK: Diagrams and pictures

    private func drawDiagrams() {
        guard !page.waiting.isEmpty else { return }
        let job = Job(), page = page, sources = page.waiting.map(\.source)
        self.job = job
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var ready: [Mermaid.Outcome] = [], last = Date()
            for (i, source) in sources.enumerated() {
                if job.isStopped { return }
                ready.append(Mermaid.draw(source))
                // Several at once, so the page is laid out less often.
                guard i == sources.count - 1 || Date().timeIntervalSince(last) > 0.15 else { continue }
                let some = ready
                ready = []
                last = Date()
                DispatchQueue.main.async { if !job.isStopped { self?.fill(page, some) } }
            }
        }
    }

    /// Puts finished diagrams in place, and keeps what is being read where it is.
    private func fill(_ page: MarkdownPage, _ outcomes: [Mermaid.Outcome]) {
        var place = place
        let isAtTop = place == (0, 0)
        for outcome in outcomes {
            let d = page.waiting.removeFirst()
            switch outcome {
            case .picture(let image):
                ((page.text.attribute(.attachment, at: d.place, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell as? PictureCell)?.picture = image
                page.layout.invalidateLayout(forCharacterRange: NSRange(location: d.place, length: 1), actualCharacterRange: nil)
                page.layout.invalidateDisplay(forCharacterRange: NSRange(location: d.place, length: 1))
            case .problem(let message):
                let before = page.text.length
                page.replace(at: d.place, with: Markdown.broken(d, message, size: page.size))
                if d.place < place.at { place.at += page.text.length - before }
                if let z = zoomed, d.place < z { zoomed = z + page.text.length - before }
            }
        }
        page.layout.ensureLayout(for: page.container)
        text.sizeToFit()
        if !isAtTop { scroll(to: place) }
        refreshZoom()
    }

    private func picture(at place: Int) -> NSImage? {
        guard place < page.text.length else { return nil }
        return ((page.text.attribute(.attachment, at: place, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell as? PictureCell)?.picture(in: text)
    }

    /// Opens a picture on top of the page, where it can be made bigger.
    func openPicture(at place: Int) {
        guard let image = picture(at: place) else { return }
        closePicture()
        let v = ZoomView(frame: bounds)
        v.onClose = { [weak self] in self?.closePicture() }
        v.autoresizingMask = [.width, .height]
        addSubview(v)
        v.show(image)
        zoom = v
        zoomed = place
        text.isHidden = true // Out of the way of VoiceOver and the keyboard.
        window?.makeFirstResponder(v)
    }
    /// For the keyboard: the selected picture, or the first one on screen.
    private func openPicture() -> Bool {
        let selected = text.selectedRange(), glyphs = page.layout.glyphRange(forBoundingRect: text.visibleRect.offsetBy(dx: -text.side, dy: -text.textContainerOrigin.y), in: page.container)
        for range in [selected, page.layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)] {
            if let at = (range.location..<NSMaxRange(range)).first(where: { page.text.mutableString.character(at: $0) == 0xFFFC && picture(at: $0) != nil }) { openPicture(at: at); return true }
        }
        return false
    }
    func closePicture() {
        guard let zoom else { return }
        let hadFocus = window?.firstResponder === zoom
        zoom.removeFromSuperview()
        self.zoom = nil
        zoomed = nil
        text.isHidden = false
        if hadFocus { window?.makeFirstResponder(text) }
    }
    /// The open picture may be a diagram that was edited.
    private func refreshZoom() {
        guard let zoom, let zoomed else { return }
        if let image = picture(at: zoomed) { zoom.show(image, keepPlace: true); text.isHidden = true }
        else if page.waiting.contains(where: { $0.place == zoomed }) { text.isHidden = true } // Still being drawn.
        else { closePicture() }
    }

    func textView(_ t: NSTextView, clickedOnLink link: Any, at index: Int) -> Bool {
        if let url = link as? URL ?? (link as? String).flatMap(URL.init(string:)) { host.onLink?(url) }
        return true // Never let the system open an arbitrary link type.
    }
    func textView(_ t: NSTextView, clickedOn cell: NSTextAttachmentCellProtocol, in frame: NSRect, at index: Int) {
        if let link = page.text.attribute(.link, at: index, effectiveRange: nil) { _ = textView(t, clickedOnLink: link, at: index) } else { openPicture(at: index) }
    }
}
