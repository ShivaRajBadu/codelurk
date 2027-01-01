import AppKit
import ReaderCore

/// Writes parsed Markdown into a page, one block after the other.
final class MarkdownRenderer {
    let page: MarkdownPage
    private let out = NSMutableAttributedString()
    /// The words written so far. Asking for `out.string` would copy them all, every time.
    private var words: NSMutableString { out.mutableString }
    private let source: MarkdownText, size: CGFloat, picture: (String) -> NSImage?
    private var names = HeadingNames()

    init(_ source: MarkdownText, size: CGFloat, picture: @escaping (String) -> NSImage?) {
        self.source = source
        self.size = size
        self.picture = picture
        page = MarkdownPage(size: size)
    }

    // The block being written
    private var block: Int?
    private var style = NSMutableParagraphStyle(), inside: [NSTextBlock] = []
    private var heading = 0, start = 0, line = 0
    private var isQuote = false, isHeader = false
    private var table: PageTable?, column = 0, cellPicture: CGFloat = 0

    // What spans several blocks
    private var tables: [Int: PageTable] = [:], quotes: [Int: NSTextBlock] = [:], begun: Set<Int> = []
    /// Lists, tables, code and quotes that need some air below them.
    private var groups: Set<Int> = []
    private var note: Int?
    private var diagrams = 0

    // HTML tags that are open. Those of a block end with it.
    private var tags: [(name: String, link: URL?)] = []
    private var alignments: [(tag: String, alignment: NSTextAlignment)] = []
    private var lists: [Int?] = []
    private var isPlain = false

    /// A table of HTML. Its cells can hold any other block, also those of Markdown.
    private final class OpenTable {
        let table: PageTable, rows: Int, style: NSParagraphStyle, groups: Set<Int>, lists: [Int?], alignments: Int
        /// The lists and quotes that the table itself is in.
        let around: Set<Int>
        var grid = TableGrid(most: Markdown.maxColumns)
        /// The cell that was begun last: what it is made of, where it starts, and whether it is a heading.
        var cell: [NSTextBlock], start = 0, isHeader = false
        var row: [String: String] = [:]

        init(_ table: PageTable, rows: Int, style: NSParagraphStyle, groups: Set<Int>, lists: [Int?], alignments: Int, around: Set<Int>) {
            (self.table, self.rows, self.style, self.groups, self.lists, self.alignments, self.around) = (table, rows, style, groups, lists, alignments, around)
            cell = table.outer
        }
    }
    /// Those that are open, from the outside in, and what is known about all that follow.
    private var open: [OpenTable] = [], known: ArraySlice<TableGrid> = []
    private var parts: [PresentationIntent.IntentType] = []
    /// A part of a table began or ended in the middle of a paragraph.
    private var isCut = false

    /// Pictures for the side that wait for the text beside them, and whether there are some above that nothing was put below yet.
    private var aside: [(text: NSMutableAttributedString, cell: PictureCell, isRight: Bool)] = [], isAside = false
    /// What an open `<picture>` has for a dark and for a light background.
    private var dark: String?, light: String?
    /// The last picture that is only for one of the two.
    private var half: (cell: PictureCell, isDark: Bool, end: Int)?

    func write(_ parsed: AttributedString) {
        // How many columns a table has is only known at its end, but needed from the start.
        if source.body.range(of: "<table", options: .caseInsensitive) != nil {
            known = TableGrid.all(in: parsed.runs.lazy.flatMap { Self.pieces($0, String(parsed[$0.range].characters)) }, most: Markdown.maxColumns)[...]
        }
        writeSettings()
        /// A paragraph right above a table: the line it starts on, and how many it has.
        var above: (start: Int, count: Int)?
        for run in parsed.runs {
            let parts = run.presentationIntent?.components ?? [], position = run.markdownSourcePosition
            let text = String(parsed[run.range].characters), inline = run.inlinePresentationIntent ?? []
            // Text outside of any block doesn't happen, but would otherwise run into the block before it.
            let id = parts.first?.identity ?? -1
            // The parser counts the lines of such a paragraph from 0, and gives the header of the table the line that the paragraph starts on.
            var shift = 0
            if let position {
                if id != block, position.startLine == 0 {
                    let next = parsed[run.range.upperBound...].runs.first { $0.presentationIntent?.components.first?.identity != parts.first?.identity }
                    above = (next.flatMap { Self.isHeader($0) ? $0.markdownSourcePosition?.startLine : nil } ?? 1, 0)
                } else if above != nil, id != block, !Self.isHeader(run) { above = nil }
                if let a = above { if Self.isHeader(run) { shift = a.count } else { shift = a.start; above = (a.start, max(a.count, position.endLine + 1)) } }
            }
            let first = position.map { source.sourceLine($0.startLine - 1 + shift) } ?? line
            // An end before the first letter of a line means the line above it.
            let last = position.map { source.sourceLine(max($0.startLine, $0.endColumn == 0 ? $0.endLine - 1 : $0.endLine) - 1 + shift) } ?? first
            if id != block || inline.contains(.blockHTML) { finishBlock() }
            line = first
            if !open.isEmpty, !inline.contains(.blockHTML), !inline.contains(.inlineHTML) || Self.isInTable(run) { take(HTMLPiece(kind: .text(text))) }
            if inline.contains(.blockHTML) {
                begin(parts, text, isNote: (position?.startLine ?? 0) > source.firstNoteLine)
                writeHTML(text)
                finishBlock()
                continue
            }
            var rest = text
            if id != block {
                begin(parts, text, isNote: (position?.startLine ?? 0) > source.firstNoteLine)
                block = id
                if let name = noteTitle(parts, text) { writeTitle(name, first); continue }
                if case .codeBlock(let hint)? = parts.first?.kind { writeCode(text, hint, first...max(first, last)); continue }
                if parts.first?.kind == .thematicBreak { rest = "" }
                rest = writeMarker(parts, rest)
                start = out.length
            }
            if inline.contains(.inlineHTML) { for piece in HTMLPiece.read(text) { write(piece, isInTable: Self.isInTable(run)) }; continue }
            if let link = run.link, run.imageURL == nil, let inner = content(of: run, text) {
                tags.append(("a", link))
                for r in inner.runs {
                    let part = String(inner[r.range].characters).replacingOccurrences(of: "\n", with: " "), now = (r.inlinePresentationIntent ?? []).union(inline)
                    if now.contains(.inlineHTML) { for piece in HTMLPiece.read(part) { write(piece, isInTable: true) } } else { write(part, now, image: r.imageURL, lines: first...max(first, last)) }
                }
                if let i = tags.lastIndex(where: { $0.name == "a" }) { tags.remove(at: i) }
                continue
            }
            if inline.contains(.softBreak), out.length == start { continue } // Below the title of a note.
            write(rest, inline, link: run.link, image: run.imageURL, lines: first...max(first, last))
        }
        finishBlock()
        if let table { finish(table) }
        while !open.isEmpty { endTable() }
        finishNote()
        clear()
        page.tables = (page.tables + tables.values).sorted { $0.depth < $1.depth }
        page.text.setAttributedString(out)
    }

