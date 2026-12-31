import AppKit
import ReaderCore

extension PreviewType {
    static let markdown = PreviewType(["md", "markdown", "mdx"]) { input in
        guard let text = input.text, input.data.count <= Markdown.maxSize else { return nil }
        return Markdown.render(String(decoding: text.units, as: UTF16.self), size: input.size) { link in
            guard let target = PreviewFiles.resolve(link, from: input.rel), let data = PreviewFiles.read(target, root: input.root) else { return nil }
            return Picture.decode(data)?.image ?? ((target as NSString).pathExtension.lowercased() == "svg" ? NSImage(data: data) : nil)
        }
    } view: { FormattedView(host: $0) } show: { view, page, keep in view.show(page, keepPosition: keep) }
}

/// Turns Markdown into formatted text, using the parser built into macOS.
enum Markdown {
    static let maxSize = 1_000_000

    static func render(_ source: String, size: CGFloat, picture: (String) -> NSImage? = { _ in nil }) -> NSAttributedString? {
        var body = source
        // Front matter is settings, not text.
        if body.hasPrefix("---\n"), let end = body.range(of: "\n---\n", range: body.index(body.startIndex, offsetBy: 3)..<body.endIndex) { body = String(body[end.upperBound...]) }
        guard let parsed = try? AttributedString(markdown: body, options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)) else { return nil }
        let out = NSMutableAttributedString()
        var lastBlock: Int?, group: Int?, tables: [Int: NSTextTable] = [:], started: Set<Int> = []
        var style = NSParagraphStyle.default, heading = 0, isCode = false, isQuote = false, codeHint: String?, codeStart = 0

