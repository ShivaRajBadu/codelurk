import AppKit
import ReaderCore

/// The code itself. It is made of rows: lines of the file, and lines that were removed from it.
///
/// AppKit's own text view works out the place of every character before it shows the first one, which takes seconds for
/// a long file. Here all lines have the same height, so places are plain arithmetic, and only rows on screen are looked at.
/// Selecting, finding and accessibility are in files of their own.
final class CodeTextView: NSView {
    /// What is shown, where the cursor is, and everything else that doesn't depend on how wide letters are.
    let sheet: Sheet
    var rows: [Row] { sheet.rows }
    var text: CodeText { sheet.text }
    /// Space around the text.
    static let margin = NSSize(width: 11, height: 8)

    init(_ sheet: Sheet) {
        self.sheet = sheet
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    // Used in CodeTextView+Selecting
    var head: Int { sheet.head }
    /// For saying something about what is selected.
    weak var asking: Asking?
    /// The pointer is over a row, or has left.
    var onPoint: ((Int?) -> Void)?
    /// Something is being selected with the mouse.
    var isPicking = false
    /// The cursor is somewhere else.
    var onMove: (() -> Void)? { didSet { sheet.onMove = onMove } }
    var showsCursorLine: Bool { get { sheet.showsCursorLine } set { sheet.showsCursorLine = newValue } }
    /// A row that stands for hidden lines was clicked.
    var onGap: ((Int) -> Void)?
    var dragTimer: Timer?, lastDrag: NSEvent?
    /// Where moving up and down tries to stay.
    var goalX: CGFloat?
    /// Takes text for the clipboard.
    var onCopy: ((String) -> Void)?
    /// ⌘-click asks for a definition, ⇧⌘-click for uses.
    var onNameClick: ((_ name: String, _ uses: Bool) -> Void)?

    func show(_ document: Document) {
        // Nobody may ask for places before all of the new text has one.
        sheet.onMove = nil
        defer { sheet.onMove = onMove; onMove?() }
        sheet.show(document)
        link = nil
        goalX = nil
        layOut()
        window?.invalidateCursorRects(for: self) // The notes on hidden characters belong to the text before.
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    // MARK: Size

    private(set) var font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private(set) var lineHeight: CGFloat = 20
    /// From the top of a row to the line the letters stand on.
    private var baseline: CGFloat = 15
    /// The width of one character.
    private(set) var column: CGFloat = 8
    /// The widest row. Characters outside the font are only measured once they are drawn, so this can grow.
    private var widest: CGFloat = 0

    func setFont(_ font: NSFont) {
        keepingPlace {
            self.font = font
            lineHeight = (font.pointSize * 1.5).rounded()
            baseline = ((lineHeight - font.ascender + font.descender) / 2 + font.ascender).rounded()
            column = ("0" as NSString).size(withAttributes: [.font: font]).width
            styles = nil
            layOut()
        }
    }

    private var room: NSSize { enclosingScrollView?.contentView.bounds.size ?? .zero }
    /// Makes the view as large as the text, and never smaller than the part of the window it fills.
    private func resize() {
        let width = sheet.width == nil ? (widest + 2 * Self.margin.width).rounded(.up) : 0
        let size = NSSize(width: max(room.width, width), height: max(room.height, y(ofRow: rows.count) + Self.margin.height))
        if frame.size != size { setFrameSize(size) }
        needsDisplay = true
    }
    /// The room for the text has changed.
    func fit() { if wraps, room.width != wrappedAt { keepingPlace(layOut) } else { resize() } }

    // MARK: Wrapping

    /// Whether rows that are too wide continue on further lines.
    var wraps = false { didSet { if wraps != oldValue { keepingPlace(layOut) } } }
    /// The view beside this one, with the earlier version. Rows of both stay level.
    weak var partner: CodeTextView? { didSet { sheet.partner = partner?.sheet } }
    private var wrappedAt: CGFloat = 0

    /// Works out where rows go. Nothing on screen moves before `resize`.
    private func layOut() {
        lines.removeAll(keepingCapacity: true)
        widest = Self.points(text.widest, column)
        wrappedAt = room.width
        sheet.layOut(wraps && wrappedAt > 0 ? max(20, Int((wrappedAt - 2 * Self.margin.width) / column)) * LineWrap.unit : nil)
        if let partner, sheet.movesPartner { partner.keepingPlace { partner.sheet.followPartner(); partner.resize() } }
        resize()
    }
    private static func points(_ width: some BinaryInteger, _ column: CGFloat) -> CGFloat { CGFloat(width) / CGFloat(LineWrap.unit) * column }

    /// Changes where rows go, while the one at the top of the window stays there.
    private func keepingPlace(_ change: () -> Void) {
        let top = visibleRect.minY
        if rows.isEmpty || top <= Self.margin.height { change(); return }
        let row = row(atY: top), part = (top - y(ofRow: row)) / height(ofRow: row)
        change()
        scroll(NSPoint(x: sheet.width == nil ? visibleRect.minX : 0, y: y(ofRow: row) + part * height(ofRow: row)))
    }

    // MARK: Rows

    func y(ofRow row: Int) -> CGFloat { Self.margin.height + CGFloat(sheet.line(ofRow: row)) * lineHeight }
    var textHeight: CGFloat { rows.isEmpty ? 0 : y(ofRow: rows.count) + Self.margin.height }
    func height(ofRow row: Int) -> CGFloat { y(ofRow: row + 1) - y(ofRow: row) }
    /// The row at a height, or the nearest one.
    func row(atY y: CGFloat) -> Int { sheet.row(atLine: Int(max(0, (y - Self.margin.height) / lineHeight))) }
    func rowRange(in rect: NSRect) -> Range<Int> {
        if rect.maxY <= Self.margin.height { return 0..<0 }
        if rect.minY >= y(ofRow: rows.count) { return rows.count..<rows.count }
        return row(atY: rect.minY)..<row(atY: rect.maxY - 0.01) + 1
    }
    /// What the window shows now.
    var screen: Sheet.Screen {
        let r = enclosingScrollView?.contentView.bounds ?? visibleRect
        return Sheet.Screen(top: Double((r.minY - Self.margin.height) / lineHeight), height: Double(r.height / lineHeight))
    }
    var rowsOnScreen: Range<Int> { sheet.rows(on: screen) }

    func row(at index: Int) -> Int { sheet.row(at: index) }
    func row(ofLine line: Int32) -> Int? { sheet.row(ofLine: line) }
    /// The characters of a row, without its line ending.
    func characters(ofRow row: Int) -> NSRange { NSRange(sheet.characters(ofRow: row)) }
    func substring(_ range: NSRange) -> String { sheet.string(Range(range)!) }

    // MARK: Lines

    /// Lines ready to be drawn, by where they start. Kept while they are likely to be needed again.
    private var lines: [Int: CTLine] = [:]
    private typealias Style = [NSAttributedString.Key: Any]
    /// How plain code looks, and the colour of each kind of token, for the present look of the window.
    private var styles: (plain: Style, tokens: [TokenKind: CGColor], hidden: CGColor, brackets: [CGColor])?

    private func line(_ piece: Sheet.Piece) -> CTLine {
        if let line = lines[piece.start] { return line }
        if lines.count > 500 { lines.removeAll(keepingCapacity: true) }
        let styles = self.styles ?? makeStyles()
        self.styles = styles
        let text = text, s = NSMutableAttributedString(string: String(decoding: text.shown[piece.start..<piece.end], as: UTF16.self), attributes: styles.plain)
        var i = sheet.firstToken(endingAfter: piece.start)
        while i < text.tokens.count, Int(text.tokens[i].start) < piece.end {
            let t = text.tokens[i], from = max(piece.start, Int(t.start)), to = min(piece.end, Int(t.start + t.length))
            if let color = styles.tokens[t.kind] { s.addAttribute(Self.color, value: color, range: NSRange(location: from - piece.start, length: to - from)) }
            i += 1
        }
        for (place, depth) in sheet.brackets(from: piece.start, to: piece.end) { s.addAttribute(Self.color, value: styles.brackets[depth % styles.brackets.count], range: NSRange(location: place - piece.start, length: 1)) }
        for h in Sheet.part(of: text.hidden, inside: piece.start..<piece.end) {
            let from = max(piece.start, h.lowerBound), to = min(piece.end, h.upperBound)
            s.addAttribute(Self.color, value: styles.hidden, range: NSRange(location: from - piece.start, length: to - from))
        }
        let line = CTLineCreateWithAttributedString(s)
        lines[piece.start] = line
        return line
    }
    private static let color = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

    private func makeStyles() -> (plain: Style, tokens: [TokenKind: CGColor], hidden: CGColor, brackets: [CGColor]) {
        let p = NSMutableParagraphStyle()
        p.tabStops = []
        p.defaultTabInterval = column * CGFloat(LineWrap.tab / LineWrap.unit)
        p.baseWritingDirection = .leftToRight // Code starts on the left, whatever its comments are written in.
        var plain: Style = [:], tokens: [TokenKind: CGColor] = [:], hidden = Theme.hidden.cgColor, brackets: [CGColor] = []
        effectiveAppearance.performAsCurrentDrawingAppearance {
            plain = [.font: font, .paragraphStyle: p, .ligature: 0, Self.color: Theme.text.cgColor]
            for kind in TokenKind.allCases { tokens[kind] = Theme.color(kind).cgColor }
            hidden = Theme.hidden.cgColor
            brackets = Theme.brackets.map(\.cgColor)
        }
        return (plain, tokens, hidden, brackets)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        styles = nil
        lines.removeAll()
        needsDisplay = true
    }

    // MARK: Places

    /// The place in the text nearest to a point.
    func index(at point: NSPoint) -> Int {
        if rows.isEmpty || point.y < Self.margin.height { return 0 }
        if point.y >= y(ofRow: rows.count) { return text.units.count }
        let row = row(atY: point.y), all = sheet.pieces(ofRow: row), k = min(all.count - 1, Int((point.y - y(ofRow: row)) / lineHeight)), p = all[k]
        let i = CTLineGetStringIndexForPosition(line(p), CGPoint(x: point.x - left(of: p), y: 0))
        // The place behind the last character of a wrapped line belongs to the next line.
        return p.start + max(0, i) < p.end || k == all.count - 1 ? min(p.start + max(0, i), p.end) : sheet.character(from: p.end, false)
    }
    private func left(of piece: Sheet.Piece) -> CGFloat { Self.margin.width + Self.points(piece.indent, column) }
    /// Where a place is: the left edge and the top of its line.
    func place(of index: Int) -> NSPoint {
        guard !rows.isEmpty else { return NSPoint(x: Self.margin.width, y: Self.margin.height) }
        let row = row(at: index), all = sheet.pieces(ofRow: row), k = all.lastIndex { $0.start <= index } ?? 0
        return NSPoint(x: spans(of: all[k], from: all[k].start, to: index).last?.upperBound ?? left(of: all[k]), y: y(ofRow: row) + CGFloat(k) * lineHeight)
    }

    /// The parts of a line that some of its characters cover, from left to right. There can be several when a line has text
    /// that runs in the other direction.
    private func spans(of piece: Sheet.Piece, from a: Int, to b: Int) -> [ClosedRange<CGFloat>] {
        let line = line(piece), a = a - piece.start, b = b - piece.start, origin = left(of: piece)
        var out: [ClosedRange<CGFloat>] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let r = CTRunGetStringRange(run), start = r.location, end = r.location + r.length, from = max(a, start), to = min(b, end)
            if from >= to { continue }
            var first = CGPoint.zero
            CTRunGetPositions(run, CFRange(location: 0, length: 1), &first)
            let left = first.x, right = left + CGFloat(CTRunGetTypographicBounds(run, CFRange(), nil, nil, nil))
            let isBackward = CTRunGetStatus(run).contains(.rightToLeft)
            func edge(_ i: Int) -> CGFloat {
                var i = i
                // Inside a character made of several parts there is no place, and CoreText answers with 0.
                while i > start, i < end { let x = CTLineGetOffsetForStringIndex(line, i, nil); if x > left, x < right { return x }; i -= 1 }
                return (i == start) != isBackward ? left : right
            }
            let x1 = edge(from) + origin, x2 = edge(to) + origin
            let span = min(x1, x2)...max(x1, x2)
            if let last = out.last, span.lowerBound - last.upperBound < 0.5, span.lowerBound >= last.lowerBound { out[out.count - 1] = last.lowerBound...max(last.upperBound, span.upperBound) } else { out.append(span) }
        }
        return out
    }

    /// Where characters are. With `toEdge`, a selected line ending reaches to the right edge, as in other apps.
    func rects(for range: NSRange, within visible: Range<Int>? = nil, toEdge: Bool = false) -> [NSRect] {
        guard !rows.isEmpty, range.length > 0 else { return [] }
        var out: [NSRect] = []
        let all = row(at: range.location)...row(at: NSMaxRange(range) - 1)
        for row in visible.map({ all.clamped(to: $0.lowerBound...max($0.lowerBound, $0.upperBound - 1)) }) ?? all {
            let c = characters(ofRow: row)
            for (k, p) in sheet.pieces(ofRow: row).enumerated() where NSMaxRange(range) > p.start && range.location <= p.end {
                var parts = spans(of: p, from: max(p.start, range.location), to: min(p.end, NSMaxRange(range)))
                if toEdge, p.end == NSMaxRange(c), NSMaxRange(range) > p.end {
                    let from = parts.last?.upperBound ?? left(of: p)
                    parts.append(from...max(from, bounds.maxX))
                }
                out += parts.map { NSRect(x: $0.lowerBound, y: y(ofRow: row) + CGFloat(k) * lineHeight, width: $0.upperBound - $0.lowerBound, height: lineHeight) }
            }
        }
        return out
    }

    /// Scrolls only as far as needed. If it has to, it leaves some rows above and below.
    func scrollRangeToVisible(_ range: NSRange, margin: CGFloat = 0) {
        guard !rows.isEmpty else { return }
        let start = place(of: range.location), end = place(of: NSMaxRange(range)), right = max(start.x, end.y == start.y ? end.x : start.x) + 40
        // What fits next to the left edge is shown with it, so jumping around doesn't leave the view shifted sideways.
        let left = right < visibleRect.width ? 0 : min(start.x, end.y == start.y ? end.x : start.x) - 40
        let place = NSRect(x: left, y: start.y, width: right - left, height: lineHeight)
        scrollToVisible(visibleRect.minY <= place.minY && place.maxY <= visibleRect.maxY ? place : place.insetBy(dx: 0, dy: -margin))
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        Theme.background.setFill()
        dirty.fill()
        let visible = rowRange(in: dirty)
        if visible.isEmpty { return }
        let first = characters(ofRow: visible.lowerBound).location, all = first..<NSMaxRange(characters(ofRow: visible.upperBound - 1))
        for i in visible where rows[i].kind != .same {
            (rows[i].kind == .added ? Theme.addedRow : rows[i].kind == .removed ? Theme.removedRow : Theme.fillerRow).setFill()
            NSRect(x: dirty.minX, y: y(ofRow: i), width: dirty.width, height: height(ofRow: i)).fill(using: .sourceOver)
        }
        for word in Sheet.part(of: text.words, inside: all) {
            (rows[row(at: word.lowerBound)].kind == .removed ? Theme.removedWord : Theme.addedWord).setFill()
            for r in rects(for: NSRange(word), within: visible) { r.fill() }
        }
        Theme.hiddenBack.setFill()
        for h in Sheet.part(of: text.hidden, inside: all) { for r in rects(for: NSRange(h), within: visible) { r.fill(using: .sourceOver) } }
        Theme.match.setFill()
        for match in Sheet.part(of: sheet.matches, inside: all) { for r in rects(for: NSRange(match), within: visible) { r.fill(using: .sourceOver) } }
        let selection = selectedRange()
        if selection.length > 0, sheet.matches.contains(sheet.selection) {
            Theme.currentMatch.setStroke()
            for r in rects(for: selection, within: visible) {
                let edge = NSBezierPath(roundedRect: r.insetBy(dx: -1, dy: 1), xRadius: 3, yRadius: 3)
                edge.lineWidth = 2
                edge.stroke()
            }
        } else if selection.length > 0 {
            (isActive ? NSColor.selectedTextBackgroundColor : .unemphasizedSelectedTextBackgroundColor).setFill()
            for r in rects(for: selection, within: visible, toEdge: true) { r.fill() }
        } else if showsCursorLine, !rows[row(at: head)].isChange { // Changed rows keep their own colour.
            let row = row(at: head)
            Theme.cursorLine.setFill()
            NSRect(x: dirty.minX, y: y(ofRow: row), width: dirty.width, height: height(ofRow: row)).fill(using: .sourceOver)
        }
        drawGuides(visible)
        if let link {
            Theme.accent.setFill()
            for r in rects(for: link, within: visible) { NSRect(x: r.minX, y: r.minY + baseline + 2, width: r.width, height: 1).fill() }
        }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        var wide = widest
        for row in visible {
            for (k, p) in sheet.pieces(ofRow: row).enumerated() {
                let top = y(ofRow: row) + CGFloat(k) * lineHeight
                if top + lineHeight < dirty.minY || top > dirty.maxY { continue }
                let line = line(p)
                context.textPosition = CGPoint(x: left(of: p), y: top + baseline)
                CTLineDraw(line, context)
                wide = max(wide, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            }
        }
        if sheet.width == nil, wide > widest + 1 {
            widest = wide
            DispatchQueue.main.async { [weak self] in self?.resize() } // Not while drawing.
        }
    }

    private func drawGuides(_ visible: Range<Int>) {
        if sheet.guides <= 0 { return }
        Theme.guide.setFill()
        for i in visible { for c in sheet.guideColumns(ofRow: i) { NSRect(x: Self.margin.width + CGFloat(c) * column, y: y(ofRow: i), width: 1, height: height(ofRow: i)).fill(using: .sourceOver) } }
    }

    // MARK: Pointer

    /// The name under the pointer while ⌘ is held. A click goes to its definition.
    var link: NSRange? { didSet { if link != oldValue { needsDisplay = true; window?.invalidateCursorRects(for: self) } } }
    func showLink(at point: NSPoint?) {
        var found: NSRange?
        if let point, visibleRect.contains(point), case let i = index(at: point), sheet.name(at: i) != nil, case let r = NSRange(sheet.word(at: i)), rects(for: r).contains(where: { $0.contains(point) }) { found = r }
        link = found
    }
    func showLink(_ event: NSEvent?) { showLink(at: event?.modifierFlags.contains(.command) == true ? window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) } : nil) }
    override func mouseMoved(with event: NSEvent) {
        if link != nil || event.modifierFlags.contains(.command) { showLink(event) }
        onPoint?(rowUnder(convert(event.locationInWindow, from: nil).y))
    }
    override func mouseExited(with event: NSEvent) { link = nil; onPoint?(nil) }
    /// The row at a height, if there is one.
    func rowUnder(_ y: CGFloat) -> Int? { y < Self.margin.height || y >= self.y(ofRow: rows.count) ? nil : row(atY: y) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    /// Text can be selected. Names with ⌘ and rows in place of hidden lines can be clicked. AppKit asks for this again after scrolling.
    override func resetCursorRects() {
        let visible = rowRange(in: visibleRect)
        let hands = (link.map { rects(for: $0, within: visible) } ?? []) + visible.filter { rows[$0].kind == .gap }.map { NSRect(x: visibleRect.minX, y: y(ofRow: $0), width: visibleRect.width, height: height(ofRow: $0)) }
        // Never two cursors for one place: the text has the rest of each row around what can be clicked.
        var top = visibleRect.minY
        for r in hands.sorted(by: { $0.minY < $1.minY }) {
            for rest in [NSRect(x: visibleRect.minX, y: top, width: visibleRect.width, height: r.minY - top), NSRect(x: visibleRect.minX, y: r.minY, width: r.minX - visibleRect.minX, height: r.height), NSRect(x: r.maxX, y: r.minY, width: visibleRect.maxX - r.maxX, height: r.height)] {
                if rest.width > 0, rest.height > 0 { addCursorRect(rest.intersection(visibleRect), cursor: .iBeam) }
            }
            addHand(r)
            top = max(top, r.maxY)
        }
        if top < visibleRect.maxY { addCursorRect(NSRect(x: visibleRect.minX, y: top, width: visibleRect.width, height: visibleRect.maxY - top), cursor: .iBeam) }
        noteHidden(visible)
    }

    // MARK: Hidden characters

    /// A note on each hidden stretch on screen.
    private func noteHidden(_ visible: Range<Int>) {
        removeAllToolTips()
        guard !text.hidden.isEmpty, let first = visible.first, let last = visible.last else { return }
        for h in Sheet.part(of: text.hidden, inside: characters(ofRow: first).location..<NSMaxRange(characters(ofRow: last))).prefix(500) {
            for r in rects(for: NSRange(h), within: visible) { addToolTip(r, owner: self, userData: nil) }
        }
    }
    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        sheet.noteOnHidden(at: index(at: point)) ?? ""
    }

    /// Points out a place that was jumped to, for a moment.
    func flash(_ range: NSRange) {
        guard let layer, let first = rects(for: range).first else { return }
        let mark = CALayer()
        mark.frame = first.insetBy(dx: -3, dy: 0)
        mark.cornerRadius = 4
        effectiveAppearance.performAsCurrentDrawingAppearance { mark.backgroundColor = NSColor.findHighlightColor.withAlphaComponent(0.6).cgColor }
        mark.opacity = 0
        layer.addSublayer(mark)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.duration = 0.9
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        CATransaction.begin()
        CATransaction.setCompletionBlock { mark.removeFromSuperlayer() }
        mark.add(fade, forKey: nil)
        CATransaction.commit()
    }
}
