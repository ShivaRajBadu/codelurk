import AppKit
import ReaderCore

extension PreviewType {
    static let markdown = PreviewType(["md", "markdown", "mdx"]) { input in
        guard let text = input.text, input.data.count <= Markdown.maxSize else { return nil }
        let page = Markdown.render(text, size: input.size) { link in
            guard let target = PreviewFiles.resolve(link, from: input.rel), let data = PreviewFiles.read(target, root: input.root) else { return nil }
            return Picture.decode(data)?.image ?? ((target as NSString).pathExtension.lowercased() == "svg" ? NSImage(data: data) : nil)
        }
        page?.layOut(width: FormattedView.column(input.width))
        return page
    } view: { FormattedView(host: $0) } show: { view, page, keep in view.show(page, keepPosition: keep) }
}

extension NSAttributedString.Key {
    /// The lines of the file that some text came from, as a number that `Markdown.lines` unpacks.
    static let sourceLines = NSAttributedString.Key("codelurk.lines")
}

/// Turns Markdown into formatted text, using the parser built into macOS.
enum Markdown {
    static let maxSize = 1_000_000
    static let maxDiagrams = 200
    static let maxColumns = 60

    static func render(_ source: SourceText, size: CGFloat, picture: @escaping (String) -> NSImage? = { _ in nil }) -> MarkdownPage? {
        let text = MarkdownText(source)
        var options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        options.appliesSourcePositionAttributes = true
        guard let parsed = try? AttributedString(markdown: text.body, options: options) else { return nil }
        let renderer = MarkdownRenderer(text, size: size, picture: picture)
        renderer.write(parsed)
        return renderer.page
    }

    static func pack(_ first: Int, _ last: Int) -> Int { first << 32 | last }
    static func lines(_ packed: Any?) -> ClosedRange<Int>? { (packed as? Int).map { $0 >> 32...max($0 >> 32, $0 & 0xFFFF_FFFF) } }

    private static let extensions = ["typescript": "ts", "javascript": "js", "python": "py", "rust": "rs", "shell": "sh", "bash": "sh", "console": "sh", "ruby": "rb", "golang": "go", "kotlin": "kt", "csharp": "cs", "c++": "cpp", "objc": "m"]

    /// Colours some code, which must be all there is in `s`.
    static func highlight(_ s: NSMutableAttributedString, hint: String?) {
        guard let hint = hint?.lowercased().split(separator: " ").first.map(String.init) else { return }
        if hint == "diff" || hint == "patch" { colourChanges(s); return }
        guard let language = Language.forFile("x." + (extensions[hint] ?? hint)), hint != "md", hint != "markdown" else { return }
        for t in Highlighter.tokens(SourceText(s.string), language) {
            let r = NSRange(location: Int(t.start), length: Int(t.length))
            if NSMaxRange(r) <= s.length { s.addAttribute(.foregroundColor, value: Theme.color(t.kind), range: r) }
        }
    }

