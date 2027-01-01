import AppKit
import ReaderCore

/// Shows one file: its code, a picture, a message, or a preview on top.
final class CodeView: NSView {
    let textView = CodeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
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

    override init(frame: NSRect) {
        fontSize = Settings.textSize
        super.init(frame: frame)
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
        applyMetrics()
        show(message: "")
    }
    required init?(coder: NSCoder) { fatalError() }

    var onScroll: (() -> Void)?
    @objc private func scrolled() { textView.fit(); gutter.needsDisplay = true; map.needsDisplay = true; marks.update(); onScroll?(); onPlace?() }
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

    /// Where a line should be after the next reload, instead of what is at the top now.
    var nextAnchor: (line: Int32, offset: CGFloat)?

    enum Position {
        case top, firstChange, lastChange, keep, match(line: Int32, text: String), restore(line: Int32)
        /// A heading that a link leads to, by its name.
        case part(String)
    }

    func show(_ doc: Document, position: Position) {
        defer { nextAnchor = nil }
        if let m = doc.message { show(message: m, image: doc.image, document: doc); return }
        show(image: nil)
        let hadFocus = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true && !isFinding
        var anchor: (line: Int32, offset: CGFloat)?, isSameFile = false
        var selection: Sheet.Kept?
        if case .keep = position {
            isSameFile = true
            anchor = (nextAnchor ?? preview?.topLine.map { (Int32($0), 0) } ?? topAnchorLine()).map { (doc.newLine(of: $0.line), $0.offset) }
            selection = sheet.kept(for: doc)
        }
        let before = preview
        show(preview: doc.preview, isSameFile: isSameFile)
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
        gutterWidth.constant = ("8" as NSString).size(withAttributes: [.font: gutter.font]).width * digits + 24
        layoutSubtreeIfNeeded()
        switch position {
        case .top, .part: scroll(toRow: 0, offset: 0)
        case .firstChange, .lastChange:
            var row = hunks.first
            if case .lastChange = position { row = hunks.last }
            scroll(toRow: row ?? 0, offset: row == nil ? 0 : scroll.contentView.bounds.height / 4)
            sheet.jumped = row
        case .match(let line, let query):
            // The file may have been edited since the search, so the line can be gone.
            guard let row = textView.row(ofLine: line) ?? doc.rows.indices.last else { break }
            scroll(toRow: row, offset: scroll.contentView.bounds.height / 4)
            selectRow(row, text: query)
        case .restore(let line):
            if let row = textView.row(ofLine: line) { scroll(toRow: row, offset: 0) }
        case .keep:
            if let anchor, let row = textView.row(ofLine: anchor.line) { scroll(toRow: row, offset: anchor.offset, x: x) }
        }
        if let selection { sheet.restore(selection); textView.selectionChanged() }
        if let preview {
            switch position {
            case .restore(let line), .match(let line, _): _ = preview.show(line: Int(line), isJump: false)
            case .part(let name): _ = preview.show(part: name)
            // From the source to the page. A page that was there already keeps its own place.
            case .keep: if let anchor, preview !== before { _ = preview.show(line: Int(anchor.line), isJump: false) }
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

    /// The first current line on screen, so lines added above it don't move what you are reading.
    private func topAnchorLine() -> (line: Int32, offset: CGFloat)? {
        let visible = scroll.contentView.bounds
        guard visible.minY > 0 else { return nil }
        for i in textView.rowRange(in: visible) where textView.rows[i].isCurrent {
            return (textView.rows[i].line, textView.y(ofRow: i) - visible.minY)
        }
        return nil
    }

    private func scroll(toRow row: Int, offset: CGFloat, x: CGFloat = 0) {
        let clip = scroll.contentView
        let y = row == 0 && offset == 0 ? 0 : textView.y(ofRow: row) - offset
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: x, y: max(0, y)), size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    var topLine: Int32 { preview?.topLine.map(Int32.init) ?? topAnchorLine()?.line ?? 0 }

    /// The selected lines, or the line with the cursor, as they are numbered in the current file.
    /// The earlier version, beside the current one, gives the rows of that one.
    func selectedLines(beside right: [Row]? = nil) -> Sheet.Lines? {
        if let preview { return preview.selectedLines().flatMap { sheet.lines($0.lines) } }
        return sheet.selectedLines(visible: textView.rowsOnScreen, beside: right)
    }

    /// Where the selection is on screen, for placing a popover.
    var selectionPlace: (view: NSView, rect: NSRect) { preview?.selectedLines().map { ($0.view, $0.place) } ?? (textView, selectionRect) }
    var selectionRect: NSRect {
        let s = textView.selectedRange()
        let cursor = NSRect(origin: textView.place(of: s.location), size: NSSize(width: 1, height: textView.lineHeight))
        let r = textView.rects(for: s, within: textView.rowRange(in: textView.visibleRect)).reduce(s.length == 0 ? cursor : .null) { $0.union($1) }
        let visible = r.isNull ? r : r.intersection(textView.visibleRect)
        return visible.isEmpty ? NSRect(x: textView.visibleRect.minX + 40, y: textView.visibleRect.midY, width: 1, height: 1) : visible
    }

    var hunks: [Int] { sheet.hunks }
    /// Goes to the next or previous change. Returns false if there are no more in this file.
    func jumpToChange(forward: Bool) -> Bool {
        let quarter = scroll.contentView.bounds.height / 4, place = textView.row(atY: scroll.contentView.bounds.minY + quarter)
        guard !scroll.isHidden, let target = sheet.nextChange(forward, visible: textView.rowsOnScreen, place: place) else { return false }
        scroll(toRow: target, offset: quarter)
        selectRow(target)
        return true
    }

    private func go(toMark row: Int?, y: CGFloat) {
        if let row { scroll(toRow: row, offset: scroll.contentView.bounds.height / 4); selectRow(row); return }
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

    private func selectRow(_ row: Int, text: String = "") {
        let found = sheet.jump(to: row, words: text), place = NSRange(found.place)
        textView.selectionChanged()
        if found.isWords { textView.scrollRangeToVisible(place) } // They may be far to the right.
        textView.flash(place)
    }
}