    private static func isInTable(_ run: AttributedString.Runs.Run) -> Bool { run.presentationIntent?.components.contains { if case .table = $0.kind { return true }; return false } == true }
    /// The HTML in a run. Anything else is text to it.
    private static func pieces(_ run: AttributedString.Runs.Run, _ text: String) -> [HTMLPiece] {
        let inline = run.inlinePresentationIntent ?? []
        return inline.contains(.blockHTML) || inline.contains(.inlineHTML) && !isInTable(run) ? HTMLPiece.read(text) : [HTMLPiece(kind: .text(text))]
    }

    /// What is in a link, if that's more than plain text. The parser leaves only the letters of it, and drops pictures.
    private func content(of run: AttributedString.Runs.Run, _ text: String) -> AttributedString? {
        guard let p = run.markdownSourcePosition, p.startLine > 0, p.endLine <= lines.count, p.startLine <= p.endLine, p.endLine - p.startLine < 100 else { return nil }
        var inner = ""
        // If it begins or ends with code, its place leaves out the signs around that.
        let code = { (s: Substring.UTF8View) in s.prefix { $0 == 96 }.count }, before = lines[p.startLine - 1].prefix(max(0, p.startColumn - 1)).reversed().prefix { $0 == 96 }.count, after = code(lines[p.endLine - 1].dropFirst(max(0, p.endColumn)))
        for n in p.startLine...p.endLine {
            var line = lines[n - 1]
            if n == p.endLine { line = line.prefix(max(0, p.endColumn) + after) }
            // The signs of a quote go before each of its lines.
            if n == p.startLine { line = line.dropFirst(max(0, p.startColumn - 1) - before) } else { line = line.drop { $0 == 32 || $0 == 9 || $0 == 62 }; inner += "\n" }
            inner += String(Substring(line))
        }
        guard inner != text || inner.contains("<"), !inner.isEmpty else { return nil }
        // Pictures can have their address elsewhere in the file.
        var rest = inner[...], extra = ""
        while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
            rest = rest[rest.index(after: open)...]
            if open < close, let address = addresses[String(rest[..<close]).lowercased()] { extra += "\n[\(rest[..<close])]: \(address)" }
        }
        // A tag on a line of its own would become a block.
        guard let parsed = extra.isEmpty ? try? AttributedString(markdown: inner, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) : try? AttributedString(markdown: inner + "\n" + extra, options: .init(interpretedSyntax: .full)) else { return nil }
        // Where the place was wrong, the letters are others.
        return String(parsed.characters.filter { !$0.isWhitespace }) == text.filter { !$0.isWhitespace } ? parsed : nil
    }
    private lazy var lines = source.body.utf8.split(separator: 10, omittingEmptySubsequences: false)
    /// Addresses that are given below the text, as in `[name]: address`.
    private lazy var addresses: [String: String] = {
        var found: [String: String] = [:]
        for line in lines where line.first == 91 || line.first == 32 {
            let s = String(Substring(line)).trimmingCharacters(in: .whitespaces)
            guard s.hasPrefix("["), let end = s.range(of: "]:") else { continue }
            let name = s[s.index(after: s.startIndex)..<end.lowerBound].lowercased(), address = s[end.upperBound...].trimmingCharacters(in: .whitespaces)
            if found[name] == nil, !address.isEmpty { found[name] = address }
        }
        return found
    }()
    private static func isHeader(_ run: AttributedString.Runs.Run) -> Bool { run.presentationIntent?.components.contains { $0.kind == .tableHeaderRow } == true }

    // MARK: Blocks

    /// Works out how a block looks from what it is inside of.
    private func begin(_ parts: [PresentationIntent.IntentType], _ text: String, isNote: Bool) {
        let before = inside, tableBefore = table, around = open.last, base = around?.cell ?? []
        let p = NSMutableParagraphStyle()
        p.lineSpacing = size * 0.25
        p.paragraphSpacing = size * 0.7
        p.alignment = alignments.last?.alignment ?? .natural
        inside = base; heading = 0; isQuote = false; isHeader = around?.isHeader ?? false; table = nil; cellPicture = 0; isCut = false
        self.parts = parts
        var indent: CGFloat = 0, isInList = false, ordered = false, now: Set<Int> = [], bullets: [(marker: String, indent: CGFloat, inside: [NSTextBlock])] = []
        // From the outside in.
        for (i, part) in parts.enumerated().reversed() where around?.around.contains(part.identity) != true {
            switch part.kind {
            case .orderedList, .unorderedList:
                ordered = part.kind == .orderedList
                if !isInList { now.insert(part.identity) }
                isInList = true
                indent += size * 1.7
            case .listItem(let n):
                if isNote, i == parts.count - 2, note != n { finishNote(); note = n }
                let kind = i > 0 ? parts[i - 1].kind : .codeBlock(languageHint: nil) // An item without a paragraph holds HTML.
                // An item that starts with a list needs no bullet of its own. One that starts with a box gets it on a line above.
                if kind == .paragraph || kind == .orderedList || kind == .unorderedList { continue }
                if case .header = kind { continue }
                if begun.insert(part.identity).inserted { bullets.append((ordered ? "\(n)." : "•", indent, inside)) }
            case .blockQuote:
                let bar = quotes[part.identity] ?? Markdown.bar(noteKind(text)?.color ?? .tertiaryLabelColor, indent: indent, size: size)
                if quotes[part.identity] == nil, noteKind(text) != nil { begun.insert(part.identity) }
                quotes[part.identity] = bar
                inside.append(bar)
                now.insert(part.identity)
                isQuote = !begun.contains(part.identity)
                isInList = false
                indent = 0
            case .codeBlock: now.insert(part.identity)
            case .header(let level): heading = level
            case .table(let columns):
                now.insert(part.identity)
                table = tables[part.identity] ?? PageTable(columns: min(columns.count, Markdown.maxColumns), indent: indent, size: size)
                tables[part.identity] = table
                p.alignment = .natural
                if case .tableCell(let n)? = parts.first?.kind, n < columns.count { p.alignment = columns[n].alignment == .center ? .center : columns[n].alignment == .right ? .right : .natural }
                indent = 0
            default: break
            }
        }
        if let tableBefore, tableBefore !== table { finish(tableBefore) }
        switch parts.first?.kind {
        case .codeBlock, .thematicBreak: clear()
        default: if !inside.isEmpty || table != nil { clear() }
        }
        // A gap below what ends here. Where a quote goes on, its bar does too.
        if !groups.isSubset(of: now) {
            endSpacing()
            let gap = NSMutableParagraphStyle()
            gap.textBlocks = base + zip(before, inside).dropFirst(base.count).prefix { $0 === $1 && !($0 is NSTextTableBlock) }.map(\.0)
            writeGap(gap)
        }
        groups = now
        for b in bullets { writeBullet(b.marker, b.indent, b.inside) }

        if heading > 0 { spaceHeading(p) }
        if isInList {
            p.firstLineHeadIndent = indent - size * 1.4
            p.headIndent = indent
            p.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            p.paragraphSpacing = size * 0.3
        }
        if let table { beginCell(table, parts, p) }
        if parts.first?.kind == .thematicBreak {
            let rule = Markdown.block(indent: 0)
            rule.setBorderColor(.separatorColor)
            rule.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
            inside.append(rule)
        }
        p.textBlocks = inside
        style = p
        start = out.length
    }

    private func spaceHeading(_ p: NSMutableParagraphStyle) {
        p.paragraphSpacingBefore = out.length == (open.last?.start ?? 0) ? 0 : size * (heading < 3 ? 1 : 0.6)
        p.paragraphSpacing = size * 0.5
    }
    private func writeGap(_ p: NSParagraphStyle) { out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size * 0.5), .paragraphStyle: p])) }

    private func finishBlock() {
        tags = []
        isPlain = false
        guard block != nil else { return }
        block = nil
        if let table, column >= table.count { return }
        // What is left of a paragraph after a table that was in it, or after a picture for the side.
        if isCut || !aside.isEmpty, out.length == start { return }
        finishLine()
    }
    private func finishLine() {
        writeAside()
        // A break at the end of a line breaks nothing.
        if out.length > start, words.character(at: out.length - 1) == 0x2028 { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
        measure()
        if heading > 0 { addHeading(from: start, level: heading, line: line) }
        end()
    }
    /// Tells the table around a line how wide that wants to be.
    private func measure() {
        defer { cellPicture = 0 }
        if let table { table.measure(out, from: start, .init(row: 0, column: column), picture: cellPicture) }
        else if let t = open.last, let place = t.grid.cell { t.table.measure(out, from: start, place, picture: cellPicture, indent: style.headIndent) }
    }
    /// How big headings are, compared with text.
    private static let scales: [CGFloat] = [1.9, 1.5, 1.25, 1.1, 1, 1]
    /// Ends a line of the page.
    private func end(_ p: NSParagraphStyle? = nil) { out.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: p ?? style, .font: NSFont.systemFont(ofSize: size), .sourceLines: Markdown.pack(line, line)])) }

    /// The space below the last line of a box or a list isn't needed.
    private func endSpacing() {
        guard out.length > 0, case let last = words.paragraphRange(for: NSRange(location: out.length - 1, length: 0)),
              let p = (out.attribute(.paragraphStyle, at: last.location, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle, !p.textBlocks.isEmpty else { return }
        p.paragraphSpacing = 0
        out.addAttribute(.paragraphStyle, value: p, range: last)
    }

    private func addHeading(from: Int, level: Int, line: Int) {
        let text = NSMutableString(string: words.substring(from: from))
        out.enumerateAttribute(.isMissing, in: NSRange(location: from, length: out.length - from), options: .reverse) { value, range, _ in if value != nil { text.deleteCharacters(in: NSRange(location: range.location - from, length: range.length)) } }
        let title = (text as String).replacingOccurrences(of: "\u{2028}", with: " ").replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        page.headings.append(.init(title: title, level: level, line: line))
        addPart(names.name(for: title), at: from)
    }
    private func addPart(_ name: String, at: Int) { if page.parts[name] == nil { page.parts[name] = at } }

    // MARK: Lists, notes and footnotes

    /// Writes the bullet, number or box of a list item, and returns what is left of its text.
    private func writeMarker(_ parts: [PresentationIntent.IntentType], _ text: String) -> String {
        guard parts.count > 2, case .listItem(let n) = parts[1].kind else { return text }
        var marker = "", text = text
        if begun.insert(parts[1].identity).inserted {
            marker = parts[2].kind == .orderedList ? "\(n)." : "•"
            for (sign, box) in [("[ ] ", "☐"), ("[x] ", "☑"), ("[X] ", "☑")] where text.hasPrefix(sign) { marker = box; text.removeFirst(4) }
            if note == n, let note { addPart("fn:\(note)", at: out.length) }
        }
        out.append(NSAttributedString(string: marker + "\t", attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style, .sourceLines: Markdown.pack(line, line)]))
        return text
    }
    private func writeBullet(_ marker: String, _ indent: CGFloat, _ inside: [NSTextBlock]) {
        let p = NSMutableParagraphStyle()
        p.firstLineHeadIndent = indent - size * 1.4
        p.textBlocks = inside
        out.append(NSAttributedString(string: marker + "\n", attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: p, .sourceLines: Markdown.pack(line, line)]))
    }

    /// The way back to the text, behind the footnote that ends here.
    private func finishNote() {
        guard let note, out.length > 1 else { return }
        var attributes = out.attributes(at: out.length - 1, effectiveRange: nil)
        attributes[.link] = URL(string: "#fnref:\(note)")
        attributes[.toolTip] = "Back to the text"
        out.insert(NSAttributedString(string: "↩", attributes: attributes), at: out.length - 1)
        attributes[.link] = nil
        out.insert(NSAttributedString(string: " ", attributes: attributes), at: out.length - 2)
        self.note = nil
    }

    private static let noteKinds: [String: (title: String, color: NSColor)] = [
        "[!note]": ("Note", Theme.color(.function)), "[!tip]": ("Tip", Theme.added), "[!important]": ("Important", Theme.color(.keyword)),
        "[!warning]": ("Warning", Theme.modified), "[!caution]": ("Caution", Theme.removed),
    ]
    private func noteKind(_ text: String) -> (title: String, color: NSColor)? { text.count < 16 ? Self.noteKinds[text.trimmingCharacters(in: .whitespaces).lowercased()] : nil }
    private func noteTitle(_ parts: [PresentationIntent.IntentType], _ text: String) -> (title: String, color: NSColor)? {
        guard parts.count > 1, parts[0].kind == .paragraph, parts[1].kind == .blockQuote, begun.contains(parts[1].identity) else { return nil }
        return noteKind(text)
    }
    private func writeTitle(_ kind: (title: String, color: NSColor), _ line: Int) {
        let p = style.mutableCopy() as! NSMutableParagraphStyle
        p.paragraphSpacing = size * 0.3
        out.append(NSAttributedString(string: kind.title + "\n", attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: kind.color, .paragraphStyle: p, .sourceLines: Markdown.pack(line, line)]))
        start = out.length
    }

    // MARK: Code and diagrams

    private func writeCode(_ text: String, _ hint: String?, _ lines: ClosedRange<Int>) {
        // The first line of a block between fences is the fence itself.
        let isFenced = lines.count > text.split(separator: "\n", omittingEmptySubsequences: false).count - 1, indent = style.headIndent
        block = nil
        defer { start = out.length }
        if let t = open.last, let place = t.grid.cell {
            let longest = text.split(separator: "\n").reduce(0) { max($0, $1.count) }, isDiagram = hint?.lowercased().hasPrefix("mermaid") == true
            let width = isDiagram ? size * 28 : CGFloat(longest) * size * 0.56 + size * 1.5 + 10
            t.table.need(place, least: indent + min(size * 14, width), most: indent + width)
        }
        guard hint?.lowercased().split(separator: " ").first == "mermaid" else {
            out.append(Markdown.code(text, hint: hint, size: size, indent: indent, inside: inside, lines: min(lines.lowerBound + (isFenced ? 1 : 0), lines.upperBound)...lines.upperBound))
            return
        }
        diagrams += 1
        var d = MarkdownPage.Diagram(source: text, lines: lines, firstLine: lines.lowerBound + 1, indent: indent, inside: inside, place: out.length)
        guard diagrams <= Markdown.maxDiagrams else {
            out.append(Markdown.code(text, hint: nil, size: size, indent: indent, inside: inside, lines: min(lines.lowerBound + 1, lines.upperBound)...lines.upperBound))
            if diagrams == Markdown.maxDiagrams + 1 { writeRemark("Only the first \(Markdown.maxDiagrams) diagrams of a page are drawn.", inside) }
            return
        }
        let cell = PictureCell(page: page), known = Mermaid.known(text)
        if case .problem(let message)? = known { out.append(Markdown.broken(d, message, size: size)); return }
        if case .picture(let image)? = known { cell.picture = image }
        let p = style.mutableCopy() as! NSMutableParagraphStyle
        p.firstLineHeadIndent = indent
        p.paragraphSpacing = 0
        out.append(attachment(cell, [.paragraphStyle: p, .sourceLines: Markdown.pack(lines.lowerBound, lines.upperBound)]))
        out.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: p, .sourceLines: Markdown.pack(lines.lowerBound, lines.upperBound)]))
        if known == nil { d.place = out.length - 2; page.waiting.append(d) }
    }

    private func attachment(_ cell: PictureCell, _ attributes: [NSAttributedString.Key: Any]) -> NSMutableAttributedString {
        let a = NSTextAttachment()
        a.attachmentCell = cell
        let s = NSMutableAttributedString(attachment: a)
        s.addAttributes(attributes, range: NSRange(location: 0, length: s.length))
        return s
    }

    /// Something the app says, rather than the file.
    private func writeRemark(_ text: String, _ inside: [NSTextBlock]) {
        let p = NSMutableParagraphStyle()
        p.paragraphSpacing = size * 0.7
        p.textBlocks = inside
        out.append(NSAttributedString(string: text + "\n", attributes: [.font: NSFont.systemFont(ofSize: size * 0.85), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: p, .sourceLines: Markdown.pack(line, line)]))
    }

    // MARK: Tables

    private func beginCell(_ t: PageTable, _ parts: [PresentationIntent.IntentType], _ p: NSMutableParagraphStyle) {
        p.paragraphSpacing = 0
        p.firstLineHeadIndent = 0
        p.headIndent = 0
        guard parts.count > 1, case .tableCell(let n) = parts[0].kind else { return }
        var row = 0
        if case .tableRow(let r) = parts[1].kind { row = r } else { isHeader = true }
        column = n
        if t.outer.isEmpty { makeRoom(); t.outer = inside; t.parent = open.last.flatMap { o in o.grid.cell.map { (o.table, $0) } } }
        guard n < t.count else { t.isCut = true; return }
        fill(t, to: row, n)
        inside.append(t.cell(.init(row: row, column: n), isHeader: isHeader))
        (t.row, t.column) = (row, n + 1)
    }

    /// The parser leaves out empty cells. Without them, the last one before them would be stretched.
    private func fill(_ t: PageTable, to row: Int, _ column: Int = 0) {
        while (t.row, t.column) < (row, column) {
            if t.column < t.count {
                let p = NSMutableParagraphStyle()
                p.textBlocks = t.outer + [t.cell(.init(row: t.row, column: t.column), isHeader: t.row == 0)]
                end(p)
                t.column += 1
            } else { (t.row, t.column) = (t.row + 1, 0) }
        }
    }

    private func finish(_ t: PageTable) {
        fill(t, to: t.row + 1)
        t.finish()
        if t.isCut { writeRemark("Only the first \(Markdown.maxColumns) columns are shown. Choose Show Source to see them all.", t.outer) }
    }

    /// Front matter, as a small quiet table on top. In skills, agents and rules it says what the file is for.
    private func writeSettings() {
        guard !source.settings.isEmpty else { return }
        let small = size * 0.88, t = PageTable(columns: 2, indent: 0, size: small)
        for (row, s) in source.settings.enumerated() {
            for (column, text) in [s.name, s.value.replacingOccurrences(of: "\n", with: "\u{2028}")].enumerated() {
                let p = NSMutableParagraphStyle()
                p.textBlocks = [t.cell(.init(row: row, column: column))]
                p.lineSpacing = small * 0.2
                let start = out.length
                out.append(NSAttributedString(string: text + "\n", attributes: [.font: NSFont.systemFont(ofSize: small, weight: column == 0 ? .medium : .regular), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: p,
                                                                                .sourceLines: Markdown.pack(s.line, s.line)]))
                t.measure(out, from: start, .init(row: row, column: column))
            }
        }
        t.finish()
        page.tables.append(t)
        out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size * 0.5)]))
    }

    // MARK: Words

    private func write(_ text: String, _ inline: InlinePresentationIntent = [], link: URL? = nil, image: URL? = nil, lines: ClosedRange<Int>) {
        func has(_ names: String...) -> Bool { tags.contains { names.contains($0.name) } }
        if has("script", "style") { return }
        if let table, column >= table.count { return }
        let isMono = inline.contains(.code) || has("code", "kbd", "samp", "tt", "pre"), isShifted = has("sub", "sup")
        var fontSize = heading > 0 ? size * Self.scales[min(heading, 6) - 1] : size
        if note != nil { fontSize = size * 0.9 }
        if isShifted { fontSize *= 0.75 }
        var font = isMono ? NSFont.monospacedSystemFont(ofSize: fontSize * 0.92, weight: isHeader ? .semibold : .regular)
            : NSFont.systemFont(ofSize: fontSize, weight: heading > 0 || isHeader || inline.contains(.stronglyEmphasized) || has("b", "strong", "th", "summary", "dt") ? .semibold : .regular)
        if inline.contains(.emphasized) || has("i", "em", "cite", "var", "dfn") { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: style, .foregroundColor: isQuote || note != nil ? NSColor.secondaryLabelColor : Theme.text, .sourceLines: Markdown.pack(lines.lowerBound, lines.upperBound)]
        if isMono, !has("pre") { attributes[.backgroundColor] = Theme.codeBackground }
        if inline.contains(.strikethrough) || has("s", "del", "strike") { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if has("u", "ins") { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if isShifted { attributes[.baselineOffset] = has("sub") ? -fontSize * 0.2 : fontSize * 0.45 }
        if let link = link ?? tags.last(where: { $0.link != nil })?.link { attributes[.link] = link }

        if let image { writePicture(image.relativeString, text, attributes); return }
        if !aside.isEmpty {
            // A line doesn’t begin with a space, and there is nothing else on it yet.
            let text = out.length == start ? String(text.drop(while: \.isWhitespace)) : text
            if text.allSatisfy(\.isWhitespace) { if out.length == start { return } } else { writeAside(); write(text, inline, link: link, lines: lines); return }
        }
        let text = isMono ? text : text.replacingOccurrences(of: "\n", with: "\u{2028}")
        if attributes[.backgroundColor] != nil { spread(fontSize * 0.2); defer { spread(fontSize * 0.2) }; out.append(NSAttributedString(string: text, attributes: attributes)); return }
        guard !isMono, !source.notes.isEmpty, text.contains("[^") else { out.append(NSAttributedString(string: text, attributes: attributes)); return }
        // Footnotes become small numbers.
        var rest = text[...]
        while let open = rest.range(of: "[^"), let close = rest[open.upperBound...].firstIndex(of: "]") {
            guard let number = source.notes[String(rest[open.upperBound..<close])] else { out.append(NSAttributedString(string: String(rest[...close]), attributes: attributes)); rest = rest[rest.index(after: close)...]; continue }
            out.append(NSAttributedString(string: String(rest[..<open.lowerBound]), attributes: attributes))
            addPart("fnref:\(number)", at: out.length)
            var small = attributes
            small[.font] = NSFont.systemFont(ofSize: fontSize * 0.75)
            small[.baselineOffset] = fontSize * 0.35
            small[.link] = URL(string: "#fn:\(number)")
            out.append(NSAttributedString(string: "\(number)", attributes: small))
            rest = rest[rest.index(after: close)...]
        }
        out.append(NSAttributedString(string: String(rest), attributes: attributes))
    }

    /// Leaves some room behind the last letter, for the edge of a box.
    private func spread(_ width: CGFloat) {
        guard out.length > start, words.character(at: out.length - 1) != 0x2028 else { return }
        out.addAttribute(.kern, value: width, range: NSRange(location: out.length - 1, length: 1))
    }

    /// Pictures in this folder are shown. Others are named, never downloaded: opening a file must not contact a server.
    private func writePicture(_ address: String, _ name: String, _ attributes: [NSAttributedString.Key: Any], width: String? = nil, height: String? = nil, side: String? = nil) {
        var attributes = attributes
        let path = address.prefix { $0 != "?" && $0 != "#" }, name = name == MarkdownText.noName ? "" : name
        /// GitHub shows some only on a light or only on a dark background.
        let isDark = address.hasSuffix("#gh-dark-mode-only"), isHalf = isDark || address.hasSuffix("#gh-light-mode-only")
        if let image = find(address) {
            if isHalf, let other = half, other.isDark != isDark, words.substring(from: other.end).allSatisfy(\.isWhitespace) {
                other.cell.dark = isDark ? image : other.cell.picture
                if !isDark { other.cell.picture = image }
                half = nil
                return
            }
            let cell = PictureCell(page: page)
            cell.picture = image
            cell.dark = dark.flatMap(find)
            cell.indent = style.headIndent
            func number(_ s: String?) -> CGFloat? { s.flatMap { Double($0.filter { $0.isNumber || $0 == "." }) }.flatMap { $0 > 0 ? min($0, 20_000) : nil } }
            let size = image.size, wide = number(width), high = height?.contains("%") == true ? nil : number(height)
            if let wide, width?.contains("%") == true { cell.part = min(1, wide / 100) }
            else if wide != nil || high != nil { cell.wanted = NSSize(width: wide ?? high! * size.width / max(size.height, 1), height: high ?? wide! * size.height / size.width) }
            image.accessibilityDescription = name.isEmpty ? path.split(separator: "/").last.map(String.init) : name
            attributes[.toolTip] = name.isEmpty ? nil : name.visible
            if let side = side?.lowercased(), side == "left" || side == "right", open.isEmpty, inside.isEmpty, page.container.sides.count + aside.count < PageContainer.most {
                cell.isAside = true
                aside.append((attachment(cell, attributes), cell, side == "right"))
                return
            }
            let whole = cell.wanted?.width ?? size.width
            cellPicture = max(cellPicture, whole)
            // A big one wouldn't be as big beside another.
            if (cell.part ?? 0) > 0.5 || whole > self.size * 25, out.length == start { clear() }
            writeAside()
            out.append(attachment(cell, attributes))
            if isHalf { half = (cell, isDark, out.length) }
            return
        }
        // The other one of two is named, and a badge without a name says nothing.
        if isDark || name.isEmpty && attributes[.link] != nil { return }
        writeAside()
        attributes[.isMissing] = true
        attributes[.foregroundColor] = NSColor.secondaryLabelColor
        out.append(NSAttributedString(string: "[Image: \(name.isEmpty ? path.split(separator: "/").last.map(String.init) ?? "no name" : name)]", attributes: attributes))
    }

    /// Reads a picture in this folder.
    private func find(_ address: String) -> NSImage? {
        let path = address.prefix { $0 != "?" && $0 != "#" }
        guard URL(string: address)?.scheme == nil, !address.hasPrefix("//"), let image = picture(path.removingPercentEncoding ?? String(path)), image.size.width > 0 else { return nil }
        return image
    }

    /// Puts the pictures for the side into the line that was begun. The text flows around them from there.
    private func writeAside() {
        guard !aside.isEmpty else { return }
        let line = words.paragraphRange(for: NSRange(location: out.length, length: 0)).location
        write(aside, from: out.length - line < 60 ? line : out.length, style)
    }
    private func write(_ some: [(text: NSMutableAttributedString, cell: PictureCell, isRight: Bool)], from line: Int, _ style: NSParagraphStyle) {
        for s in some {
            s.text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: s.text.length))
            page.container.add(s.cell, isRight: s.isRight, at: out.length, from: line)
            out.append(s.text)
        }
        aside = []
        isAside = true
    }
    /// What comes next begins below the pictures at the side.
    private func clear() {
        guard isAside || !aside.isEmpty else { return }
        let p = NSMutableParagraphStyle(), at = out.length
        write(aside, from: at, p)
        page.container.end(at: at)
        out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 1), .paragraphStyle: p, .sourceLines: Markdown.pack(line, line)]))
        isAside = false
        start = out.length
    }

    // MARK: HTML

    private static let blocks: Set<String> = ["p", "div", "center", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "table", "tr", "details", "summary", "blockquote", "section", "article", "header", "footer", "main", "nav", "dl", "dt", "dd", "pre", "hr", "figure", "figcaption"]

    private func writeHTML(_ text: String) {
        isPlain = true // Marks that lines are ended here, and not by the parser.
        let base = line
        for piece in HTMLPiece.read(text) {
            line = min(base + piece.line, source.lineCount - 1)
            write(piece)
        }
        endLine()
        lists = []
        heading = 0
    }
    /// Ends the line in a block of HTML, if there is something on it.
    private func endLine() {
        guard out.length > start else { return }
        finishLine()
        start = out.length
    }

    private func write(_ piece: HTMLPiece, isInTable: Bool = false) {
        let lines = line...line
        if !isInTable, take(piece) { return }
        switch piece.kind {
        case .text(let s):
            guard isPlain, !tags.contains(where: { $0.name == "pre" }) else { write(s, lines: lines); return }
            // Line breaks and several spaces count as one space.
            let isAtStart = out.length == start || words.character(at: out.length - 1) == 0x2028
            var text = s.split { $0 == " " || $0 == "\n" || $0 == "\t" }.joined(separator: " ")
            if s.first?.isWhitespace == true, !isAtStart, words.character(at: out.length - 1) != 32 { text = " " + text }
            if s.last?.isWhitespace == true, !text.isEmpty, text != " " { text += " " }
            if !text.isEmpty { write(text, lines: lines) }
        case .open(let name, let values):
            if isPlain, Self.blocks.contains(name) { endLine(); openBlock(name, values) }
            for key in ["id", "name"] { if let part = values[key], !part.isEmpty, key == "id" || name == "a" { addPart(part.lowercased(), at: out.length) } }
            switch name {
            case "br":
                if values["clear"] != nil, isAside || !aside.isEmpty, open.isEmpty, inside.isEmpty { endLine(); clear() } else { write("\n", lines: lines) }
            case "source":
                let first = values["srcset"]?.split { $0 == " " || $0 == "," }.first.map(String.init), media = values["media"] ?? ""
                if media.contains("dark") { dark = first } else if media.contains("light") { light = first }
            case "img":
                writeImage(values, lines)
            case "td", "th":
                if out.length > start { write("   ", lines: lines) }
                tags.append((name, nil))
            default:
                if !["input", "wbr", "hr"].contains(name) { tags.append((name, name == "a" ? values["href"].flatMap { URL(string: $0) } : nil)) }
            }
        case .close(let name):
            if isPlain, Self.blocks.contains(name) { endLine(); closeBlock(name) }
            if let i = tags.lastIndex(where: { $0.name == name }) { tags.remove(at: i) }
            if name == "picture" { dark = nil; light = nil }
            if name == "kbd" { write("\u{200A}", lines: lines) } // Keeps two keys apart.
        }
    }

    private func writeImage(_ values: [String: String], _ lines: ClosedRange<Int>) {
        if let table, column >= table.count { return }
        var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size), .paragraphStyle: style, .sourceLines: Markdown.pack(lines.lowerBound, lines.upperBound)]
        if let link = tags.last(where: { $0.link != nil })?.link { attributes[.link] = link }
        writePicture(light ?? values["src"] ?? "", values["alt"] ?? "", attributes, width: values["width"], height: values["height"], side: values["align"])
    }

    private func openBlock(_ name: String, _ values: [String: String]) {
        let p = style.mutableCopy() as! NSMutableParagraphStyle
        let alignment = name == "center" ? .center : Self.alignment(values["align"])
        if let alignment { alignments.append((name, alignment)); p.alignment = alignment }
        if name.count == 2, name.hasPrefix("h"), let level = Int(name.dropFirst()) { heading = level; spaceHeading(p) }
        switch name {
        case "ul": lists.append(nil)
        case "ol": lists.append(0)
        case "li":
            let indent = CGFloat(max(1, lists.count)) * size * 1.7
            p.firstLineHeadIndent = indent - size * 1.4
            p.headIndent = indent
            p.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        default: break
        }
        style = p
        if name == "li" {
            var marker = "•"
            if let n = lists.last, let n { marker = "\(n + 1)."; lists[lists.count - 1] = n + 1 }
            write(marker + "\t", lines: line...line)
            start = out.length // So a paragraph in the item stays on its line.
        }
        if name == "hr" {
            if open.isEmpty { clear() }
            let rule = Markdown.block(indent: 0)
            rule.setBorderColor(.separatorColor)
            rule.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
            p.textBlocks += [rule]
            end()
            start = out.length
            style = p.mutableCopy() as! NSMutableParagraphStyle
            style.textBlocks = inside
        }
    }
    private func closeBlock(_ name: String) {
        let endsHeading = name.hasPrefix("h") && name.count == 2
        if endsHeading { heading = 0 }
        if name == "ul" || name == "ol", !lists.isEmpty { lists.removeLast() }
        if let i = alignments.lastIndex(where: { $0.tag == name }) { alignments.remove(at: i) }
        let p = style.mutableCopy() as! NSMutableParagraphStyle
        p.alignment = alignments.last?.alignment ?? .natural
        if name == "li" { p.firstLineHeadIndent = 0; p.headIndent = 0 }
        if endsHeading { p.paragraphSpacingBefore = 0; p.paragraphSpacing = size * 0.7 }
        style = p
    }

    // MARK: Tables in HTML

    /// Does what some HTML means for the table it is in. Returns whether that was all it is for.
    @discardableResult
    private func take(_ piece: HTMLPiece) -> Bool {
        guard let step = TableGrid.Step(piece, in: open.last?.grid) else { return false }
        endLine()
        isCut = true
        var values: [String: String] = [:], isHeader = false, isTag = true
        switch piece.kind {
        case .open(let name, let v): values = v; isHeader = name == "th"; isTag = name != "img"
        case .text: isTag = false
        case .close: break
        }
        switch step {
        case .table(let endsLast): if endsLast { endTable() }; beginTable(values)
        case .row: endRow(); open.last!.row = values
        case .cell(let columns, let rows): endCell(); beginCell(open.last!, columns, rows, isTag ? values : [:], isHeader)
        case .endCell: endCell()
        case .endRow: endRow()
        case .endTable: endTable()
        }
        if let id = values["id"], !id.isEmpty, isTag { addPart(id.lowercased(), at: out.length) }
        return isTag
    }

    private func beginTable(_ values: [String: String]) {
        if open.isEmpty { clear() }
        makeRoom()
        let shape = known.popFirst() ?? TableGrid(most: 1), t = PageTable(columns: max(1, shape.columns), indent: style.headIndent, size: size)
        t.outer = inside
        t.parent = open.last.flatMap { o in o.grid.cell.map { (o.table, $0) } }
        t.isCentred = values["align"]?.lowercased() == "center" || alignments.last?.alignment == .center
        open.append(OpenTable(t, rows: shape.rows, style: style.copy() as! NSParagraphStyle, groups: groups, lists: lists, alignments: alignments.count, around: Set(parts.map(\.identity)).union(open.last?.around ?? [])))
        lists = []
    }

    private func beginCell(_ t: OpenTable, _ columns: Int, _ rows: Int, _ values: [String: String], _ isHead: Bool) {
        if var place = t.grid.open(columns: columns, rows: rows) {
            place.rows = max(1, min(place.rows, t.rows - place.row))
            let block = t.table.cell(place, isHeader: isHead)
            switch (values["valign"] ?? t.row["valign"])?.lowercased() {
            case "top", "baseline": block.verticalAlignment = .topAlignment
            case "bottom": block.verticalAlignment = .bottomAlignment
            default: block.verticalAlignment = .middleAlignment
            }
            t.isHeader = isHead
            t.cell = t.table.outer + [block]
            t.start = out.length
            if let width = values["width"] { t.table.ask(width, place) }
        }
        if let a = Self.alignment(values["align"] ?? t.row["align"]) ?? (isHead ? .center : nil) { alignments.append(("td", a)) }
        isHeader = t.isHeader
        inside = t.cell
        groups = []
        let p = NSMutableParagraphStyle()
        p.lineSpacing = size * 0.25
        p.paragraphSpacing = size * 0.7
        p.alignment = alignments.last?.alignment ?? .natural
        p.textBlocks = inside
        style = p
        start = out.length
    }
    /// AppKit puts a table that is the first thing in a cell too low, by its own edge. So a flat line comes before it.
    private func makeRoom() {
        guard let t = open.last, t.grid.cell != nil, out.length == t.start else { return }
        let p = NSMutableParagraphStyle()
        p.textBlocks = t.cell
        out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 1), .paragraphStyle: p, .sourceLines: Markdown.pack(line, line)]))
        start = out.length
    }
    private func endCell() {
        guard let t = open.last, t.grid.cell != nil else { return }
        // Every cell has a line, even an empty one.
        if out.length == t.start { end() }
        // The gap below a table isn't needed at the end of a cell.
        if let gap, gap == out.length - 1 { out.addAttribute(.font, value: NSFont.systemFont(ofSize: 1), range: NSRange(location: gap, length: 1)) }
        endSpacing()
        t.grid.close()
        leave(t)
    }
    private func endRow() {
        endCell()
        guard let t = open.last else { return }
        for place in t.grid.endRow(of: t.table.count) {
            let p = NSMutableParagraphStyle()
            p.textBlocks = t.table.outer + [t.table.cell(place)]
            end(p)
        }
        t.row = [:]
        start = out.length
    }
    private func endTable() {
        endRow()
        let t = open.removeLast()
        leave(t)
        groups = t.groups
        lists = t.lists
        isHeader = open.last?.isHeader ?? false
        guard t.grid.rows > 0 else { return }
        t.table.finish()
        page.tables.append(t.table)
        let gap = NSMutableParagraphStyle()
        gap.textBlocks = inside
        writeGap(gap)
        self.gap = out.length - 1
        start = out.length
    }
    /// Where the last table of HTML has the gap below it.
    private var gap: Int?
    /// Goes on beside the cells of a table.
    private func leave(_ t: OpenTable) {
        if alignments.count > t.alignments { alignments.removeLast(alignments.count - t.alignments) }
        lists = []
        groups = []
        heading = 0
        isHeader = false
        inside = t.table.outer
        style = t.style.mutableCopy() as! NSMutableParagraphStyle
        start = out.length
    }
    private static func alignment(_ name: String?) -> NSTextAlignment? { ["center": .center, "right": .right, "left": .left][name?.lowercased() ?? ""] }
}
