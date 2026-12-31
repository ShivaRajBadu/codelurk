import AppKit
import PDFKit
import ReaderCore

final class CodeTextView: NSTextView {
    var rows: [Row] = []
    var lineHeight: CGFloat = 18

    /// Every line has the same height and never wraps, so row positions are plain arithmetic.
    func rowRange(in rect: NSRect) -> Range<Int> {
        let top = Int(max(0, (rect.minY - textContainerOrigin.y) / lineHeight))
        let bottom = Int(max(0, ((rect.maxY - textContainerOrigin.y) / lineHeight).rounded(.up)))
        return min(top, rows.count)..<max(min(top, rows.count), min(bottom, rows.count))
    }
    /// ⌘-click asks for a definition, ⇧⌘-click for uses.
    var onNameClick: ((_ name: String, _ uses: Bool) -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let name = name(at: characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))) {
            onNameClick?(name, event.modifierFlags.contains(.shift))
        } else { super.mouseDown(with: event) }
    }

    /// The identifier around a character position.
    func name(at index: Int) -> String? {
        let s = string as NSString
        func isWord(_ i: Int) -> Bool {
            let c = s.character(at: i)
            return (c | 32) &- 97 < 26 || c &- 48 < 10 || c == 95 || c == 36 || c > 127
        }
        var a = min(index, s.length), b = a
        while a > 0, isWord(a - 1) { a -= 1 }
        while b < s.length, isWord(b) { b += 1 }
        guard b > a, b - a <= 200, s.character(at: a) &- 48 >= 10 else { return nil }
        return s.substring(with: NSRange(location: a, length: b - a))
    }

    func y(ofRow row: Int) -> CGFloat { textContainerOrigin.y + CGFloat(row) * lineHeight }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        for i in rowRange(in: rect) where rows[i].kind != .same {
            (rows[i].kind == .added ? Theme.addedRow : rows[i].kind == .removed ? Theme.removedRow : Theme.fillerRow).setFill()
            NSRect(x: rect.minX, y: y(ofRow: i), width: rect.width, height: lineHeight).fill(using: .sourceOver)
        }
    }
}

final class GutterView: NSView {
    /// Beside the current version, old lines show their own numbers.
    var numbersRemoved = false
    weak var textView: CodeTextView?
    var font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    override var isFlipped: Bool { true }

