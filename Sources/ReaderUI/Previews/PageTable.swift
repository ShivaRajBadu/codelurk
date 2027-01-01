import AppKit
import ReaderCore

/// The cell of a heading. AppKit would take its background for that of code in it.
private final class HeadCell: NSTextTableBlock {
    override func drawBackground(withFrame frame: NSRect, in view: NSView?, characterRange: NSRange, layoutManager: NSLayoutManager) {
        Theme.codeBackground.setFill()
        frame.fill()
        super.drawBackground(withFrame: frame, in: view, characterRange: characterRange, layoutManager: layoutManager)
    }
}

/// A table of a page, and how wide its columns want to be.
final class PageTable {
    typealias Place = TableGrid.Cell
    let table = NSTextTable(), indent: CGFloat, size: CGFloat
    private var cells: [(block: NSTextTableBlock, place: Place)] = []
    /// For each column the width of its longest word, and of its longest text: within reason, and without a limit.
    private var least: [CGFloat], most: [CGFloat], full: [CGFloat]
    /// The part of the table that its author wants for a column. 0 if that isn't said.
    private var parts: [CGFloat]
    /// What cells over several columns need.
    private var spans: [(place: Place, least: CGFloat, most: CGFloat)] = []
    private var widths: [CGFloat]
    /// What the table is in, such as a quote.
    var outer: [NSTextBlock] = []
    /// The cell of another table that it is in.
    var parent: (table: PageTable, place: Place)?
    var depth: Int { parent.map { $0.table.depth + 1 } ?? 0 }
    var isCentred = false
    /// It has more columns than can be shown.
    var isCut = false
    /// The next cell to fill.
    var row = 0, column = 0
    var count: Int { least.count }
    /// The space around the text in a cell. Together with a line on its left, that is what each column takes besides its text. Whole points, or the edges of cells would end up beside each other.
    private var space: CGFloat { (size * 0.45).rounded() }
    private var around: CGFloat { 2 * space + 1 }
    /// Text that is longer than this may be wrapped, so that other columns get some room.
    private var long: CGFloat { size * 32 }

    init(columns: Int, indent: CGFloat, size: CGFloat) {
        self.indent = indent.rounded()
        self.size = size
        table.numberOfColumns = columns
        if indent > 0 { table.setWidth(indent.rounded(), type: .absoluteValueType, for: .margin, edge: .minX) }
        least = Array(repeating: size * 2, count: columns)
        (most, full, widths, parts) = (least, least, least, Array(repeating: 0, count: columns))
    }

    /// Lines are drawn by single edges. Borders that AppKit joins by itself crash it when a table is followed by a quote in a quote.
    func cell(_ place: Place, isHeader: Bool = false) -> NSTextTableBlock {
        let b = (isHeader ? HeadCell.self : NSTextTableBlock.self).init(table: table, startingRow: place.row, rowSpan: place.rows, startingColumn: place.column, columnSpan: place.columns)
        b.setBorderColor(.separatorColor)
        b.setWidth(space, type: .absoluteValueType, for: .padding)
        for edge in [NSRectEdge.minX, .minY] + (place.column + place.columns == count ? [.maxX] : []) { b.setWidth(1, type: .absoluteValueType, for: .border, edge: edge) }
        cells.append((b, place))
        return b
    }

