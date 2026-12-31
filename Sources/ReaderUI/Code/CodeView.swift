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
    private(set) var document = Document()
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

    func show(message text: String, image: NSImage? = nil) {
        removePreview()
        show(image: image)
        document = Document()
        textView.show([], CodeText())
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
        if let m = doc.message { show(message: m, image: doc.image); document = doc; return }
        show(image: nil)
        let hadFocus = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true && !isFinding
        var anchor: (line: Int32, offset: CGFloat)?, isSameFile = false
        var selection: (from: Spot, to: Spot, isJump: Bool)?
        if case .keep = position {
            isSameFile = true
            anchor = (nextAnchor ?? preview?.topLine.map { (Int32($0), 0) } ?? topAnchorLine()).map { (doc.newLine(of: $0.line), $0.offset) }
            let s = textView.selectedRange()
            if textView.showsCursorLine, let from = spot(at: s.location, doc), let to = spot(at: NSMaxRange(s), doc) { selection = (from, to, selectedRow != nil) }
        }
        let before = preview
        show(preview: doc.preview, isSameFile: isSameFile)
        let x = scroll.contentView.bounds.minX
        document = doc
        message.isHidden = !doc.rows.isEmpty || preview != nil
        message.stringValue = message.isHidden ? "" : "This file is empty."
        // Under a preview the source is hidden, or the keyboard and VoiceOver would still reach it.
        scroll.isHidden = doc.rows.isEmpty || preview != nil
        gutter.isHidden = scroll.isHidden
        gutter.show(doc)
        selectedRow = nil
        textView.isProse = doc.isProse
        textView.guides = doc.isProse ? 0 : doc.indentation?.width ?? 0
        textView.show(doc.rows, doc.text)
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
            let all = hunks
            var row = all.first
            if case .lastChange = position { row = all.last }
            scroll(toRow: row ?? 0, offset: row == nil ? 0 : scroll.contentView.bounds.height / 4)
            selectedRow = row // Next Change goes on from here.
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
        if let selection, let from = index(of: selection.from), let to = index(of: selection.to) {
            textView.setSelectedRange(NSRange(location: min(from, to), length: abs(to - from)))
            if selection.isJump { selectedRow = textView.row(at: from) }
        }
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

    /// A place in the text that can be found again after an edit.
    private struct Spot { let kind: Row.Kind, line: Int32, column: Int }
    private func spot(at index: Int, _ new: Document) -> Spot? {
        guard !textView.rows.isEmpty else { return nil }
        let i = textView.row(at: index), row = textView.rows[i]
        return row.kind == .filler || row.kind == .gap ? nil : Spot(kind: row.isCurrent ? .same : .removed, line: row.isCurrent ? new.newLine(of: row.line) : row.line, column: index - textView.characters(ofRow: i).location)
    }
    private func index(of s: Spot) -> Int? {
        guard let i = s.kind == .same ? textView.row(ofLine: s.line) : textView.rows.firstIndex(where: { $0.kind == .removed && $0.line == s.line }) else { return nil }
        let r = textView.characters(ofRow: i)
        return r.location + min(s.column, r.length)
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
    /// The earlier version, beside the current one, gives the rows of that one: both have equally many.
    func selectedLines(beside right: [Row]? = nil) -> (first: Int, last: Int, code: String, removed: Bool)? {
        let rows = textView.rows, range = textView.selectedRange()
        guard !rows.isEmpty, document.message == nil else { return nil }
        if let preview {
            guard let lines = preview.selectedLines()?.lines, let a = textView.row(ofLine: Int32(lines.lowerBound)) else { return nil }
            let shown = rows[a...].prefix { !$0.isCurrent || $0.line <= lines.upperBound }.indices.filter { rows[$0].isCurrent }
            return (lines.lowerBound + 1, lines.lowerBound + max(1, shown.count), shown.map { textView.substring(textView.characters(ofRow: $0)) }.joined(separator: "\n"), false)
        }
        // Without a cursor, what counts is the first line on screen.
        let visible = textView.rowRange(in: scroll.contentView.bounds)
        let a = textView.showsCursorLine ? textView.row(at: range.location) : visible.first { rows[$0].isCurrent } ?? visible.lowerBound
        // Dragging to the start of the next line doesn't include that line.
        let b = range.length == 0 ? a : textView.row(at: NSMaxRange(range) - 1)
        func code(_ some: [Int]) -> String { some.map { textView.substring(textView.characters(ofRow: $0)) }.joined(separator: "\n") }
        if let other = right {
            guard other.count == rows.count else { return nil }
            let some = (a...b).filter { rows[$0].kind != .filler && rows[$0].kind != .gap }
            if let first = some.first, let last = some.last, some.allSatisfy({ rows[$0].kind == .same }) { return (Int(other[first].line) + 1, Int(other[last].line) + 1, code(some), false) }
            let near = other[...a].last { $0.isCurrent }.map { Int($0.line) + 1 } ?? 1
            return some.isEmpty ? nil : (near, near, code(some), true)
        }
        let current = (a...b).filter { rows[$0].isCurrent }
        if let first = current.first, let last = current.last { return (Int(rows[first].line) + 1, Int(rows[last].line) + 1, code((a...b).filter { rows[$0].isCurrent || rows[$0].kind == .gap }), false) }
        let removed = (a...b).filter { rows[$0].kind == .removed }
        if removed.isEmpty { return nil } // Only a row in place of hidden lines.
        let near = rows[..<a].last { $0.isCurrent }.map { Int($0.line) + 1 } ?? 1
        return (near, near, code(removed), true)
    }

    /// The changed row at the cursor, or the one that was jumped to last.
    var changeAtCursor: Row? {
        guard let i = textView.showsCursorLine ? textView.row(at: textView.selectedRange().location) : selectedRow, textView.rows.indices.contains(i) else { return nil }
        let row = textView.rows[i]
        // Beside the earlier version, an empty row stands for the removed line next to it.
        if row.kind == .filler { return document.oldRows.indices.contains(i) && document.oldRows[i].kind == .removed ? document.oldRows[i] : nil }
        return row.isChange ? row : nil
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

    /// First row of each block of changed lines.
    var hunks: [Int] {
        let all = document.marks
        return all.indices.filter { $0 == 0 || all[$0 - 1].rows.upperBound < all[$0].rows.lowerBound }.map { all[$0].rows.lowerBound }
    }

    /// Goes to the next or previous change. Returns false if there are no more in this file.
    func jumpToChange(forward: Bool) -> Bool {
        if scroll.isHidden { return false }
        let all = hunks, quarter = scroll.contentView.bounds.height / 4
        // After scrolling away by hand, continue from what is on screen instead of the last jump.
        let caret = selectedRow.flatMap { textView.rowRange(in: scroll.contentView.bounds).contains($0) ? $0 : nil }
        let here = caret ?? textView.row(atY: scroll.contentView.bounds.minY + quarter)
        guard let target = forward ? all.first(where: { $0 > here }) : all.last(where: { $0 < here }) else { return false }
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

    private var selectedRow: Int?
    private func selectRow(_ row: Int, text: String? = nil) {
        selectedRow = row
        let line = textView.characters(ofRow: row)
        if let text {
            let found = (textView.substring(line) as NSString).range(of: text, options: text.contains { $0.isUppercase } ? [] : .caseInsensitive)
            if found.location != NSNotFound {
                let place = NSRange(location: line.location + found.location, length: found.length)
                textView.setSelectedRange(place)
                textView.scrollRangeToVisible(place) // The match may be far to the right.
                textView.flash(place)
                return
            }
        }
        textView.setSelectedRange(NSRange(location: line.location, length: 0))
        textView.flash(line)
    }
}