    private static func colourChanges(_ s: NSMutableAttributedString) {
        let text = s.string as NSString
        var at = 0
        while at < text.length {
            let line = text.lineRange(for: NSRange(location: at, length: 0)), start = text.substring(with: NSRange(location: at, length: min(3, line.length)))
            if start.hasPrefix("@@") || start == "+++" || start == "---" { s.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: line) }
            else if start.hasPrefix("+") { s.addAttributes([.foregroundColor: Theme.added, .backgroundColor: Theme.addedRow], range: line) }
            else if start.hasPrefix("-") { s.addAttributes([.foregroundColor: Theme.removed, .backgroundColor: Theme.removedRow], range: line) }
            at = NSMaxRange(line)
        }
    }

    /// A box with code in it. `lines` are those of the file that it came from.
    static func code(_ code: String, hint: String?, size: CGFloat, indent: CGFloat, inside: [NSTextBlock], lines: ClosedRange<Int>) -> NSMutableAttributedString {
        let box = CodeBox()
        box.setContentWidth(100, type: .percentageValueType)
        box.setWidth(indent, type: .absoluteValueType, for: .margin, edge: .minX)
        box.setWidth(size * 0.7, type: .absoluteValueType, for: .padding)
        let p = NSMutableParagraphStyle()
        p.lineSpacing = size * 0.25
        p.textBlocks = inside + [box]
        var code = code
        while code.hasSuffix("\n") { code.removeLast() }
        let s = NSMutableAttributedString(string: code + "\n", attributes: [.font: NSFont.monospacedSystemFont(ofSize: size * 0.92, weight: .regular), .foregroundColor: Theme.text])
        highlight(s, hint: hint)
        s.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: s.length))
        let text = s.string as NSString
        var at = 0, line = lines.lowerBound
        while at < text.length {
            let r = text.lineRange(for: NSRange(location: at, length: 0))
            s.addAttribute(.sourceLines, value: pack(line, line), range: r)
            line = min(line + 1, lines.upperBound)
            at = NSMaxRange(r)
        }
        return s
    }

    /// The source of a diagram that can't be drawn, and what is wrong with it.
    static func broken(_ d: MarkdownPage.Diagram, _ problem: String, size: CGFloat) -> NSAttributedString {
        let s = code(d.source, hint: nil, size: size, indent: d.indent, inside: d.inside, lines: min(d.firstLine, d.lines.upperBound)...d.lines.upperBound)
        let bar = bar(Theme.removed, indent: d.indent, size: size), p = NSMutableParagraphStyle()
        p.textBlocks = d.inside + [bar]
        // The message points at a place in a line, so its letters must be equally wide.
        s.append(NSAttributedString(string: problem.trimmingCharacters(in: .newlines) + "\n", attributes: [.font: NSFont.monospacedSystemFont(ofSize: size * 0.85, weight: .regular), .foregroundColor: Theme.removed, .paragraphStyle: p,
                                                                                                          .sourceLines: pack(d.lines.lowerBound, d.lines.upperBound)]))
        return s
    }

    /// A part of the page with its own background or bar, as wide as what is around it.
    static func block(indent: CGFloat) -> NSTextBlock {
        let b = NSTextBlock()
        b.setContentWidth(100, type: .percentageValueType)
        if indent > 0 { b.setWidth(indent, type: .absoluteValueType, for: .margin, edge: .minX) }
        return b
    }
    static func bar(_ color: NSColor, indent: CGFloat, size: CGFloat) -> NSTextBlock {
        let b = block(indent: indent)
        b.setBorderColor(color, for: .minX)
        b.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
        b.setWidth(size * 0.9, type: .absoluteValueType, for: .padding, edge: .minX)
        for edge in [NSRectEdge.minY, .maxY] { b.setWidth(size * 0.2, type: .absoluteValueType, for: .padding, edge: edge) }
        return b
    }
}

/// The box around code. AppKit would also colour the space on its left, which belongs to the list it is in.
private final class CodeBox: NSTextBlock {
    override func drawBackground(withFrame frame: NSRect, in view: NSView?, characterRange: NSRange, layoutManager: NSLayoutManager) {
        let left = width(for: .margin, edge: .minX)
        Theme.codeBackground.setFill()
        NSRect(x: frame.minX + left, y: frame.minY, width: frame.width - left, height: frame.height).fill()
    }
}

/// A formatted page. Made and laid out off the main thread, and then handed to a text view.
final class MarkdownPage {
    struct Heading { let title: String, level: Int, line: Int }
    /// `lines` are those it takes in the file, and `firstLine` is the one its source starts on.
    struct Diagram { let source: String, lines: ClosedRange<Int>, firstLine: Int, indent: CGFloat, inside: [NSTextBlock]; var place: Int }

    let text = NSTextStorage(), layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
    let size: CGFloat
    var headings: [Heading] = []
    /// Where links within the page lead, by name.
    var parts: [String: Int] = [:]
    /// Diagrams that aren't drawn yet, in the order of the page.
    var waiting: [Diagram] = []
    var tables: [PageTable] = []
    private(set) var width: CGFloat = 0
    /// Some table is wider than the text around it.
    private var isWide = false

    init(size: CGFloat) { self.size = size }

    /// Fits the text to a width. Tables that can't be read that narrow stay wider, and the text around them doesn't.
    func layOut(width: CGFloat) {
        guard width != self.width else { return }
        if text.layoutManagers.isEmpty { text.addLayoutManager(layout); layout.addTextContainer(container) }
        let wasWide = isWide
        self.width = width
        // The text container keeps 5 points free on both sides.
        let widest = tables.map { $0.fit(width - 10) }.max() ?? 0
        isWide = widest > width - 10
        if isWide || wasWide { fitText(in: NSRange(location: 0, length: text.length)) }
        container.size = NSSize(width: isWide ? widest + 10 : width, height: CGFloat.greatestFiniteMagnitude)
        layout.invalidateLayout(forCharacterRange: NSRange(location: 0, length: text.length), actualCharacterRange: nil)
        layout.ensureLayout(for: container)
    }

