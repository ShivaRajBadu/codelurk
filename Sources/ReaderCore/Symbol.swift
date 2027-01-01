/// Something a file declares. Found from keywords and shapes rather than a full parser, so it is fast,
/// works in every supported language, and can miss unusual code.
public struct Symbol: Equatable {
    public let name: String
    public let kind: String
    public let line: Int32
    /// The last line that belongs to it.
    public let lastLine: Int32
    public let indent: Int

    /// Kinds that aren't names to jump to from code.
    private static let labels: Set<String> = ["extension", "heading", "test", "selector", "key", "section", "file", "request", "job", "service"]
    public var isDefinition: Bool { !Self.labels.contains(kind) }

    public static func list(_ text: SourceText, _ language: Language) -> [Symbol] { Highlighter.read(text, language) { list(text, language, $0) } }
    static func list(_ text: SourceText, _ language: Language, _ lexer: Lexer) -> [Symbol] {
        // Functions are only recognised at their body, after what stands in their brackets.
        let names = lexer.names.sorted { $0.start < $1.start }
        let ends = Self.lastLines(names, text, lexer.continued, lexer.remarks, language)
        var out: [Symbol] = []
        out.reserveCapacity(names.count)
        var line = 0
        for (n, last) in zip(names, ends) {
            while line + 1 < text.lineCount, text.lineStarts[line + 1] <= n.start { line += 1 }
            let name = n.title ?? lexer.string(n.start, min(n.end, n.start + 300)), start = text.lineStarts[line]
            if out.last?.line == Int32(line), out.last?.name == name { continue }
            out.append(Symbol(name: name, kind: n.kind, line: Int32(line), lastLine: Int32(max(last, line)), indent: lexer.skipSpaces(start) - start))
        }
        return out
    }

    private static func lastLines(_ names: [Lexer.Name], _ text: SourceText, _ continued: [Int], _ remarks: [Int], _ language: Language) -> [Int] {
        let starts = text.lineStarts
        /// The line of a place, for places in any order.
        func line(_ place: Int) -> Int {
            var low = 0, high = starts.count
            while high - low > 1 { let mid = (low + high) / 2; if starts[mid] <= place { low = mid } else { high = mid } }
            return low
        }
        switch language.ends {
        case .brackets: return names.map { line(max($0.start, $0.last - 1)) }
        case .next:
            // Up to the next one, or for headings the next that isn't below it.
            var out = names.map { line(max($0.start, $0.last - 1)) }, open: [Int] = []
            let last = starts.count - 1
            for (i, n) in names.enumerated() {
                let here = line(n.start)
                while let o = open.last, names[o].level >= n.level, n.level > 0 || names[o].level == 0 { out[o] = max(line(names[o].start), here - 1); open.removeLast() }
                open.append(i)
            }
            for o in open { out[o] = last }
            for i in names.indices where ["key", "variable"].contains(names[i].kind) { out[i] = line(names[i].start) }
            return out
        case .indent:
            var out = names.map { line($0.start) }, open: [(name: Int, indent: Int)] = [], next = 0, skipped = 0, lastFull = 0
            let inside = continued.sorted()
            var remark = 0
            for l in starts.indices {
                let r = text.lineRange(l)
                var p = r.lowerBound
                while p < r.upperBound, text.units[p] == 32 || text.units[p] == 9 { p += 1 }
                if p == r.upperBound { continue }
                while remark < remarks.count, remarks[remark] < starts[l] { remark += 1 }
                if remark < remarks.count, remarks[remark] == starts[l] { continue }
                while skipped < inside.count, inside[skipped] < starts[l] { skipped += 1 }
                if skipped < inside.count, inside[skipped] == starts[l] { lastFull = l } else {
                    let indent = p - r.lowerBound
                    let head = text.units[p..<min(r.upperBound, p + 10)], closes = isEnd(head)
                    if head.count == 5 || head.count > 5 && head[p + 5] == 32, String(decoding: head.prefix(5), as: UTF16.self).lowercased() == "begin" { lastFull = l; continue }
                    while let o = open.last, o.indent >= indent {
                        out[o.name] = closes && o.indent == indent ? l : lastFull
                        open.removeLast()
                    }
                    lastFull = l
                }
                while next < names.count, names[next].start < (l + 1 < starts.count ? starts[l + 1] : text.units.count + 1) {
                    open.append((next, p - r.lowerBound))
                    next += 1
                }
            }
            for o in open { out[o.name] = lastFull }
            return out
        }
    }
    /// Whether a line starts with a word or a sign that closes what is above it.
    private static func isEnd(_ units: ArraySlice<UInt16>) -> Bool {
        let c = units.first!
        if c == 125 || c == 41 || c == 93 { return true }
        return c | 32 == 101 && String(decoding: units, as: UTF16.self).lowercased().hasPrefix("end")
    }
}
