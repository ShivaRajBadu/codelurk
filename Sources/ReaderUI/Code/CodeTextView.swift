import AppKit
import ReaderCore

/// Text ready to be shown: rows joined by line ends, and where the colours go.
struct CodeText {
    private(set) var units: [UInt16] = []
    /// Characters that can't be seen, and the text with a sign in place of each. What is drawn and measured is `shown`. What is
    /// copied, found and named is `units`. Both are equally long, so places are the same.
    private(set) var hidden: [NSRange] = [], shown: [UInt16] = []
    /// In order, never overlapping, and never longer than a row.
    var tokens: [Token] = []
    /// Where each row starts.
    var starts: [Int32] = []
    /// Words that differ from the other version, in order.
    var words: [NSRange] = []
    /// How wide each row is, counted as `LineWrap` does.
    private(set) var widths: [Int32] = []
    private(set) var widest: Int32 = 0
    /// How many brackets are open where each row starts. Empty if brackets have no colours.
    private(set) var depths: [Int16] = []

    init() {}
    init(units: [UInt16], tokens: [Token], starts: [Int32], words: [NSRange] = [], depths: [Int16] = []) {
        self.units = units
        let places = HiddenCharacters.ranges(units)
        hidden = places.map { NSRange($0) }
        shown = places.isEmpty ? units : HiddenCharacters.replaced(units, places)
        let shown = shown
        self.tokens = tokens
        self.starts = starts
        self.words = words
        self.depths = depths
        widths = starts.indices.map { Int32(LineWrap.width(of: shown[Int(starts[$0])..<($0 + 1 < starts.count ? Int(starts[$0 + 1]) - 1 : units.count)])) }
        widest = widths.max() ?? 0
    }
    var hiddenCount: Int { HiddenCharacters.count(units, in: hidden.map { Range($0)! }) }
}

/// The code itself. It is made of rows: lines of the file, and lines that were removed from it.
///
/// AppKit's own text view works out the place of every character before it shows the first one, which takes seconds for
/// a long file. Here all lines have the same height, so places are plain arithmetic, and only rows on screen are looked at.
/// Selecting, finding and accessibility are in files of their own.
final class CodeTextView: NSView {
    private(set) var rows: [Row] = []
    private(set) var text = CodeText()
    /// Space around the text.
    static let margin = NSSize(width: 11, height: 8)

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    // Used in CodeTextView+Selecting
    /// The selection reaches from one of these places to the other. When they are the same, nothing is selected, and they
    /// mark the line that commands apply to.
    var anchor = 0
    var head = 0 { didSet { if head != oldValue { onMove?() } } }
    /// Someone tried to type.
    var onType: (() -> Void)?
    /// The cursor is somewhere else.
    var onMove: (() -> Void)?
    /// Whether the person or a jump has put the cursor somewhere, so its line is worth showing.
    var showsCursorLine = false { didSet { if showsCursorLine != oldValue { onMove?() } } }
    /// A row that stands for hidden lines was clicked.
    var onGap: ((Int) -> Void)?
    var dragStart = NSRange(), dragStep = Step.character
    var dragTimer: Timer?, lastDrag: NSEvent?
    /// Where moving up and down tries to stay.
    var goalX: CGFloat?
    /// Takes text for the clipboard.
    var onCopy: ((String) -> Void)?
    /// ⌘-click asks for a definition, ⇧⌘-click for uses.
    var onNameClick: ((_ name: String, _ uses: Bool) -> Void)?
    /// Text that was searched for, in order.
    var matches: [NSRange] = [] { didSet { needsDisplay = true } }

