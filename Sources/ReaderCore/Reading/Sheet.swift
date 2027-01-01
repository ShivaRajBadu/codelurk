/// A text as it lies in front of the reader: its rows, where long ones go on, the cursor, and what was found.
///
/// It counts in rows, in lines and in places in the text. How much room those take is up to the window, so each system can
/// draw them in its own way while everything else is the same everywhere. Only for the queue that answers arrive on.
/// The cursor and finding are in files of their own.
public final class Sheet {
    public private(set) var document = Document()
    /// Lines of the file, and lines that were removed from it.
    public var rows: [Row] { document.rows }
    public var text: CodeText { document.text }
    public init() {}

    public func show(_ new: Document) {
        document = new
        matches = []
        (anchor, head, showsCursorLine, jumped) = (0, 0, false, nil)
        layOut(nil)
    }

    // MARK: Lines

    /// How wide a line may be, in quarters of a character. Without it, every row is one line.
    public private(set) var width: Int?
    /// The sheet beside this one, with the earlier version. Rows of both stay level.
    public weak var partner: Sheet?
    /// The line where each row begins, and one more for the end.
    private var tops: [Int32]?
    /// How many lines each row needs here. The partner may need more.
    private var needed: [Int32] = []

    /// Works out where rows go. With a width, rows that are wider go on below.
    public func layOut(_ width: Int?) {
        self.width = width
        pieces.removeAll(keepingCapacity: true)
        tops = nil
        needed = []
        guard let width, !rows.isEmpty else { return }
        let widths = text.widths
        needed = rows.indices.map { Int(widths[$0]) <= width ? 1 : Int32(breaks(ofRow: $0, width).cuts.count + 1) }
        let other = partner.flatMap { $0.needed.count == needed.count ? $0 : nil }
        var all: [Int32] = [], line: Int32 = 0
        all.reserveCapacity(needed.count + 1)
        for i in needed.indices { all.append(line); line += max(needed[i], other?.needed[i] ?? 1) }
        all.append(line)
        tops = all
    }
    /// Whether the partner has to move its rows to stay level.
    public var movesPartner: Bool { partner.map { tops != nil && $0.needed.count == needed.count && $0.tops != tops } ?? false }
    public func followPartner() { if let partner { tops = partner.tops } }

    private func breaks(ofRow row: Int, _ width: Int) -> (cuts: [Int], indent: Int) {
        let units = text.shown[characters(ofRow: row)], indent = LineWrap.indent(of: units, isProse: document.isProse, limit: width)
        return (LineWrap.breaks(units, limit: width, indent: indent), indent)
    }

    public var lineCount: Int { tops.map { Int($0.last!) } ?? rows.count }
    /// Where a row begins. The row behind the last one begins at the end.
    public func line(ofRow row: Int) -> Int { tops.map { Int($0[row]) } ?? row }
    public func lineCount(ofRow row: Int) -> Int { line(ofRow: row + 1) - line(ofRow: row) }
    /// The row that a line belongs to, or the nearest one.
    public func row(atLine line: Int) -> Int { tops.map { Self.last(in: $0.dropLast(), notAfter: line) } ?? min(max(0, rows.count - 1), max(0, line)) }
    /// The position of the last number that isn't above a limit. Numbers must be in order, so this halves the search each time.
    private static func last(in all: ArraySlice<Int32>, notAfter limit: Int) -> Int {
        var low = 0, high = all.count
        while high - low > 1 { let mid = (low + high) / 2; if Int(all[mid]) <= limit { low = mid } else { high = mid } }
        return low
    }

    /// One line on screen: a row, or a part of one that goes on below. `indent` says how far it is moved in, in quarters of a character.
    public struct Piece {
        public let start: Int, end: Int, indent: Int
    }
    private var pieces: [Int: [Piece]] = [:]
    public func pieces(ofRow row: Int) -> [Piece] {
        let r = characters(ofRow: row)
        guard tops != nil, let width, Int(text.widths[row]) > width else { return [Piece(start: r.lowerBound, end: r.upperBound, indent: 0)] }
        if let p = pieces[row] { return p }
        let (cuts, indent) = breaks(ofRow: row, width)
        let all = zip([r.lowerBound] + cuts, cuts + [r.upperBound]).map { Piece(start: $0, end: $1, indent: $0 == r.lowerBound ? 0 : indent) }
        if pieces.count > 500 { pieces.removeAll(keepingCapacity: true) }
        pieces[row] = all
        return all
    }