    override func draw(_ dirty: NSRect) {
        Theme.background.setFill()
        bounds.fill()
        guard let textView, let clip = textView.enclosingScrollView?.contentView else { return }
        let clipFrame = convert(clip.bounds, from: clip)
        NSBezierPath(rect: NSRect(x: 0, y: clipFrame.minY, width: bounds.width, height: clipFrame.height)).addClip()
        for i in textView.rowRange(in: clip.bounds) {
            let row = textView.rows[i]
            let y = convert(NSPoint(x: 0, y: textView.y(ofRow: i)), from: textView).y
            if row.kind == .filler { continue }
            var color = Theme.lineNumber
            if row.kind != .same {
                color = row.kind == .added ? Theme.added : Theme.removed
                color.setFill()
                NSRect(x: bounds.width - 4, y: y, width: 3, height: textView.lineHeight).fill()
            }
            let label = (row.kind == .removed && !numbersRemoved ? "−" : String(row.line + 1)) as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: bounds.width - 12 - size.width, y: y + (textView.lineHeight - size.height) / 2), withAttributes: attributes)
        }
    }
}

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
    private(set) var document = Document()

    override init(frame: NSRect) {
        let saved = UserDefaults.standard.double(forKey: "fontSize")
        fontSize = saved >= 9 && saved <= 32 ? saved : 13
        // TextKit 1: exact line positions, and lower memory for plain fixed-height text.
        let storage = NSTextStorage(), layout = NSLayoutManager()
        let unlimited = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        let container = NSTextContainer(size: unlimited)
        container.widthTracksTextView = false
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        textView = CodeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: container)
        super.init(frame: frame)

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.usesFontPanel = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.maxSize = unlimited
        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.backgroundColor = Theme.background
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
        for v in [gutter, scroll, message, imageView] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        messageCenter = message.centerYAnchor.constraint(equalTo: centerYAnchor)
        messageBottom = message.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16)
        gutterWidth = gutter.widthAnchor.constraint(equalToConstant: 44)
        NSLayoutConstraint.activate([
            gutter.leadingAnchor.constraint(equalTo: leadingAnchor), gutter.topAnchor.constraint(equalTo: topAnchor), gutter.bottomAnchor.constraint(equalTo: bottomAnchor), gutterWidth,
            scroll.leadingAnchor.constraint(equalTo: gutter.trailingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            message.centerXAnchor.constraint(equalTo: centerXAnchor), messageCenter,
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 20), imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20), imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            imageView.bottomAnchor.constraint(equalTo: message.topAnchor, constant: -12),
            message.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -60),
        ])
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: name, object: scroll.contentView)
        }
        applyMetrics()
        show(message: "")
    }
    required init?(coder: NSCoder) { fatalError() }

    var onScroll: (() -> Void)?
    @objc private func scrolled() { gutter.needsDisplay = true; onScroll?() }

    /// Moves to the same height as another view, for reading two versions side by side.
    func match(scrollOf other: CodeView) {
        let clip = scroll.contentView, y = other.scroll.contentView.bounds.minY
        guard abs(clip.bounds.minY - y) > 0.5 else { return }
        if textView.frame.height < y + clip.bounds.height {
            textView.layoutManager?.ensureLayout(forBoundingRect: NSRect(x: 0, y: 0, width: 10, height: y + clip.bounds.height * 2), in: textView.textContainer!)
            textView.sizeToFit()
        }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
    }

    private var font: NSFont { .monospacedSystemFont(ofSize: fontSize, weight: .regular) }

    var attributes: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = textView.lineHeight
        p.maximumLineHeight = textView.lineHeight
        p.lineBreakMode = .byClipping
        p.tabStops = []
        p.defaultTabInterval = (" " as NSString).size(withAttributes: [.font: font]).width * 4
        return [.font: font, .foregroundColor: Theme.text, .paragraphStyle: p, .baselineOffset: (fontSize * 0.15).rounded()]
    }

    private func applyMetrics() {
        textView.lineHeight = (fontSize * 1.5).rounded()
        gutter.font = .monospacedDigitSystemFont(ofSize: max(9, fontSize - 2), weight: .regular)
    }

    func setFontSize(_ size: CGFloat) {
        fontSize = min(32, max(9, size))
        UserDefaults.standard.set(Double(fontSize), forKey: "fontSize")
        applyMetrics()
    }

    private func show(image: NSImage?) {
        imageView.image = image
        imageView.isHidden = image == nil
        messageCenter.isActive = image == nil
        messageBottom.isActive = image != nil
    }

    func show(message text: String, image: NSImage? = nil) {
        show(preview: nil, keepPosition: false)
        show(image: image)
        document = Document()
        textView.rows = []
        textView.textStorage?.setAttributedString(NSAttributedString())
        message.stringValue = text
        message.isHidden = false
        scroll.isHidden = true
        gutter.isHidden = true
    }

    enum Position { case top, firstChange, keep, match(line: Int32, text: String), restore(line: Int32) }

    func show(_ doc: Document, position: Position) {
        if let m = doc.message { show(message: m, image: doc.image); document = doc; return }
        show(image: nil)
        if case .keep = position { show(preview: doc.preview, keepPosition: true) } else { show(preview: doc.preview, keepPosition: false) }
        var anchor: (line: Int32, offset: CGFloat)?
        if case .keep = position { anchor = topAnchorLine() }
        let x = scroll.contentView.bounds.minX
        document = doc
        message.isHidden = !doc.rows.isEmpty
        message.stringValue = "This file is empty."
        scroll.isHidden = doc.rows.isEmpty
        gutter.isHidden = doc.rows.isEmpty
        textView.rows = doc.rows
        selectedRow = nil
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.textStorage?.setAttributedString(doc.text)
        let digits = CGFloat(max(3, String(doc.rows.count).count))
        gutterWidth.constant = ("8" as NSString).size(withAttributes: [.font: gutter.font]).width * digits + 24
        layoutSubtreeIfNeeded()
        switch position {
        case .top: scroll(toRow: 0, offset: 0)
        case .firstChange: scroll(toRow: hunks.first ?? 0, offset: hunks.isEmpty ? 0 : scroll.contentView.bounds.height / 4)
        case .match(let line, let query):
            // The file may have been edited since the search, so the line can be gone.
            guard let row = doc.rows.firstIndex(where: { $0.isCurrent && $0.line >= line }) ?? doc.rows.indices.last else { break }
            scroll(toRow: row, offset: scroll.contentView.bounds.height / 4)
            selectRow(row, text: query)
        case .restore(let line):
            if let row = doc.rows.firstIndex(where: { $0.isCurrent && $0.line >= line }) { scroll(toRow: row, offset: 0) }
        case .keep:
            if let anchor, let row = doc.rows.firstIndex(where: { $0.isCurrent && $0.line >= anchor.line }) { scroll(toRow: row, offset: anchor.offset, x: x) }
        }
        textView.needsDisplay = true
        gutter.needsDisplay = true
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
        // Layout is lazy; make sure the text view is tall enough to reach the target.
        textView.layoutManager?.ensureLayout(forBoundingRect: NSRect(x: 0, y: 0, width: 10, height: max(0, y) + clip.bounds.height * 2), in: textView.textContainer!)
        textView.sizeToFit()
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: x, y: max(0, y)), size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    var topLine: Int32 { topAnchorLine()?.line ?? 0 }

    /// The selected lines, or the line with the cursor, as they are numbered in the current file.
    func selectedLines() -> (first: Int, last: Int, code: String, removed: Bool)? {
        let rows = textView.rows, s = textView.string as NSString, range = textView.selectedRange()
        guard !rows.isEmpty, document.message == nil else { return nil }
        func row(at index: Int) -> Int {
            var n = 0, i = 0
            while i < min(index, s.length) { if s.character(at: i) == 10 { n += 1 }; i += 1 }
            return min(n, rows.count - 1)
        }
        let a = row(at: range.location)
        var b = row(at: NSMaxRange(range))
        // Dragging to the start of the next line doesn't include that line.
        if b > a, NSMaxRange(range) <= s.length, s.character(at: NSMaxRange(range) - 1) == 10 { b -= 1 }
        let lines = s.components(separatedBy: "\n")
        let current = (a...b).filter { rows[$0].isCurrent }
        if let first = current.first, let last = current.last {
            return (Int(rows[first].line) + 1, Int(rows[last].line) + 1, current.map { lines[$0] }.joined(separator: "\n"), false)
        }
        let near = rows[..<a].last { $0.isCurrent }.map { Int($0.line) + 1 } ?? 1
        return (near, near, (a...b).map { lines[$0] }.joined(separator: "\n"), true)
    }

    /// Where the selection is on screen, for placing a popover.
    var selectionRect: NSRect {
        guard let lm = textView.layoutManager, let tc = textView.textContainer else { return textView.visibleRect }
        var r = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: textView.selectedRange(), actualCharacterRange: nil), in: tc)
        r.origin.x += textView.textContainerOrigin.x
        r.origin.y += textView.textContainerOrigin.y
        r.size.width = max(r.width, 1)
        let visible = r.intersection(textView.visibleRect)
        return visible.isEmpty ? NSRect(x: textView.visibleRect.minX + 40, y: textView.visibleRect.midY, width: 1, height: 1) : visible
    }

    /// First row of each block of changed lines.
    var hunks: [Int] {
        let rows = textView.rows
        return rows.indices.filter { rows[$0].kind != .same && ($0 == 0 || rows[$0 - 1].kind == .same) }
    }

    func jumpToChange(forward: Bool) {
        let all = hunks
        guard !all.isEmpty else { NSSound.beep(); return }
        let quarter = scroll.contentView.bounds.height / 4
        let current = (scroll.contentView.bounds.minY + quarter - textView.textContainerOrigin.y) / textView.lineHeight
        // After scrolling away by hand, continue from what is on screen instead of the last jump.
        let caret = selectedRow.flatMap { textView.rowRange(in: scroll.contentView.bounds).contains($0) ? $0 : nil }
        let here = caret.map(CGFloat.init) ?? current
        let target = forward ? all.first { CGFloat($0) > here + 0.5 } ?? all[0] : all.last { CGFloat($0) < here - 0.5 } ?? all[all.count - 1]
        scroll(toRow: target, offset: quarter)
        selectRow(target)
    }

    /// The text the user is looking at.
    var activeText: NSTextView { formattedView.map { $0.isHidden ? textView : $0.textView } ?? textView }
    var isPreviewing: Bool { formattedView?.isHidden == false || otherPreview != nil }
    /// Web page, PDF or table. Kept only while it is on screen, since the web engine is heavy.
    private(set) var otherPreview: NSView?
    /// The opened folder, which previews may read from.
    var root = ""
    var onLink: ((URL) -> Void)?
    private(set) var formattedView: FormattedView?

    /// Covers the source, which stays loaded underneath so switching back keeps its place.
    private func show(preview: Preview?, keepPosition: Bool) {
        var formatted: NSAttributedString?
        switch preview {
        case .text(let s): formatted = s; removeOtherPreview()
        case nil: removeOtherPreview()
        case .web(let path): other(WebPreview.self, reuse: { $0.root == self.root }, make: { WebPreview(root: self.root) }) { $0.onLink = { [weak self] in self?.onLink?($0) }; $0.show(path, svg: false) }
        case .svg(let path): other(WebPreview.self, reuse: { $0.root == self.root }, make: { WebPreview(root: self.root) }) { $0.show(path, svg: true) }
        case .table(let t): other(TablePreview.self, reuse: { _ in keepPosition }, make: { TablePreview() }) { $0.show(t) }
        case .pdf(let data):
            other(PDFView.self, reuse: { _ in keepPosition }, make: { let v = PDFView(); v.autoScales = true; v.displaysPageBreaks = true; v.setAccessibilityLabel("PDF"); return v }) { v in
                let page = v.document.flatMap { d in v.currentPage.map { d.index(for: $0) } }
                v.document = PDFDocument(data: data)
                v.layoutDocumentView()
                if let p = v.document?.page(at: page ?? 0) ?? v.document?.page(at: 0) {
                    v.go(to: PDFDestination(page: p, at: NSPoint(x: 0, y: p.bounds(for: v.displayBox).maxY)))
                }
            }
        }
        guard let formatted else { formattedView?.isHidden = true; return }
        let v = formattedView ?? {
            let v = FormattedView(frame: bounds)
            v.autoresizingMask = [.width, .height]
            v.onLink = { [weak self] in self?.onLink?($0) }
            addSubview(v)
            formattedView = v
            return v
        }()
        let wasHidden = v.isHidden
        v.isHidden = false
        v.frame = bounds
        v.show(formatted, keepPosition: keepPosition && !wasHidden)
    }

    private func other<V: NSView>(_ type: V.Type, reuse: (V) -> Bool, make: () -> V, update: (V) -> Void) {
        if let v = otherPreview as? V, reuse(v) { update(v); return }
        removeOtherPreview()
        let v = make()
        v.frame = bounds
        v.autoresizingMask = [.width, .height]
        addSubview(v)
        otherPreview = v
        update(v)
    }
    private func removeOtherPreview() {
        (otherPreview as? WebPreview)?.close()
        otherPreview?.removeFromSuperview()
        otherPreview = nil
    }
    /// Loads a web page again after a file it may use has changed.
    func refreshWebPreview() { if let v = otherPreview as? WebPreview { v.show(v.path, svg: (v.path as NSString).pathExtension.lowercased() == "svg") } }

    private var selectedRow: Int?
    private func selectRow(_ row: Int, text: String? = nil) {
        selectedRow = row
        let s = textView.string as NSString
        var start = 0
        for _ in 0..<row { start = NSMaxRange(s.lineRange(for: NSRange(location: start, length: 0))) }
        let line = s.lineRange(for: NSRange(location: min(start, s.length), length: 0))
        if let text {
            let found = s.range(of: text, options: text.contains { $0.isUppercase } ? [] : .caseInsensitive, range: line)
            if found.location != NSNotFound {
                textView.setSelectedRange(found)
                textView.scrollRangeToVisible(found) // The match may be far to the right.
                textView.showFindIndicator(for: found)
                return
            }
        }
        textView.setSelectedRange(NSRange(location: line.location, length: 0))
        textView.showFindIndicator(for: line)
    }
}