    func show(_ rows: [Row], _ text: CodeText) {
        // Nobody may ask for places before all of the new text has one.
        let tell = onMove
        onMove = nil
        defer { onMove = tell; tell?() }
        self.rows = rows
        self.text = text
        matches = []
        anchor = 0
        head = 0
        showsCursorLine = false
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
    /// The columns between two lines that show how code is indented. 0 shows none.
    var guides = 0 { didSet { needsDisplay = true } }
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
        let width = tops == nil ? (widest + 2 * Self.margin.width).rounded(.up) : 0
        let size = NSSize(width: max(room.width, width), height: max(room.height, y(ofRow: rows.count) + Self.margin.height))
        if frame.size != size { setFrameSize(size) }
        needsDisplay = true
    }
    /// The room for the text has changed.
    func fit() { if wraps, room.width != wrappedAt { keepingPlace(layOut) } else { resize() } }

    // MARK: Wrapping

    /// Whether rows that are too wide continue on further lines.
    var wraps = false { didSet { if wraps != oldValue { keepingPlace(layOut) } } }
    /// In text that isn't code, a list item continues below its own words.
    var isProse = false
    /// The view beside this one, with the earlier version. Rows of both stay level.
    weak var partner: CodeTextView?
    /// With wrapping, the line where each row begins, and one more for the end. Without it, every row is one line.
    private var tops: [Int32]?
    /// How many lines each row needs here. The partner may need more.
    private var needed: [Int32] = []
    private var limit = 0, wrappedAt: CGFloat = 0

    /// Works out where rows go. Nothing on screen moves before `resize`.
    private func layOut() {
        lines.removeAll(keepingCapacity: true)
        pieces.removeAll(keepingCapacity: true)
        widest = CGFloat(text.widest) / CGFloat(LineWrap.unit) * column
        tops = nil
        needed = []
        wrappedAt = room.width
        if wraps, wrappedAt > 0, !rows.isEmpty {
            limit = max(20, Int((wrappedAt - 2 * Self.margin.width) / column)) * LineWrap.unit
            needed = rows.indices.map { Int(text.widths[$0]) <= limit ? 1 : Int32(breaks(ofRow: $0).cuts.count + 1) }
            let other = partner.flatMap { $0.needed.count == needed.count ? $0 : nil }
            var all: [Int32] = [], line: Int32 = 0
            all.reserveCapacity(rows.count + 1)
            for i in needed.indices { all.append(line); line += max(needed[i], other?.needed[i] ?? 1) }
            all.append(line)
            tops = all
            if let other, other.tops != all { other.keepingPlace { other.tops = all; other.resize() } }
        }
        resize()
    }
    private func breaks(ofRow row: Int) -> (cuts: [Int], indent: Int) {
        let r = characters(ofRow: row), units = text.shown[r.location..<NSMaxRange(r)]
        let indent = LineWrap.indent(of: units, isProse: isProse, limit: limit)
        return (LineWrap.breaks(units, limit: limit, indent: indent), indent)
    }

    /// Changes where rows go, while the one at the top of the window stays there.
    private func keepingPlace(_ change: () -> Void) {
        let top = visibleRect.minY
        if rows.isEmpty || top <= Self.margin.height { change(); return }
        let row = row(atY: top), part = (top - y(ofRow: row)) / height(ofRow: row)
        change()
        scroll(NSPoint(x: tops == nil ? visibleRect.minX : 0, y: y(ofRow: row) + part * height(ofRow: row)))
    }

    // MARK: Rows

    func y(ofRow row: Int) -> CGFloat { Self.margin.height + CGFloat(tops.map { Int($0[row]) } ?? row) * lineHeight }
    var textHeight: CGFloat { rows.isEmpty ? 0 : y(ofRow: rows.count) + Self.margin.height }
    func height(ofRow row: Int) -> CGFloat { y(ofRow: row + 1) - y(ofRow: row) }
    /// The row at a height, or the nearest one.
    func row(atY y: CGFloat) -> Int {
        let line = Int(max(0, (y - Self.margin.height) / lineHeight))
        guard let tops else { return min(max(0, rows.count - 1), line) }
        return Self.last(in: tops.dropLast(), notAfter: line)
    }
    func rowRange(in rect: NSRect) -> Range<Int> {
        if rect.maxY <= Self.margin.height { return 0..<0 }
        if rect.minY >= y(ofRow: rows.count) { return rows.count..<rows.count }
        return row(atY: rect.minY)..<row(atY: rect.maxY - 0.01) + 1
    }
    /// The position of the last number that isn't above a limit. Numbers must be in order, so this halves the search each time.
    private static func last(in all: ArraySlice<Int32>, notAfter limit: Int) -> Int {
        var low = 0, high = all.count
        while high - low > 1 { let mid = (low + high) / 2; if Int(all[mid]) <= limit { low = mid } else { high = mid } }
        return low
    }