    /// All of its cells are there.
    func finish() {
        let end = cells.map { $0.place.row + $0.place.rows }.max() ?? 0
        for c in cells where c.place.row + c.place.rows == end { c.block.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY) }
        for s in spans {
            let columns = s.place.column..<(s.place.column + s.place.columns), lines = around * CGFloat(columns.count - 1)
            func share(_ need: CGFloat, _ all: inout [CGFloat]) {
                let more = (need - lines - columns.reduce(0) { $0 + all[$1] }) / CGFloat(columns.count)
                if more > 0 { for c in columns { all[c] += more } }
            }
            share(s.least, &least); share(min(s.most, long), &most); share(s.most, &full)
        }
        for c in 0..<count { most[c] = max(most[c], least[c]); full[c] = max(full[c], most[c]) }
        let sides = indent + 1 + around * CGFloat(count)
        parent?.table.need(parent!.place, least: sides + least.reduce(0, +), most: sides + full.reduce(0, +))
    }

    // MARK: Widths

    /// Takes a width as it is written in HTML, such as “50%” or “200”.
    func ask(_ width: String, _ place: Place) {
        guard place.columns == 1, let n = Double(width.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber || $0 == "." }), n > 0 else { return }
        if width.contains("%") { parts[place.column] = max(parts[place.column], min(1, n / 100)) } else { need(place, least: 0, most: min(n, 2000) - around) }
    }

    /// How wide letters are, compared with their size: regular, and in headings. Measured only once, which makes this much faster than laying out every cell.
    private static let letters: [[CGFloat]] = [NSFont.Weight.regular, .semibold].map { weight in
        let font = NSFont.systemFont(ofSize: 14, weight: weight)
        return (0..<128).map { ($0 < 32 ? "" : String(UnicodeScalar(UInt8($0))) as NSString).size(withAttributes: [.font: font]).width / 14 }
    }

    /// Takes the width of a line of text, which is the last one in `all`.
    func measure(_ all: NSMutableAttributedString, from start: Int, _ place: Place, picture: CGFloat = 0, indent: CGFloat = 0) {
        var word: CGFloat = 0, longest: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        all.enumerateAttribute(.font, in: NSRange(location: start, length: all.length - start)) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let traits = font.fontDescriptor.symbolicTraits, letters = Self.letters[traits.contains(.bold) ? 1 : 0], isMono = traits.contains(.monoSpace), size = font.pointSize
            for c in all.mutableString.substring(with: range).unicodeScalars {
                if c == "\u{2028}" { widest = max(widest, line); line = 0; longest = max(longest, word); word = 0; continue }
                let w = size * (c.value < 128 ? isMono && c.value >= 32 ? 0.62 : letters[Int(c.value)] : c == "\u{FFFC}" ? 0 : c.value > 0x2E80 ? 1.05 : 0.65)
                line += w
                // Paths and long names may break behind these signs.
                if c == " " || c == "-" || c == "/" || c.value > 0x2E80 { longest = max(longest, word + (c == " " ? 0 : w)); word = 0 } else { word += w }
            }
        }
        // The text system keeps 5 points free on both sides. Pictures can get smaller, and words can't.
        let free = 12 + indent
        need(place, least: max(min(size * 14, max(longest, word)), min(picture, size * 5)) + free, most: max(max(widest, line), picture) + free)
    }

    /// Something in a cell wants to be that wide.
    func need(_ place: Place, least l: CGFloat, most m: CGFloat) {
        let c = place.column
        guard place.columns == 1 else {
            if let i = spans.lastIndex(where: { $0.place == place }) { spans[i].least = max(spans[i].least, l); spans[i].most = max(spans[i].most, m) } else { spans.append((place, l, m)) }
            return
        }
        least[c] = max(least[c], l)
        most[c] = max(most[c], l, min(m, long))
        full[c] = max(full[c], l, m)
    }

    private func width(of place: Place) -> CGFloat { (place.column..<(place.column + place.columns)).reduce(around * CGFloat(place.columns - 1)) { $0 + widths[$1] } }

    /// Shares the width between the columns, and returns the width it takes. A table in another one has to come after that.
    func fit(_ available: CGFloat) -> CGFloat {
        let available = parent.map { $0.table.width(of: $0.place) } ?? available, room = available - indent - 1 - around * CGFloat(count), asked = parts.reduce(0, +)
        var want = most
        if asked > 0 {
            // As wide as its columns need it to be to have their parts, or as what it is in. Parts of less than a whole are stretched, unless another column takes the rest.
            let others = parts.indices.filter { parts[$0] == 0 }, sum = others.isEmpty ? asked : max(1, asked), rest = 1 - asked / sum
            var whole = parts.indices.reduce(0) { max($0, parts[$1] > 0 ? (full[$1] + around) * sum / parts[$1] : 0) }
            if rest > 0 { whole = max(whole, others.reduce(0) { $0 + full[$1] + around } / rest) }
            whole = min(whole, available - indent - 1)
            for c in parts.indices where parts[c] > 0 { want[c] = max(least[c], whole * parts[c] / sum - around) }
            let left = whole * rest - others.reduce(0) { $0 + want[$1] + around }
            if left > 0 { for c in others { want[c] += left / CGFloat(others.count) } }
        } else {
            // What is left goes to long text.
            let left = room - want.reduce(0, +), more = zip(full, most).reduce(0) { $0 + $1.0 - $1.1 }
            if left > 0, more > 0 { for c in want.indices { want[c] += (full[c] - most[c]) * min(1, left / more) } }
        }
        let narrow = least.reduce(0, +), wide = want.reduce(0, +)
        // As wide as the text asks for if there is room, and in between if not.
        let part = wide <= room || wide <= narrow ? 1 : max(0, (room - narrow) / (wide - narrow))
        for c in widths.indices { widths[c] = (least[c] + (want[c] - least[c]) * part).rounded(.down) }
        for c in cells { c.block.setContentWidth(width(of: c.place), type: .absoluteValueType) }
        let sum = widths.reduce(indent + 1 + around * CGFloat(count), +)
        if isCentred { table.setWidth(indent + max(0, (available - sum) / 2).rounded(.down), type: .absoluteValueType, for: .margin, edge: .minX) }
        return sum
    }
}