        func finishBlock() {
            guard lastBlock != nil else { return }
            if isCode { highlight(out, from: codeStart, hint: codeHint) }
            out.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: size)]))
        }

        for run in parsed.runs {
            let parts = run.presentationIntent?.components ?? []
            let block = parts.first?.identity ?? 0
            var text = String(parsed[run.range].characters)
            if block != lastBlock {
                finishBlock()
                // Lists, tables and code need air after them, which paragraph spacing can't give them.
                let now = parts.last { c in switch c.kind { case .table, .codeBlock, .orderedList, .unorderedList: return true; default: return false } }?.identity
                if let group, group != now { out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size * 0.5)])) }
                group = now
                lastBlock = block
                let p = NSMutableParagraphStyle()
                p.lineSpacing = size * 0.25
                p.paragraphSpacing = size * 0.7
                heading = 0; isCode = false; isQuote = false; codeHint = nil
                var depth = 0, marker: String?, column: Int?, row = 0, table: (Int, Int)?, isHeader = false
                for (i, c) in parts.enumerated() {
                    switch c.kind {
                    case .header(let level): heading = level
                    case .codeBlock(let hint): isCode = true; codeHint = hint
                    case .blockQuote: isQuote = true
                    case .orderedList, .unorderedList: depth += 1
                    case .listItem(let n):
                        // Only the first paragraph of an item gets its bullet, and only the innermost item.
                        if marker == nil, depth == 0 {
                            var ordered = false
                            if i + 1 < parts.count, case .orderedList = parts[i + 1].kind { ordered = true }
                            marker = started.insert(c.identity).inserted ? (ordered ? "\(n)." : "•") : ""
                        }
                    case .thematicBreak: text = ""
                    case .tableCell(let n): column = n
                    case .tableRow(let n): row = n
                    case .tableHeaderRow: isHeader = true
                    case .table(let columns): table = (c.identity, columns.count)
                    default: break
                    }
                }
                if heading > 0 { p.paragraphSpacingBefore = size * (heading < 3 ? 1 : 0.6); p.paragraphSpacing = size * 0.5 }
                if depth > 0 {
                    let indent = CGFloat(depth) * size * 1.7
                    p.firstLineHeadIndent = indent - size * 1.4
                    p.headIndent = indent
                    p.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
                    p.paragraphSpacing = size * 0.3
                }
                if isQuote { p.firstLineHeadIndent += size * 1.2; p.headIndent += size * 1.2 }
                if isCode {
                    let b = NSTextBlock()
                    b.backgroundColor = Theme.codeBackground
                    b.setContentWidth(100, type: .percentageValueType)
                    b.setWidth(size * 0.7, type: .absoluteValueType, for: .padding)
                    p.textBlocks = [b]
                    p.paragraphSpacing = 0
                    while text.hasSuffix("\n") { text.removeLast() }
                }
                if let column, let (id, count) = table {
                    let t = tables[id] ?? { let t = NSTextTable(); t.numberOfColumns = max(1, count); t.collapsesBorders = true; t.setContentWidth(100, type: .percentageValueType); tables[id] = t; return t }()
                    let cell = NSTextTableBlock(table: t, startingRow: isHeader ? 0 : row, rowSpan: 1, startingColumn: column, columnSpan: 1)
                    cell.setBorderColor(.separatorColor)
                    cell.setWidth(1, type: .absoluteValueType, for: .border)
                    cell.setWidth(size * 0.45, type: .absoluteValueType, for: .padding)
                    if isHeader { cell.backgroundColor = Theme.codeBackground }
                    p.textBlocks = [cell]
                    p.paragraphSpacing = 0
                }
                if parts.contains(where: { $0.kind == .thematicBreak }) {
                    let b = NSTextBlock()
                    b.setContentWidth(100, type: .percentageValueType)
                    b.setBorderColor(.separatorColor)
                    b.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
                    p.textBlocks = [b]
                }
                style = p
                codeStart = out.length
                if let marker { out.append(NSAttributedString(string: marker + "\t", attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: p])) }
            } else if isCode { while text.hasSuffix("\n") { text.removeLast() } }

            let inline = run.inlinePresentationIntent ?? []
            var fontSize = size
            if heading > 0 { fontSize = size * [1.9, 1.5, 1.25, 1.1, 1, 1][min(heading, 6) - 1] }
            var font = isCode || inline.contains(.code) ? NSFont.monospacedSystemFont(ofSize: fontSize * 0.92, weight: .regular)
                : NSFont.systemFont(ofSize: fontSize, weight: heading > 0 || inline.contains(.stronglyEmphasized) ? .semibold : .regular)
            if inline.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: style, .foregroundColor: isQuote ? NSColor.secondaryLabelColor : Theme.text]
            if inline.contains(.code), !isCode { attributes[.backgroundColor] = Theme.codeBackground }
            if inline.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if inline.contains(.inlineHTML) || inline.contains(.blockHTML) { attributes[.foregroundColor] = NSColor.secondaryLabelColor }
            if let link = run.link { attributes[.link] = link }
            // Pictures in this folder are shown. Others are named, never downloaded: opening a file must not contact a server.
            if let url = run.imageURL, url.scheme == nil, let image = picture(url.path.removingPercentEncoding ?? url.path), image.size.width > 0 {
                let a = NSTextAttachment(), scale = min(1, 680 / image.size.width)
                a.image = image
                a.bounds = NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
                let s = NSMutableAttributedString(attachment: a)
                s.addAttributes([.paragraphStyle: style, .toolTip: text], range: NSRange(location: 0, length: s.length))
                out.append(s)
                continue
            }
            if run.imageURL != nil { text = "[Image: \(text)]"; attributes[.foregroundColor] = NSColor.secondaryLabelColor }
            if !isCode { text = text.replacingOccurrences(of: "\n", with: "\u{2028}") }
            out.append(NSAttributedString(string: text, attributes: attributes))
        }
        finishBlock()
        return out
    }

    private static let extensions = ["typescript": "ts", "javascript": "js", "python": "py", "rust": "rs", "shell": "sh", "bash": "sh", "console": "sh", "ruby": "rb", "golang": "go", "kotlin": "kt", "csharp": "cs", "c++": "cpp", "objc": "m"]

    private static func highlight(_ s: NSMutableAttributedString, from start: Int, hint: String?) {
        guard let hint = hint?.lowercased().split(separator: " ").first.map(String.init), let language = Language.forFile("x." + (extensions[hint] ?? hint)), hint != "md", hint != "markdown" else { return }
        let code = (s.string as NSString).substring(from: start)
        for t in Highlighter.tokens(SourceText(code), language) {
            let r = NSRange(location: start + Int(t.start), length: Int(t.length))
            if NSMaxRange(r) <= s.length { s.addAttribute(.foregroundColor, value: Theme.color(t.kind), range: r) }
        }
    }
}
