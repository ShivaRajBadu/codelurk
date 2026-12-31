import AppKit
import ReaderCore

/// Text ready to be shown: rows joined by line ends, and where the colours go.
struct CodeText {
    var units: [UInt16] = []
    /// In order, never overlapping, and never longer than a row.
    var tokens: [Token] = []
    /// Where each row starts.
    var starts: [Int32] = []
    /// The width of the widest row, in characters.
    var columns = 0
    static let tabColumns = 4

    init() {}
    init(units: [UInt16], tokens: [Token], starts: [Int32]) {
        self.units = units
        self.tokens = tokens
        self.starts = starts
        var here = 0
        for c in units {
            if c == 10 { columns = max(columns, here); here = 0 } else { here += c == 9 ? Self.tabColumns - here % Self.tabColumns : 1 }
        }
        columns = max(columns, here)
    }
}

/// The code itself. It is made of rows: lines of the file, and lines that were removed from it.
///
/// AppKit's own text view works out the place of every character before it shows the first one, which takes seconds for
/// a long file. Here all rows have the same height, so places are plain arithmetic, and only rows on screen are looked at.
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
    var anchor = 0, head = 0
    /// Whether the person or a jump has put the cursor somewhere, so its line is worth showing.
    var showsCursorLine = false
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
        self.rows = rows
        self.text = text
        matches = []
        widest = CGFloat(text.columns) * column
        anchor = 0
        head = 0
        showsCursorLine = false
        goalX = nil
        lines.removeAll(keepingCapacity: true)
        fit()
        needsDisplay = true
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    // MARK: Size

    private(set) var font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private(set) var lineHeight: CGFloat = 20
    /// From the top of a row to the line the letters stand on.
    private var baseline: CGFloat = 15
    /// The width of one character.
    private var column: CGFloat = 8
    /// The widest row. Characters outside the font are only measured once they are drawn, so this can grow.
    private var widest: CGFloat = 0

    func setFont(_ font: NSFont) {
        self.font = font
        lineHeight = (font.pointSize * 1.5).rounded()
        baseline = ((lineHeight - font.ascender + font.descender) / 2 + font.ascender).rounded()
        column = ("0" as NSString).size(withAttributes: [.font: font]).width
        lines.removeAll()
        styles = nil
        widest = CGFloat(text.columns) * column
        fit()
        needsDisplay = true
    }

    /// Makes the view as large as the text, and never smaller than the part of the window it fills.
    func fit() {
        let room = enclosingScrollView?.contentView.bounds.size ?? .zero
        let size = NSSize(width: max(room.width, (widest + 2 * Self.margin.width).rounded(.up)), height: max(room.height, y(ofRow: rows.count) + Self.margin.height))
        if frame.size != size { setFrameSize(size) }
    }

    // MARK: Rows

    func y(ofRow row: Int) -> CGFloat { Self.margin.height + CGFloat(row) * lineHeight }
    /// The row at a height, or the nearest one.
    func row(atY y: CGFloat) -> Int { min(max(0, rows.count - 1), Int(max(0, (y - Self.margin.height) / lineHeight))) }
    func rowRange(in rect: NSRect) -> Range<Int> {
        let end = min(rows.count, Int(max(0, ((rect.maxY - Self.margin.height) / lineHeight).rounded(.up))))
        return min(end, Int(max(0, (rect.minY - Self.margin.height) / lineHeight)))..<end
    }

    /// The row that holds a character. Rows start in order, so this halves the search each time.
    func row(at index: Int) -> Int {
        var low = 0, high = text.starts.count
        while high - low > 1 { let mid = (low + high) / 2; if Int(text.starts[mid]) <= index { low = mid } else { high = mid } }
        return low
    }
    /// The characters of a row, without its line ending.
    func characters(ofRow row: Int) -> NSRange {
        let start = Int(text.starts[row]), end = row + 1 < text.starts.count ? Int(text.starts[row + 1]) - 1 : text.units.count
        return NSRange(location: start, length: end - start)
    }
    /// The row that shows a line of the current file, or the next one if that line isn't shown.
    func row(ofLine line: Int32) -> Int? { rows.firstIndex { $0.isCurrent && $0.line >= line } }

    func substring(_ range: NSRange) -> String { String(decoding: text.units[range.location..<NSMaxRange(range)], as: UTF16.self) }

    // MARK: Lines

    /// Rows ready to be drawn, kept while they are likely to be needed again.
    private var lines: [Int: CTLine] = [:]
    private typealias Style = [NSAttributedString.Key: Any]
    /// How plain code looks, and the colour of each kind of token, for the present look of the window.
    private var styles: (plain: Style, tokens: [TokenKind: CGColor])?

    private func line(_ row: Int) -> CTLine {
        if let line = lines[row] { return line }
        if lines.count > 500 { lines.removeAll(keepingCapacity: true) }
        let styles = self.styles ?? makeStyles()
        self.styles = styles
        let range = characters(ofRow: row), s = NSMutableAttributedString(string: substring(range), attributes: styles.plain)
        var i = firstToken(from: range.location)
        while i < text.tokens.count, Int(text.tokens[i].start) < NSMaxRange(range) {
            let t = text.tokens[i]
            if let color = styles.tokens[t.kind] { s.addAttribute(Self.color, value: color, range: NSRange(location: Int(t.start) - range.location, length: Int(t.length))) }
            i += 1
        }
        let line = CTLineCreateWithAttributedString(s)
        lines[row] = line
        return line
    }
    private static let color = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

    private func firstToken(from index: Int) -> Int {
        var low = 0, high = text.tokens.count
        while low < high { let mid = (low + high) / 2; if Int(text.tokens[mid].start) < index { low = mid + 1 } else { high = mid } }
        return low
    }

    private func makeStyles() -> (plain: Style, tokens: [TokenKind: CGColor]) {
        let p = NSMutableParagraphStyle()
        p.tabStops = []
        p.defaultTabInterval = column * CGFloat(CodeText.tabColumns)
        p.baseWritingDirection = .leftToRight // Code starts on the left, whatever its comments are written in.
        var plain: Style = [:], tokens: [TokenKind: CGColor] = [:]
        effectiveAppearance.performAsCurrentDrawingAppearance {
            plain = [.font: font, .paragraphStyle: p, .ligature: 0, Self.color: Theme.text.cgColor]
            for kind in TokenKind.allCases { tokens[kind] = Theme.color(kind).cgColor }
        }
        return (plain, tokens)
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
        return index(atX: point.x, inRow: row(atY: point.y))
    }
    func index(atX x: CGFloat, inRow row: Int) -> Int {
        let range = characters(ofRow: row), i = CTLineGetStringIndexForPosition(line(row), CGPoint(x: x - Self.margin.width, y: 0))
        return range.location + min(max(0, i), range.length)
    }
    /// How far from the left edge of the view a place is.
    func x(of index: Int) -> CGFloat {
        let row = row(at: index), i = index - Int(text.starts[row])
        return spans(ofRow: row, from: 0, to: i).last?.upperBound ?? Self.margin.width
    }

    /// The parts of a row that some of its characters cover, from left to right. There can be several when a row has text that
    /// runs in the other direction.
    private func spans(ofRow row: Int, from a: Int, to b: Int) -> [ClosedRange<CGFloat>] {
        let line = line(row)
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
            let x1 = edge(from) + Self.margin.width, x2 = edge(to) + Self.margin.width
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
            guard NSMaxRange(range) > c.location, range.location <= NSMaxRange(c) else { continue }
            var parts = spans(ofRow: row, from: max(0, range.location - c.location), to: min(c.length, NSMaxRange(range) - c.location))
            if toEdge, NSMaxRange(range) > NSMaxRange(c) {
                let from = parts.last?.upperBound ?? Self.margin.width
                parts.append(from...max(from, bounds.maxX))
            }
            out += parts.map { NSRect(x: $0.lowerBound, y: y(ofRow: row), width: $0.upperBound - $0.lowerBound, height: lineHeight) }
        }
        return out
    }

    /// Scrolls only as far as needed. If it has to, it leaves some rows above and below.
    func scrollRangeToVisible(_ range: NSRange, margin: CGFloat = 0) {
        guard !rows.isEmpty else { return }
        let x = x(of: range.location), row = row(at: range.location), end = row == self.row(at: NSMaxRange(range)) ? self.x(of: NSMaxRange(range)) : x
        // What fits next to the left edge is shown with it, so jumping around doesn't leave the view shifted sideways.
        let left = max(x, end) + 40 < visibleRect.width ? 0 : min(x, end) - 40
        let place = NSRect(x: left, y: y(ofRow: row), width: max(x, end) + 40 - left, height: lineHeight)
        scrollToVisible(visibleRect.minY <= place.minY && place.maxY <= visibleRect.maxY ? place : place.insetBy(dx: 0, dy: -margin))
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        Theme.background.setFill()
        dirty.fill()
        let visible = rowRange(in: dirty)
        if visible.isEmpty { return }
        for i in visible where rows[i].kind != .same {
            (rows[i].kind == .added ? Theme.addedRow : rows[i].kind == .removed ? Theme.removedRow : Theme.fillerRow).setFill()
            NSRect(x: dirty.minX, y: y(ofRow: i), width: dirty.width, height: lineHeight).fill(using: .sourceOver)
        }
        if !matches.isEmpty {
            Theme.match.setFill()
            let first = characters(ofRow: visible.lowerBound).location, end = NSMaxRange(characters(ofRow: visible.upperBound - 1))
            var low = 0, high = matches.count
            while low < high { let mid = (low + high) / 2; if NSMaxRange(matches[mid]) <= first { low = mid + 1 } else { high = mid } }
            while low < matches.count, matches[low].location < end { for r in rects(for: matches[low], within: visible) { r.fill(using: .sourceOver) }; low += 1 }
        }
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
        } else if showsCursorLine {
            Theme.cursorLine.setFill()
            NSRect(x: dirty.minX, y: y(ofRow: row(at: head)), width: dirty.width, height: lineHeight).fill(using: .sourceOver)
        }
        drawText(visible, in: context)
    }

    func drawText(_ visible: Range<Int>, in context: CGContext) {
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        var wide = widest
        for row in visible {
            let line = line(row)
            context.textPosition = CGPoint(x: Self.margin.width, y: y(ofRow: row) + baseline)
            CTLineDraw(line, context)
            wide = max(wide, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
        }
        if wide > widest + 1 {
            widest = wide
            DispatchQueue.main.async { [weak self] in self?.fit() } // Not while drawing.
        }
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