    private func fitText(in range: NSRange) {
        text.beginEditing()
        text.enumerateAttribute(.paragraphStyle, in: range) { value, range, _ in
            guard let p = value as? NSParagraphStyle else { return }
            if let outer = p.textBlocks.first {
                if outer is NSTextTableBlock { return }
                let around = [.margin, .border, .padding].reduce(CGFloat(0)) { sum, layer in sum + [NSRectEdge.minX, .maxX].reduce(0) { $0 + outer.width(for: layer, edge: $1) } }
                if isWide { outer.setContentWidth(width - 10 - around, type: .absoluteValueType) } else { outer.setContentWidth(100, type: .percentageValueType) }
            } else {
                let m = p.mutableCopy() as! NSMutableParagraphStyle
                m.tailIndent = isWide ? width - 10 : 0
                text.addAttribute(.paragraphStyle, value: m, range: range)
            }
        }
        text.endEditing()
    }

    /// Puts something else in place of one character, and keeps everything that knows a place in the text right.
    func replace(at place: Int, with new: NSAttributedString) {
        // The new text ends its own line.
        let old = NSRange(location: place, length: min(2, text.length - place)), by = new.length - old.length
        text.replaceCharacters(in: old, with: new)
        if isWide { fitText(in: NSRange(location: place, length: new.length)) }
        for (name, at) in parts where at > place { parts[name] = at + by }
        for i in waiting.indices where waiting[i].place > place { waiting[i].place += by }
    }
}

/// How wide the columns of a table want to be.
final class PageTable {
    let table = NSTextTable(), indent: CGFloat, size: CGFloat
    private var cells: [[NSTextTableBlock]] = []
    /// The width of the longest word and of the longest text in each column.
    private var least: [CGFloat] = [], most: [CGFloat] = []
    /// What the table is in, such as a quote.
    var outer: [NSTextBlock] = []
    /// It has more columns than can be shown.
    var isCut = false
    /// The next cell to fill.
    var row = 0, column = 0
    var count: Int { least.count }

    init(columns: Int, indent: CGFloat, size: CGFloat) {
        self.indent = indent
        self.size = size
        table.numberOfColumns = columns
        if indent > 0 { table.setWidth(indent, type: .absoluteValueType, for: .margin, edge: .minX) }
        least = Array(repeating: size * 2, count: columns)
        most = least
        cells = Array(repeating: [], count: columns)
    }

    /// Lines are drawn by single edges. Borders that AppKit joins by itself crash it when a table is followed by a quote in a quote.
    func cell(row: Int, column: Int, isHeader: Bool) -> NSTextTableBlock {
        let b = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        b.setBorderColor(.separatorColor)
        b.setWidth(size * 0.45, type: .absoluteValueType, for: .padding)
        for edge in [NSRectEdge.minX, .minY] + (column == count - 1 ? [.maxX] : []) { b.setWidth(1, type: .absoluteValueType, for: .border, edge: edge) }
        if isHeader { b.backgroundColor = Theme.codeBackground }
        cells[column].append(b)
        return b
    }
    func finish() { for column in cells { column.last?.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY) } }

    /// A guess from the number of letters, which is close enough and much faster than measuring each.
    func measure(_ text: String, column: Int, isBold: Bool, isMono: Bool = false, picture: CGFloat = 0) {
        var word: CGFloat = 0, longest: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for c in text.unicodeScalars {
            if c == "\u{2028}" { widest = max(widest, line); line = 0; longest = max(longest, word); word = 0; continue }
            let w: CGFloat = c.value > 0x2E80 ? 1.05 : isMono ? 0.6 : "ilj.,:;|!'()[] tfr".unicodeScalars.contains(c) ? 0.33 : c.properties.isUppercase || c == "m" || c == "w" ? 0.85 : 0.62
            line += w
            // Paths and long names may break behind these signs.
            if c == " " || c == "-" || c == "/" || c.value > 0x2E80 { longest = max(longest, word + (c == " " ? 0 : w)); word = 0 } else { word += w }
        }
        // The text system keeps 5 points free on both sides.
        let scale = size * (isBold ? 1.06 : 1)
        least[column] = max(least[column], min(size * 14, max(longest, word) * scale + 10), min(picture + 10, size * 14))
        most[column] = max(most[column], min(size * 32, max(widest, line) * scale + 10), picture + 10)
    }

    /// Shares the width between the columns, and returns the width it takes.
    func fit(_ available: CGFloat) -> CGFloat {
        let around = size * 0.9 + 1, room = available - indent - 1 - around * CGFloat(count), narrow = least.reduce(0, +), wide = most.reduce(0, +)
        // As wide as the text asks for if there is room, and in between if not.
        let part = wide <= room || wide <= narrow ? 1 : max(0, (room - narrow) / (wide - narrow))
        var sum = indent + 1 + around * CGFloat(count)
        for i in 0..<count {
            let w = (least[i] + (most[i] - least[i]) * part).rounded(.down)
            for b in cells[i] { b.setContentWidth(w, type: .absoluteValueType) }
            sum += w
        }
        return sum
    }
}