    /// The row that holds a character.
    func row(at index: Int) -> Int { Self.last(in: text.starts[...], notAfter: index) }
    /// The characters of a row, without its line ending.
    func characters(ofRow row: Int) -> NSRange {
        let start = Int(text.starts[row]), end = row + 1 < text.starts.count ? Int(text.starts[row + 1]) - 1 : text.units.count
        return NSRange(location: start, length: end - start)
    }
    /// The row that shows a line of the current file, or the next one if that line isn't shown.
    func row(ofLine line: Int32) -> Int? { rows.firstIndex { $0.isCurrent && $0.line >= line } }

    func substring(_ range: NSRange) -> String { String(decoding: text.units[range.location..<NSMaxRange(range)], as: UTF16.self) }

    // MARK: Lines

    /// One line on screen: a row, or a part of one that is wrapped. The numbers are places in the text.
    private struct Piece { let start: Int, end: Int, indent: CGFloat }
    private var pieces: [Int: [Piece]] = [:]
    private func pieces(ofRow row: Int) -> [Piece] {
        let r = characters(ofRow: row)
        if tops == nil || Int(text.widths[row]) <= limit { return [Piece(start: r.location, end: NSMaxRange(r), indent: 0)] }
        if let p = pieces[row] { return p }
        let (cuts, indent) = breaks(ofRow: row), starts = [r.location] + cuts, ends = cuts + [NSMaxRange(r)]
        let all = zip(starts, ends).map { Piece(start: $0, end: $1, indent: $0 == r.location ? 0 : CGFloat(indent) / CGFloat(LineWrap.unit) * column) }
        if pieces.count > 500 { pieces.removeAll(keepingCapacity: true) }
        pieces[row] = all
        return all
    }

    /// Lines ready to be drawn, by where they start. Kept while they are likely to be needed again.
    private var lines: [Int: CTLine] = [:]
    private typealias Style = [NSAttributedString.Key: Any]
    /// How plain code looks, and the colour of each kind of token, for the present look of the window.
    private var styles: (plain: Style, tokens: [TokenKind: CGColor], hidden: CGColor, brackets: [CGColor])?

    private func line(_ piece: Piece) -> CTLine {
        if let line = lines[piece.start] { return line }
        if lines.count > 500 { lines.removeAll(keepingCapacity: true) }
        let styles = self.styles ?? makeStyles()
        self.styles = styles
        let s = NSMutableAttributedString(string: String(decoding: text.shown[piece.start..<piece.end], as: UTF16.self), attributes: styles.plain)
        var i = firstToken(endingAfter: piece.start)
        while i < text.tokens.count, Int(text.tokens[i].start) < piece.end {
            let t = text.tokens[i], from = max(piece.start, Int(t.start)), to = min(piece.end, Int(t.start + t.length))
            if let color = styles.tokens[t.kind] { s.addAttribute(Self.color, value: color, range: NSRange(location: from - piece.start, length: to - from)) }
            i += 1
        }
        for (place, depth) in brackets(from: piece.start, to: piece.end) { s.addAttribute(Self.color, value: styles.brackets[depth % styles.brackets.count], range: NSRange(location: place - piece.start, length: 1)) }
        for h in Self.part(of: text.hidden, inside: piece.start..<piece.end) {
            let from = max(piece.start, h.location), to = min(piece.end, NSMaxRange(h))
            s.addAttribute(Self.color, value: styles.hidden, range: NSRange(location: from - piece.start, length: to - from))
        }
        let line = CTLineCreateWithAttributedString(s)
        lines[piece.start] = line
        return line
    }
    private static let color = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