    // MARK: Rows

    /// The row that holds a character.
    public func row(at index: Int) -> Int { Self.last(in: text.starts[...], notAfter: index) }
    /// The characters of a row, without its line ending.
    public func characters(ofRow row: Int) -> Range<Int> {
        let start = Int(text.starts[row])
        return start..<(row + 1 < text.starts.count ? Int(text.starts[row + 1]) - 1 : text.units.count)
    }
    /// The row that shows a line of the current file, or the next one if that line isn't shown.
    public func row(ofLine line: Int32) -> Int? { rows.firstIndex { $0.isCurrent && $0.line >= line } }

    public func string(_ range: Range<Int>) -> String { String(decoding: text.units[range], as: UTF16.self) }
    func string(ofRows some: [Int]) -> String { some.map { string(characters(ofRow: $0)) }.joined(separator: "\n") }

    /// The ranges that touch a part of the text. They must be in order.
    public static func part(of ranges: [Range<Int>], inside place: Range<Int>) -> ArraySlice<Range<Int>> {
        func position(_ isBefore: (Range<Int>) -> Bool) -> Int {
            var low = 0, high = ranges.count
            while low < high { let mid = (low + high) / 2; if isBefore(ranges[mid]) { low = mid + 1 } else { high = mid } }
            return low
        }
        let from = position { $0.upperBound <= place.lowerBound }
        return ranges[from..<max(from, position { $0.lowerBound < place.upperBound })]
    }

    // MARK: What is drawn with the text

    public func firstToken(endingAfter index: Int) -> Int {
        let tokens = text.tokens
        var low = 0, high = tokens.count
        while low < high { let mid = (low + high) / 2; if Int(tokens[mid].start + tokens[mid].length) <= index { low = mid + 1 } else { high = mid } }
        return low
    }

    /// The brackets in a part of a row, and how deep each pair is.
    public func brackets(from start: Int, to end: Int) -> [(place: Int, depth: Int)] {
        let text = text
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

    /// The columns between two lines that show how code is indented. 0 for text, which has none.
    public var guides: Int { document.isProse ? 0 : document.indentation?.width ?? 0 }
    /// Where the lines go that show how a row is indented, in columns. An empty row continues those around it.
    public func guideColumns(ofRow row: Int) -> [Int] {
        if guides <= 0 { return [] }
        let rows = rows
        func columns(_ i: Int) -> Int? { rows[i].kind == .filler || rows[i].kind == .gap ? nil : Indentation.columns(text.units[characters(ofRow: i)]) }
        guard let n = columns(row) ?? {
            guard rows[row].kind != .filler else { return nil }
            let above = (max(0, row - 60)..<row).last { columns($0) != nil }, below = (row + 1..<max(row + 1, min(rows.count, row + 60))).first { columns($0) != nil }
            return above.flatMap { a in below.map { min(columns(a)!, columns($0)!) } }
        }() else { return [] }
        return Array(stride(from: 0, to: min(n, 200), by: guides))
    }

    /// What to say about hidden characters at a place, or just behind them.
    public func noteOnHidden(at index: Int) -> String? {
        func found(_ i: Int) -> Range<Int>? { Self.part(of: text.hidden, inside: i..<i + 1).first }
        return (found(index) ?? found(index - 1)).map { HiddenCharacters.describe(text.units[$0]) }
    }

    // MARK: Used by the files beside this one

    /// The selection reaches from one of these places to the other. When they are the same, nothing is selected, and they
    /// mark the line that commands apply to.
    public var anchor = 0
    public var head = 0 { didSet { if head != oldValue { onMove?() } } }
    /// Whether the person or a jump has put the cursor somewhere, so its line is worth showing.
    public var showsCursorLine = false { didSet { if showsCursorLine != oldValue { onMove?() } } }
    /// The cursor is somewhere else.
    public var onMove: (() -> Void)?
    /// The row that was jumped to last. Next Change goes on from here.
    public var jumped: Int?
    /// Where a selection with the pointer began, and whether it grows by words or rows.
    var pressed = (at: 0..<0, by: Step.character)
    /// Text that was searched for, in order.
    public internal(set) var matches: [Range<Int>] = []
}
