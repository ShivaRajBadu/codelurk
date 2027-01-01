/// A Markdown file split into what the parser of macOS can read, and what it can't: front matter and footnotes.
/// Knows which line of the file every line of the rest came from.
public struct MarkdownText {
    /// One setting from the block between `---` lines at the top of a file.
    public struct Setting: Equatable { public let name: String; public var value: String; public let line: Int }

    /// What to give to the parser. The footnotes are a numbered list at its end, below a rule.
    public let body: String
    public private(set) var settings: [Setting] = []
    /// The number of each footnote, by its name.
    public private(set) var notes: [String: Int] = [:]
    /// The first line of the body that belongs to the footnotes.
    public let firstNoteLine: Int
    /// The number of lines of the file.
    public let lineCount: Int
    /// Stands for the name of a picture in a link that has none. The parser would leave out such a link.
    public static let noName = "\u{2060}"
    private var skipped = 0
    private var noteLines: [Int] = []

    /// The line of the file that a line of the body came from. Both count from 0.
    public func sourceLine(_ line: Int) -> Int { line < firstNoteLine ? max(0, line) + skipped : noteLines.isEmpty ? lineCount - 1 : noteLines[min(line - firstNoteLine, noteLines.count - 1)] }

    public init(_ text: SourceText) {
        func units(_ line: Int) -> ArraySlice<UInt16> { text.units[text.lineRange(line)] }
        func string(_ line: Int) -> String { String(decoding: units(line), as: UTF16.self) }
        lineCount = text.lineCount
        (settings, skipped) = Self.frontMatter(text.lineCount, string)

        // Looks for footnotes, and leaves out code, where the same signs mean something else.
        var definitions: [(name: String, lines: [(text: String, line: Int)])] = [], fence: (sign: UInt16, count: Int)?, mentioned: [String] = []
        var out: [UInt16] = [], line = skipped
        out.reserveCapacity(text.units.count + 64)
        func indent(_ s: ArraySlice<UInt16>) -> Int { s.prefix { $0 == 32 }.count }
        while line < text.lineCount {
            let s = units(line), rest = s.drop { $0 == 32 || $0 == 9 }
            if let sign = rest.first, sign == 96 || sign == 126, case let count = rest.prefix(while: { $0 == sign }).count, count >= 3 {
                if let open = fence { if sign == open.sign, count >= open.count, rest.dropFirst(count).allSatisfy({ $0 == 32 }) { fence = nil } }
                else if sign == 126 || !rest.dropFirst(count).contains(96) { fence = (sign, count) }
            } else if fence == nil, s.contains(91) {
                if indent(s) < 4, let (name, start) = Self.definition(rest) {
                    var lines = [(String(decoding: rest[start...], as: UTF16.self), line)], next = line + 1, blank = false
                    // More of it follows, indented, or directly below as plain text.
                    while next < text.lineCount {
                        let t = units(next), isEmpty = t.allSatisfy { $0 == 32 || $0 == 9 }
                        let isInside = t.first == 9 || indent(t) >= 4, first = t.drop { $0 == 32 }.first ?? 32
                        guard isEmpty || isInside || !blank && !"#>-*+`~|<[=".utf16.contains(first) else { break }
                        lines.append((String(decoding: isInside ? t.dropFirst(t.first == 9 ? 1 : 4) : t, as: UTF16.self), next))
                        blank = isEmpty
                        next += 1
                    }
                    while lines.count > 1, lines.last!.0.allSatisfy(\.isWhitespace) { lines.removeLast(); next -= 1 }
                    definitions.append((name, lines))
                    out.append(contentsOf: repeatElement(10, count: next - line))
                    line = next
                    continue
                }
                mentioned += Self.mentions(s)
            }
            var from = s.startIndex
            if fence == nil, s.contains(33) {
                // As in `[![](picture.png)](address)`.
                for i in s.indices.dropLast(4) where s[i] == 91 && s[i + 1] == 33 && s[i + 2] == 91 && s[i + 3] == 93 { out.append(contentsOf: s[from..<(i + 3)]); out += Array(Self.noName.utf16); from = i + 3 }
            }
            out.append(contentsOf: s[from...])
            out.append(10)
            line += 1
        }
        var body = String(decoding: out, as: UTF16.self)
        firstNoteLine = max(0, text.lineCount - skipped)

        if !definitions.isEmpty {
            if let fence { body += String(repeating: fence.sign == 96 ? "`" : "~", count: fence.count) + "\n"; noteLines.append(text.lineCount - 1) }
            body += "\n***\n\n"
            noteLines += [Int](repeating: definitions[0].lines[0].line, count: 3)
            var byName: [String: [(text: String, line: Int)]] = [:]
            for d in definitions where byName[d.name] == nil { byName[d.name] = d.lines }
            // Numbered in the order they are mentioned. Those that never are come last.
            for name in mentioned + definitions.map(\.name) where notes[name] == nil {
                guard let lines = byName[name] else { continue }
                let number = notes.count + 1, mark = "\(number). "
                notes[name] = number
                for (i, l) in lines.enumerated() {
                    body += (i == 0 ? mark : String(repeating: " ", count: mark.count)) + (i == 0 && l.text.isEmpty ? "\u{A0}" : l.text) + "\n"
                    noteLines.append(l.line)
                }
            }
        }
        self.body = body
    }