    /// The brackets in a part of a row, and how deep each pair is.
    func brackets(from start: Int, to end: Int) -> [(place: Int, depth: Int)] {
        if text.depths.isEmpty || start >= end { return [] }
        let row = row(at: start)
        var i = Int(text.starts[row]), depth = Int(text.depths[row]), k = firstToken(endingAfter: i), out: [(Int, Int)] = []
        while i < end {
            while k < text.tokens.count, Int(text.tokens[k].start + text.tokens[k].length) <= i { k += 1 }
            if k < text.tokens.count, Int(text.tokens[k].start) <= i, Brackets.isText(text.tokens[k].kind) { i = Int(text.tokens[k].start + text.tokens[k].length); continue }
            let step = Brackets.step(text.units[i])
            if step < 0 { depth = max(0, depth - 1) }
            if step != 0, i >= start { out.append((i, depth)) }
            if step > 0 { depth += 1 }
            i += 1
        }
        return out
    }

    func firstToken(endingAfter index: Int) -> Int {
        var low = 0, high = text.tokens.count
        while low < high { let mid = (low + high) / 2; if Int(text.tokens[mid].start + text.tokens[mid].length) <= index { low = mid + 1 } else { high = mid } }
        return low
    }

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
        let row = row(atY: point.y), all = pieces(ofRow: row), k = min(all.count - 1, Int((point.y - y(ofRow: row)) / lineHeight)), p = all[k]
        let i = CTLineGetStringIndexForPosition(line(p), CGPoint(x: point.x - Self.margin.width - p.indent, y: 0))
        // The place behind the last character of a wrapped line belongs to the next line.
        return p.start + max(0, i) < p.end || k == all.count - 1 ? min(p.start + max(0, i), p.end) : character(from: p.end, false)
    }
    /// Where a place is: the left edge and the top of its line.
    func place(of index: Int) -> NSPoint {
        guard !rows.isEmpty else { return NSPoint(x: Self.margin.width, y: Self.margin.height) }
        let row = row(at: index), all = pieces(ofRow: row), k = all.lastIndex { $0.start <= index } ?? 0
        return NSPoint(x: spans(of: all[k], from: all[k].start, to: index).last?.upperBound ?? Self.margin.width + all[k].indent, y: y(ofRow: row) + CGFloat(k) * lineHeight)
    }

    /// The parts of a line that some of its characters cover, from left to right. There can be several when a line has text
    /// that runs in the other direction.
    private func spans(of piece: Piece, from a: Int, to b: Int) -> [ClosedRange<CGFloat>] {
        let line = line(piece), a = a - piece.start, b = b - piece.start, origin = Self.margin.width + piece.indent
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
            for (k, p) in pieces(ofRow: row).enumerated() where NSMaxRange(range) > p.start && range.location <= p.end {
                var parts = spans(of: p, from: max(p.start, range.location), to: min(p.end, NSMaxRange(range)))
                if toEdge, p.end == NSMaxRange(c), NSMaxRange(range) > p.end {
                    let from = parts.last?.upperBound ?? Self.margin.width + p.indent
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
        for word in Self.part(of: text.words, inside: all) {
            (rows[row(at: word.location)].kind == .removed ? Theme.removedWord : Theme.addedWord).setFill()
            for r in rects(for: word, within: visible) { r.fill() }
        }
        Theme.hiddenBack.setFill()
        for h in Self.part(of: text.hidden, inside: all) { for r in rects(for: h, within: visible) { r.fill(using: .sourceOver) } }
        Theme.match.setFill()
        for match in Self.part(of: matches, inside: all) { for r in rects(for: match, within: visible) { r.fill(using: .sourceOver) } }
        let selection = selectedRange()
        if selection.length > 0, matches.contains(selection) {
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
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        var wide = widest
        for row in visible {
            for (k, p) in pieces(ofRow: row).enumerated() {
                let top = y(ofRow: row) + CGFloat(k) * lineHeight
                if top + lineHeight < dirty.minY || top > dirty.maxY { continue }
                let line = line(p)
                context.textPosition = CGPoint(x: Self.margin.width + p.indent, y: top + baseline)
                CTLineDraw(line, context)
                wide = max(wide, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            }
        }
        if tops == nil, wide > widest + 1 {
            widest = wide
            DispatchQueue.main.async { [weak self] in self?.resize() } // Not while drawing.
        }
    }

    /// Where the lines go that show how a row is indented, in columns. An empty row continues those around it.
    func guideColumns(ofRow row: Int) -> [Int] {
        if guides <= 0 { return [] }
        func columns(_ i: Int) -> Int? { rows[i].kind == .filler || rows[i].kind == .gap ? nil : Indentation.columns(text.units[Range(characters(ofRow: i))!]) }
        guard let n = columns(row) ?? {
            guard rows[row].kind != .filler else { return nil }
            let above = (max(0, row - 60)..<row).last { columns($0) != nil }, below = (row + 1..<max(row + 1, min(rows.count, row + 60))).first { columns($0) != nil }
            return above.flatMap { a in below.map { min(columns(a)!, columns($0)!) } }
        }() else { return [] }
        return Array(stride(from: 0, to: min(n, 200), by: guides))
    }
    private func drawGuides(_ visible: Range<Int>) {
        if guides <= 0 { return }
        Theme.guide.setFill()
        for i in visible { for c in guideColumns(ofRow: i) { NSRect(x: Self.margin.width + CGFloat(c) * column, y: y(ofRow: i), width: 1, height: height(ofRow: i)).fill(using: .sourceOver) } }
    }

    // MARK: Hidden characters

    /// A note on each hidden stretch on screen. AppKit asks for this again after scrolling.
    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: .iBeam)
        removeAllToolTips()
        let visible = rowRange(in: visibleRect)
        guard !text.hidden.isEmpty, let first = visible.first, let last = visible.last else { return }
        for h in Self.part(of: text.hidden, inside: characters(ofRow: first).location..<NSMaxRange(characters(ofRow: last))).prefix(500) {
            for r in rects(for: h, within: visible) { addToolTip(r, owner: self, userData: nil) }
        }
    }
    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        let i = index(at: point)
        return (hidden(at: i) ?? hidden(at: i - 1)).map { HiddenCharacters.describe(text.units[$0.location..<NSMaxRange($0)]) } ?? ""
    }
    private func hidden(at index: Int) -> NSRange? { Self.part(of: text.hidden, inside: index..<index + 1).first }

    /// Selects the next hidden characters after the selection, and starts again at the top after the last.
    func goToNextHidden() {
        guard let next = text.hidden.first(where: { $0.location > selectedRange().location || $0.location == selectedRange().location && selectedRange().length == 0 }) ?? text.hidden.first else { return }
        setSelectedRange(next)
        scrollRangeToVisible(next, margin: visibleRect.height / 4)
        flash(next)
    }

    /// The ranges that touch a part of the text. They must be in order.
    private static func part(of ranges: [NSRange], inside place: Range<Int>) -> ArraySlice<NSRange> {
        func position(_ isBefore: (NSRange) -> Bool) -> Int {
            var low = 0, high = ranges.count
            while low < high { let mid = (low + high) / 2; if isBefore(ranges[mid]) { low = mid + 1 } else { high = mid } }
            return low
        }
        let from = position { NSMaxRange($0) <= place.lowerBound }
        return ranges[from..<max(from, position { $0.location < place.upperBound })]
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
