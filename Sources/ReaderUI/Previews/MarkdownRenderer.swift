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
    private var table: PageTable?, column = 0, cellPicture: CGFloat = 0, isMonoCell = false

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

    func write(_ parsed: AttributedString) {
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
            if inline.contains(.inlineHTML) { for piece in HTMLPiece.read(text) { write(piece) }; continue }
            if inline.contains(.softBreak), out.length == start { continue } // Below the title of a note.
            write(rest, inline, link: run.link, image: run.imageURL, lines: first...max(first, last))
        }
        finishBlock()
        if let table { finish(table) }
        finishNote()
        page.tables += tables.values
        page.text.setAttributedString(out)
    }

    private static func isHeader(_ run: AttributedString.Runs.Run) -> Bool { run.presentationIntent?.components.contains { $0.kind == .tableHeaderRow } == true }

    // MARK: Blocks

    /// Works out how a block looks from what it is inside of.
    private func begin(_ parts: [PresentationIntent.IntentType], _ text: String, isNote: Bool) {
        let before = inside, tableBefore = table
        let p = NSMutableParagraphStyle()
        p.lineSpacing = size * 0.25
        p.paragraphSpacing = size * 0.7
        p.alignment = alignments.last?.alignment ?? .natural
        inside = []; heading = 0; isQuote = false; isHeader = false; table = nil; cellPicture = 0; isMonoCell = false
        var indent: CGFloat = 0, isInList = false, ordered = false, now: Set<Int> = [], bullets: [(marker: String, indent: CGFloat, inside: [NSTextBlock])] = []
        // From the outside in.
        for (i, part) in parts.enumerated().reversed() {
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
        // A gap below what ends here. Where a quote goes on, its bar does too.
        if !groups.isSubset(of: now) {
            endSpacing()
            let gap = NSMutableParagraphStyle()
            gap.textBlocks = zip(before, inside).prefix { $0 === $1 && !($0 is NSTextTableBlock) }.map(\.0)
            out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size * 0.5), .paragraphStyle: gap]))
        }
        groups = now
        for b in bullets { writeBullet(b.marker, b.indent, b.inside) }

        if heading > 0 { p.paragraphSpacingBefore = out.length == 0 ? 0 : size * (heading < 3 ? 1 : 0.6); p.paragraphSpacing = size * 0.5 }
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

    private func finishBlock() {
        tags = []
        isPlain = false
        guard block != nil else { return }
        block = nil
        if let table {
            guard column < table.count else { return }
            table.measure(words.substring(from: start), column: column, isBold: isHeader, isMono: isMonoCell, picture: cellPicture)
        }
        if heading > 0 { addHeading(from: start, level: heading, line: line) }
        end()
    }
    /// Ends a line of the page.
    private func end() { out.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: size), .sourceLines: Markdown.pack(line, line)])) }

    /// The space below the last line of a box or a list isn't needed.
    private func endSpacing() {
        guard out.length > 0, case let last = words.paragraphRange(for: NSRange(location: out.length - 1, length: 0)),
              let p = (out.attribute(.paragraphStyle, at: last.location, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle, !p.textBlocks.isEmpty else { return }
        p.paragraphSpacing = 0
        out.addAttribute(.paragraphStyle, value: p, range: last)
    }

    private func addHeading(from: Int, level: Int, line: Int) {
        let title = words.substring(from: from).replacingOccurrences(of: "\u{2028}", with: " ").replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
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

    private func attachment(_ cell: PictureCell, _ attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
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
        if t.outer.isEmpty { t.outer = inside }
        guard n < t.count else { t.isCut = true; return }
        fill(t, to: row, n)
        inside.append(t.cell(row: row, column: n, isHeader: isHeader))
        (t.row, t.column) = (row, n + 1)
    }

    /// The parser leaves out empty cells. Without them, the last one before them would be stretched.
    private func fill(_ t: PageTable, to row: Int, _ column: Int = 0) {
        while (t.row, t.column) < (row, column) {
            if t.column < t.count {
                let p = NSMutableParagraphStyle()
                p.textBlocks = t.outer + [t.cell(row: t.row, column: t.column, isHeader: t.row == 0)]
                let empty = NSAttributedString(string: "\n", attributes: [.paragraphStyle: p, .font: NSFont.systemFont(ofSize: size), .sourceLines: Markdown.pack(line, line)])
                out.append(empty)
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
                p.textBlocks = [t.cell(row: row, column: column, isHeader: false)]
                p.lineSpacing = small * 0.2
                t.measure(text, column: column, isBold: false)
                out.append(NSAttributedString(string: text + "\n", attributes: [.font: NSFont.systemFont(ofSize: small, weight: column == 0 ? .medium : .regular), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: p,
                                                                                .sourceLines: Markdown.pack(s.line, s.line)]))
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
        var fontSize = heading > 0 ? size * [1.9, 1.5, 1.25, 1.1, 1, 1][min(heading, 6) - 1] : size
        if note != nil { fontSize = size * 0.9 }
        if isShifted { fontSize *= 0.75 }
        if isMono { isMonoCell = true }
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
        let text = isMono ? text : text.replacingOccurrences(of: "\n", with: "\u{2028}")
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

    /// Pictures in this folder are shown. Others are named, never downloaded: opening a file must not contact a server.
    private func writePicture(_ address: String, _ name: String, _ attributes: [NSAttributedString.Key: Any], width: String? = nil) {
        var attributes = attributes
        let path = address.prefix { $0 != "?" && $0 != "#" }
        if URL(string: address)?.scheme == nil, !address.hasPrefix("//"), let image = picture(path.removingPercentEncoding ?? String(path)), image.size.width > 0 {
            let cell = PictureCell(page: page)
            cell.picture = image
            cell.indent = style.headIndent
            if let width, let n = Double(width.filter { $0.isNumber || $0 == "." }), n > 0 { if width.hasSuffix("%") { cell.part = min(1, n / 100) } else { cell.wanted = n } }
            cellPicture = max(cellPicture, cell.wanted ?? image.size.width)
            image.accessibilityDescription = name.isEmpty ? path.split(separator: "/").last.map(String.init) : name
            attributes[.toolTip] = name.isEmpty ? nil : name.visible
            out.append(attachment(cell, attributes))
            return
        }
        attributes[.foregroundColor] = NSColor.secondaryLabelColor
        out.append(NSAttributedString(string: "[Image: \(name.isEmpty ? path.split(separator: "/").last.map(String.init) ?? "no name" : name)]", attributes: attributes))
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
        guard isPlain, out.length > start else { return }
        if heading > 0 { addHeading(from: start, level: heading, line: line) }
        end()
        start = out.length
    }

    private func write(_ piece: HTMLPiece) {
        let lines = line...line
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
            case "br": write("\n", lines: lines)
            case "img":
                writeImage(values, lines)
            case "td", "th":
                if out.length > start { write("   ", lines: lines) }
                tags.append((name, nil))
            default:
                if !["input", "source", "wbr", "hr"].contains(name) { tags.append((name, name == "a" ? values["href"].flatMap { URL(string: $0) } : nil)) }
            }
        case .close(let name):
            if isPlain, Self.blocks.contains(name) { endLine(); closeBlock(name) }
            if let i = tags.lastIndex(where: { $0.name == name }) { tags.remove(at: i) }
            if name == "kbd" { write("\u{200A}", lines: lines) } // Keeps two keys apart.
        }
    }

    private func writeImage(_ values: [String: String], _ lines: ClosedRange<Int>) {
        if let table, column >= table.count { return }
        var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size), .paragraphStyle: style, .sourceLines: Markdown.pack(lines.lowerBound, lines.upperBound)]
        if let link = tags.last(where: { $0.link != nil })?.link { attributes[.link] = link }
        writePicture(values["src"] ?? "", values["alt"] ?? "", attributes, width: values["width"])
    }

    private func openBlock(_ name: String, _ values: [String: String]) {
        let p = style.mutableCopy() as! NSMutableParagraphStyle
        let alignment: NSTextAlignment? = name == "center" ? .center : ["center": .center, "right": .right, "left": .left][values["align"]?.lowercased() ?? ""]
        if let alignment { alignments.append((name, alignment)); p.alignment = alignment }
        if name.count == 2, name.hasPrefix("h"), let level = Int(name.dropFirst()) { heading = level }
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
        if name.hasPrefix("h"), name.count == 2 { heading = 0 }
        if name == "ul" || name == "ol", !lists.isEmpty { lists.removeLast() }
        if let i = alignments.lastIndex(where: { $0.tag == name }) { alignments.remove(at: i) }
        let p = style.mutableCopy() as! NSMutableParagraphStyle
        p.alignment = alignments.last?.alignment ?? .natural
        if name == "li" { p.firstLineHeadIndent = 0; p.headIndent = 0 }
        style = p
    }
}