    /// Reads `[^name]:` at the start of a line. Gives the name, and where the text after it starts.
    private static func definition(_ s: ArraySlice<UInt16>) -> (String, Int)? {
        guard s.starts(with: [91, 94]), let end = s.firstIndex(of: 93), end + 1 < s.endIndex, s[end + 1] == 58 else { return nil }
        let name = s[(s.startIndex + 2)..<end]
        guard !name.isEmpty, !name.contains(where: { $0 == 32 || $0 == 9 || $0 == 91 }) else { return nil }
        return (String(decoding: name, as: UTF16.self), s[(end + 2)...].firstIndex { $0 != 32 && $0 != 9 } ?? s.endIndex)
    }

    /// The footnotes that a line refers to, as in `[^name]`.
    private static func mentions(_ s: ArraySlice<UInt16>) -> [String] {
        var found: [String] = [], i = s.startIndex
        while let open = s[i...].firstIndex(of: 91) {
            i = open + 1
            guard i < s.endIndex, s[i] == 94, let end = s[i...].firstIndex(where: { $0 == 93 || $0 == 32 || $0 == 91 }), s[end] == 93, end > i + 1 else { continue }
            found.append(String(decoding: s[(i + 1)..<end], as: UTF16.self))
            i = end + 1
        }
        return found
    }

    /// Reads the settings, and tells how many lines they take. Only simple ones: a name with a value, a list or some lines below it.
    private static func frontMatter(_ count: Int, _ line: (Int) -> String) -> ([Setting], Int) {
        guard count > 2, line(0).trimmed() == "---" else { return ([], 0) }
        var found: [Setting] = [], folds = false
        for i in 1..<min(count, 2000) {
            let s = line(i), words = s.trimmed()
            // Without a setting it is only text between two rules.
            if words == "---" || words == "..." { return found.isEmpty ? ([], 0) : (found.map { var s = $0; s.value = unquoted(s.value); return s }, i + 1) }
            if words.isEmpty || words.hasPrefix("#") { continue }
            if s.first != " ", s.first != "\t", s.first != "-", let colon = s.firstIndex(of: ":"), case let after = s[s.index(after: colon)...], after.isEmpty || after.first == " " {
                let value = after.trimmed()
                folds = value.hasPrefix(">")
                // These only say how the lines below are meant.
                found.append(Setting(name: unquoted(String(s[..<colon])), value: [">", "|", ">-", "|-", ">+", "|+"].contains(value) ? "" : value, line: i))
            } else if found.isEmpty { return ([], 0) }
            else { found[found.count - 1].value += (found.last!.value.isEmpty ? "" : folds ? " " : "\n") + words }
        }
        return ([], 0)
    }
    private static func unquoted(_ s: String) -> String {
        guard s.count > 1, let q = s.first, q == "\"" || q == "'", s.last == q, !s.dropFirst().dropLast().contains(q) else { return s }
        return String(s.dropFirst().dropLast())
    }
}

/// Gives headings the names that links use, by GitHub's rules: `## What’s new?` is `#whats-new`, and a second one is `#whats-new-1`.
public struct HeadingNames {
    private var used: [String: Int] = [:]
    public init() {}

    public mutating func name(for title: String) -> String {
        let plain = String(title.lowercased().unicodeScalars.compactMap { c -> Character? in
            if c == " " { return "-" }
            if c == "-" { return "-" }
            switch c.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .connectorPunctuation: return Character(c)
            default: return nil
            }
        })
        var name = plain
        while used[name] != nil { used[plain]! += 1; name = "\(plain)-\(used[plain]!)" }
        used[name] = 0
        return name
    }
}
