import AppKit
import ReaderCore

/// Shows one file: its code, a picture, a message, or a preview on top.
final class CodeView: NSView {
    let textView: CodeTextView
    let scroll = NSScrollView()
    let gutter = GutterView()
    let imageView = NSImageView()
    let message = NSTextField(wrappingLabelWithString: "")
    private var gutterWidth: NSLayoutConstraint!
    private var messageCenter: NSLayoutConstraint!
    private var messageBottom: NSLayoutConstraint!
    private(set) var fontSize: CGFloat
    var sheet: Sheet { textView.sheet }
    var document: Document { sheet.document }
    private(set) lazy var findBar = FindBar(textView)
    private var barHeight: NSLayoutConstraint!
    private let barPlace = NSView()
    /// Where the changes are in the whole file.
    let marks = MarkStrip()
    private var marksWidth: NSLayoutConstraint!
    let map = CodeMap()
    private var mapWidth: NSLayoutConstraint!
    /// Off for the earlier version, which scrolls along with the current one.
    var showsMarks = true

    init(_ sheet: Sheet = Sheet()) {
        fontSize = Settings.textSize
        textView = CodeTextView(sheet)
        super.init(frame: .zero)
        wantsLayer = true
        textView.setAccessibilityLabel("Code")
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = Theme.background
        scroll.contentView.postsBoundsChangedNotifications = true
        gutter.textView = textView
        message.alignment = .center
        message.textColor = .secondaryLabelColor
        message.font = .systemFont(ofSize: 14)
        message.isSelectable = false

        imageView.imageScaling = .scaleProportionallyDown
        for p in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            imageView.setContentCompressionResistancePriority(.init(1), for: p)
            imageView.setContentHuggingPriority(.init(1), for: p)
        }
        barHeight = barPlace.heightAnchor.constraint(equalToConstant: 0)
        for v in [barPlace, gutter, scroll, map, marks, message, imageView] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        messageCenter = message.centerYAnchor.constraint(equalTo: centerYAnchor)
        messageBottom = message.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16)
        marksWidth = marks.widthAnchor.constraint(equalToConstant: 0)
        marks.textView = textView
        map.textView = textView
        map.onGo = { [weak self] in self?.go(toMark: nil, y: $0) }
        mapWidth = map.widthAnchor.constraint(equalToConstant: 0)
        marks.onClick = { [weak self] in self?.go(toMark: $0, y: $1) }
        gutterWidth = gutter.widthAnchor.constraint(equalToConstant: 44)
        NSLayoutConstraint.activate([
            barPlace.topAnchor.constraint(equalTo: topAnchor), barPlace.leadingAnchor.constraint(equalTo: leadingAnchor), barPlace.trailingAnchor.constraint(equalTo: trailingAnchor), barHeight,
            gutter.leadingAnchor.constraint(equalTo: leadingAnchor), gutter.topAnchor.constraint(equalTo: barPlace.bottomAnchor), gutter.bottomAnchor.constraint(equalTo: bottomAnchor), gutterWidth,
            scroll.leadingAnchor.constraint(equalTo: gutter.trailingAnchor), scroll.trailingAnchor.constraint(equalTo: map.leadingAnchor), map.trailingAnchor.constraint(equalTo: marks.leadingAnchor), map.topAnchor.constraint(equalTo: scroll.topAnchor), map.bottomAnchor.constraint(equalTo: scroll.bottomAnchor), mapWidth,
            marks.trailingAnchor.constraint(equalTo: trailingAnchor), marks.topAnchor.constraint(equalTo: scroll.topAnchor), marks.bottomAnchor.constraint(equalTo: scroll.bottomAnchor), marksWidth,
            scroll.topAnchor.constraint(equalTo: barPlace.bottomAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            message.centerXAnchor.constraint(equalTo: centerXAnchor), messageCenter,
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 20), imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20), imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            imageView.bottomAnchor.constraint(equalTo: message.topAnchor, constant: -12),
            message.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -60),
        ])
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: name, object: scroll.contentView)
        }
        textView.onMove = { [weak self] in self?.onPlace?() }
        textView.onPoint = { [weak self] in self?.gutter.pointed = $0 }
        applyMetrics()
        show(message: "")
    }
    required init?(coder: NSCoder) { fatalError() }

    var onScroll: (() -> Void)?
    @objc private func scrolled() { textView.fit(); gutter.pointed = nil; gutter.needsDisplay = true; window?.invalidateCursorRects(for: gutter); map.needsDisplay = true; marks.update(); onScroll?(); onPlace?() }
    /// The cursor or the part on screen has moved.
    var onPlace: (() -> Void)?

    /// Shows the map if it is wanted and there is room for it.
    func updateMap() {
        let shows = showsMarks && Settings.codeMap.value && !scroll.isHidden && bounds.width >= 560
        map.isHidden = !shows
        mapWidth.constant = shows ? CodeMap.width : 0
        map.needsDisplay = true
    }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); if mapWidth != nil { updateMap() } }


    /// Moves to the same height as another view, for reading two versions side by side.
    func match(scrollOf other: CodeView) {
        let clip = scroll.contentView, y = other.scroll.contentView.bounds.minY
        guard abs(clip.bounds.minY - y) > 0.5 else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
    }

    private func applyMetrics() {
        textView.setFont(.monospacedSystemFont(ofSize: fontSize, weight: .regular))
        gutter.font = .monospacedDigitSystemFont(ofSize: max(9, fontSize - 2), weight: .regular)
    }

    /// Text wraps from the start, code only when asked to.
    static func wrapping(_ doc: Document) -> Setting<Bool> { doc.isProse ? Settings.wrapText : Settings.wrapCode }
    func updateWrapping() { textView.wraps = Self.wrapping(document).value; marks.update() }

    /// Takes the text size from the settings.
    func updateFontSize() {
        fontSize = Settings.textSize
        applyMetrics()
    }

    private func show(image: NSImage?) {
        imageView.image = image
        imageView.isHidden = image == nil
        messageCenter.isActive = image == nil
        messageBottom.isActive = image != nil
    }

    func show(message text: String, image: NSImage? = nil, document: Document = Document()) {
        removePreview()
        show(image: image)
        textView.show(document)
        message.stringValue = text
        message.isHidden = false
        barHeight.constant = 0
        scroll.isHidden = true
        gutter.isHidden = true
        marks.isHidden = true
        updateMap()
    }

    /// - Parameter anchor: Where a line should be, instead of what is at the top now.
    func show(_ doc: Document, position: Sheet.Position, anchor: Sheet.Anchor? = nil) {
        if let m = doc.message { show(message: m, image: doc.image, document: doc); return }
        show(image: nil)
        let hadFocus = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true && !isFinding
        var held: Sheet.Held?
        if case .keep = position { held = sheet.held(for: doc, on: textView.screen, anchor: anchor ?? preview?.topLine.map { (Int32($0), 0) }) }
        let before = preview
        show(preview: doc.preview, isSameFile: held != nil)
        let x = scroll.contentView.bounds.minX
        message.isHidden = !doc.rows.isEmpty || preview != nil
        message.stringValue = message.isHidden ? "" : "This file is empty."
        // Under a preview the source is hidden, or the keyboard and VoiceOver would still reach it.
        scroll.isHidden = doc.rows.isEmpty || preview != nil
        gutter.isHidden = scroll.isHidden
        gutter.show(doc)
        textView.show(doc)
        marks.marks = showsMarks ? doc.marks : []
        marks.isHidden = scroll.isHidden || marks.marks.isEmpty
        marksWidth.constant = marks.isHidden ? 0 : MarkStrip.width
        updateMap()
        updateWrapping()
        // Numbers only go up, so the last ones are the widest. With hidden lines they are far above the number of rows.
        let last = Int(max(doc.rows.last { $0.isCurrent }?.line ?? 0, doc.rows.last { $0.kind != .filler }?.line ?? 0))
        let digits = CGFloat(max(3, String(max(doc.rows.count, last + 1)).count))
        gutterWidth.constant = ("8" as NSString).size(withAttributes: [.font: gutter.font]).width * digits + GutterView.room
        layoutSubtreeIfNeeded()
        if let place = sheet.arrival(at: position, height: textView.screen.height, held: held) { go(to: place, x: x) }
        if let preview {
            switch position {
            case .restore(let line), .match(let line, _): _ = preview.show(line: Int(line), isJump: false)
            case .part(let name): _ = preview.show(part: name)
            // From the source to the page. A page that was there already keeps its own place.
            case .keep: if let line = held?.line, preview !== before { _ = preview.show(line: Int(line), isJump: false) }
            case .top, .firstChange, .lastChange: break
            }
        }
        if hadFocus { window?.makeFirstResponder(preview.flatMap(Self.focusable) ?? (scroll.isHidden ? nil : textView)) }
        gutter.needsDisplay = true
        // The same search goes on in the new text.
        if isFinding { findBar.search(jump: false) }
    }

    /// The part of a preview that takes the keyboard.
    private static func focusable(_ v: NSView) -> NSView? {
        if v.isHidden { return nil }
        if v.acceptsFirstResponder, !(v is NSScrollView) { return v }
        for s in v.subviews { if let found = focusable(s) { return found } }
        return nil
    }

    func go(to a: Sheet.Arrival, x: CGFloat = 0) {
        let clip = scroll.contentView, y = a.row == 0 && a.offset == 0 ? 0 : textView.y(ofRow: a.row) - CGFloat(a.offset) * textView.lineHeight
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: a.keepsSide ? x : 0, y: max(0, y)), size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
        textView.selectionChanged()
        guard let place = a.place.map({ NSRange($0) }) else { return }
        if a.isWords { textView.scrollRangeToVisible(place) } // They may be far to the right.
        textView.flash(place)
    }

    /// The selected lines, or the line with the cursor, as they are numbered in the current file.
    /// The earlier version, beside the current one, gives the rows of that one.
    func selectedLines(beside right: [Row]? = nil) -> Sheet.Lines? {
        if let preview { return preview.selectedLines().flatMap { sheet.lines($0.lines) } }
        return sheet.selectedLines(visible: textView.rowsOnScreen, beside: right)
    }

    /// Where the selection or the cursor is, as far as that can be seen.
    var selectionOnScreen: (view: NSView, rect: NSRect)? {
        if let preview { return preview.selectedLines().flatMap { l in l.place.map { (l.view, $0) } } }
        let s = textView.selectedRange(), seen = textView.visibleRect
        let cursor = NSRect(origin: textView.place(of: s.location), size: NSSize(width: 1, height: textView.lineHeight))
        let r = textView.rects(for: s, within: textView.rowRange(in: seen)).reduce(s.length == 0 ? cursor : .null) { $0.union($1) }
        return !r.isNull && r.intersects(seen) ? (textView, r.intersection(seen)) : nil
    }
    /// The same for a popover, which has to be somewhere.
    var selectionRect: NSRect { selectionOnScreen?.rect ?? NSRect(x: textView.visibleRect.minX + 40, y: textView.visibleRect.midY, width: 1, height: 1) }

    /// Whether more than spaces is selected.
    var selectsSomething: Bool {
        if isPreviewing { return selectedWords?.contains { !$0.isWhitespace } ?? false }
        return sheet.text.units[sheet.selection].contains { $0 > 32 && $0 != 160 }
    }
    /// The selected text. Nil if there is none.
    var selectedWords: String? {
        guard isPreviewing else { let s = textView.selectedRange(); return s.length > 0 ? textView.substring(s) : nil }
        return preview?.textView.flatMap { t in let s = t.selectedRange(); return s.length > 0 ? (t.string as NSString).substring(with: s) : nil }
    }
    /// Where the selection is in its line, and what it says. Nil if it is the whole line, or several.
    var selectedPart: String? {
        guard !isPreviewing, selectsSomething else { return nil }
        let s = sheet.selection, row = textView.row(at: s.lowerBound), line = sheet.characters(ofRow: row), units = sheet.text.units
        guard row == textView.row(at: s.upperBound - 1) else { return nil }
        func isSpace(_ i: Int) -> Bool { units[i] <= 32 }
        func trimmed(_ r: Range<Int>) -> Range<Int> { var (a, b) = (r.lowerBound, r.upperBound); while a < b, isSpace(a) { a += 1 }; while b > a, isSpace(b - 1) { b -= 1 }; return a..<b }
        let part = trimmed(s)
        if part == trimmed(line) { return nil }
        func text(_ r: Range<Int>) -> String { String(decoding: units[r], as: UTF16.self) }
        let words = text(part), column = text(line.lowerBound..<part.lowerBound).count + 1
        return words.count <= 80 ? "“\(words)” at column \(column)" : "columns \(column)–\(column + words.count - 1)"
    }
    /// Whether the mouse or the keys went up from where the selection began.
    var selectsUpward: Bool { !isPreviewing && sheet.head < sheet.anchor && textView.row(at: sheet.head) != textView.row(at: sheet.anchor) }
    /// Whether lines that changed are among those a comment would be about.
    var choosesChanges: Bool {
        guard !isPreviewing, !textView.rows.isEmpty else { return false }
        let s = sheet.selection, rows = textView.row(at: s.lowerBound)...textView.row(at: max(s.lowerBound, s.upperBound - 1))
        return textView.rows[rows].contains { $0.kind == .added || $0.kind == .removed }
    }
    /// Without a cursor, a comment is about the first line on screen. Then that should be seen.
    func showWhatIsChosen() {
        guard !isPreviewing, !textView.showsCursorLine, let first = textView.rowsOnScreen.first(where: { textView.rows[$0].isCurrent }) else { return }
        textView.setSelectedRange(textView.characters(ofRow: first))
    }

    private func go(toMark row: Int?, y: CGFloat) {
        if let row { go(to: sheet.jump(to: row, height: textView.screen.height)); return }
        let clip = scroll.contentView
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: clip.bounds.minX, y: y - clip.bounds.height / 2), size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    /// Finds text in what is on screen. Returns whether that is possible.
    func find(_ sender: NSMenuItem) -> Bool {
        guard let preview else {
            if scroll.isHidden { return false }
            let action = NSTextFinder.Action(rawValue: sender.tag)
            if action == .showFindInterface || !isFinding { showFindBar(); return true }
            action == .nextMatch ? findBar.next() : findBar.previous()
            return true
        }
        guard let text = preview.textView else { return false }
        window?.makeFirstResponder(text)
        text.performFindPanelAction(sender)
        return true
    }
    var isFinding: Bool { barHeight.constant > 0 }
    private func showFindBar() {
        if findBar.superview == nil {
            findBar.frame = barPlace.bounds
            findBar.autoresizingMask = [.width, .height]
            barPlace.addSubview(findBar)
            findBar.onClose = { [weak self] in self?.hideFindBar() }
        }
        barHeight.constant = FindBar.height
        layoutSubtreeIfNeeded()
        findBar.begin()
    }
    func endFinding() { if isFinding { hideFindBar() } }
    private func hideFindBar() {
        barHeight.constant = 0
        window?.makeFirstResponder(textView)
    }

    /// Covers the source while a file is previewed. Removed as soon as it isn't needed, since the web engine is heavy.
    private(set) var preview: PreviewView?
    var isPreviewing: Bool { preview != nil }
    let host = PreviewHost()

    /// The source stays loaded underneath, so switching back is quick and keeps its place.
    private func show(preview new: LoadedPreview?, isSameFile: Bool) {
        host.asking = textView.asking
        guard let new else { removePreview(); return }
        let (view, fill) = new.prepare(preview, host, isSameFile)
        if view !== preview {
            removePreview()
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
            preview = view
        }
        fill()
    }
    private func removePreview() {
        preview?.close()
        preview?.removeFromSuperview()
        preview = nil
    }
}
