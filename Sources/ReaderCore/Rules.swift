import Foundation

/// A language in the form that the lexer reads quickly. Never thrown away, since there is one for each language.
final class Rules {
    struct Quote {
        var open: [UInt16], close: [UInt16], escape: UInt16, doubles: Bool, lines: Bool, hashes: Bool, fence: Bool
        /// How many of the opening characters come before the # signs.
        var prefix: Int
        var inner: [(open: [UInt16], close: UInt16)]
    }
    /// What can begin with a character, apart from names, numbers and brackets.
    struct Start {
        enum Place { case anywhere, line, word }
        enum Action { case comment, block(close: [UInt16], TokenKind), string(Int), mark(TokenKind) }
        var open: [UInt16], place = Place.anywhere, action: Action
    }
    struct Word {
        var kind: TokenKind
        /// What the next name is.
        var declares: String?
        /// Only a keyword when something follows that it could belong to.
        var isLoose = false
        var isValue = false
        var isTest = false
        fileprivate var start = 0, length = 0
    }

    /// Kinds of characters. `special` is added when something in `starts`, or a trait, can begin with it.
    static let other: UInt8 = 0, space: UInt8 = 1, newline: UInt8 = 2, name: UInt8 = 3, digit: UInt8 = 4, open: UInt8 = 5, close: UInt8 = 6, special: UInt8 = 0x80, inName: UInt8 = 0x40
    let kinds: UnsafeMutablePointer<UInt8>
    var starts = [[Start]](repeating: [], count: 128)
    var quotes: [Quote] = []
    let foldsCase: Bool

    private var words: [Word] = []
    private var letters: [UInt16] = []
    private var slots: [Int16] = []

    init(_ l: Language) {
        foldsCase = l.traits.contains(.ignoreCase)
        kinds = .allocate(capacity: 128)
        for c in 0..<128 {
            let isLetter = (c | 32) - 97 >= 0 && (c | 32) - 97 < 26 || c == 95, isDigit = c >= 48 && c < 58
            kinds[c] = c == 10 ? Self.newline : c <= 32 || c == 127 ? Self.space : isLetter ? Self.name | Self.inName : isDigit ? Self.digit | Self.inName : [40, 91, 123].contains(c) ? Self.open : [41, 93, 125].contains(c) ? Self.close : Self.other
        }
        if l.marks["$"] == nil, !l.traits.contains(.dollarQuotes) { kinds[36] = Self.name | Self.inName }
        for c in l.nameSigns.utf16 { kinds[Int(c)] |= Self.inName }

        for comment in l.comments {
            let place: Start.Place = comment.hasPrefix("^") ? .line : comment.hasPrefix("~") ? .word : .anywhere
            let ends = comment.drop { place != .anywhere && $0 == comment.first }.components(separatedBy: "…")
            add(Start(open: Array(ends[0].utf16), place: place, action: ends.count == 2 ? .block(close: Array((place == .line ? "\n" : "").utf16) + Array(ends[1].utf16), ends[0].hasSuffix("[") && ends[1] == "]" ? .attribute : .comment) : .comment))
        }
        for rule in l.strings {
            for prefix in [""] + rule.prefixes.parts.flatMap({ [$0, $0.uppercased(), $0.prefix(1).uppercased() + $0.dropFirst()] }) where rule.prefixes.isEmpty || !prefix.isEmpty {
                let open = Array((prefix + rule.open).utf16), quote = rule.close.utf16.first!
                let inner = rule.inner.map { (open: Array($0.utf16), close: $0.hasSuffix("(") ? 41 : $0.hasSuffix("{") ? 125 : UInt16(0)) }
                quotes.append(Quote(open: open, close: Array(rule.close.utf16), escape: rule.escape?.utf16.first ?? 0, doubles: rule.doubles, lines: rule.lines, hashes: rule.hashes, fence: rule.fence, prefix: open.firstIndex(of: quote) ?? 0, inner: inner))
                add(Start(open: open, action: .string(quotes.count - 1)))
                if rule.hashes, open[0] == quote { add(Start(open: [35], action: .string(quotes.count - 1))) }
            }
        }
        for (sign, kind) in l.marks { add(Start(open: Array(String(sign).utf16), action: .mark(kind))) }
        // The longest comes first, so """ isn't taken for an empty text.
        for c in starts.indices { starts[c].sort { $0.open.count > $1.open.count } }
        let traits: [(Language.Traits, String)] = [(.patterns, "/"), (.tags, "<"), (.heredocs, "<"), (.quoteWords, "%~"), (.longBrackets, "["), (.dollarQuotes, "$"), (.sections, "["), (.directives, "#"), (.selectors, "-+"), (.characters, "'"), (.backslashNames, "\\"), (.hashWords, "=")]
        for (trait, signs) in traits where l.traits.contains(trait) { for c in signs.utf16 { kinds[Int(c)] |= Self.special } }

        func list(_ text: String, _ kind: TokenKind) {
            for part in text.parts {
                let pieces = part.split(separator: ":", omittingEmptySubsequences: false)
                var w = Word(kind: kind, declares: pieces.count == 2 ? String(pieces[1]) : nil), word = pieces[0]
                if word.hasPrefix("~") { w.isLoose = true; word = word.dropFirst() }
                if word.count > 1, word.hasSuffix(".") { w.isValue = true; word = word.dropLast() }
                if kind != .keyword { w.isValue = true }
                put(w, String(word))
            }
        }
        list(l.types, .type); list(l.values, .constant); list(l.words, .keyword)
        for t in l.tests.parts { put(Word(kind: .function, isTest: true), t) }
        var size = 16
        while size < words.count * 3 { size *= 2 }
        slots = [Int16](repeating: -1, count: size)
        for (i, w) in words.enumerated() {
            var k = Int(letters[w.start..<w.start + w.length].reduce(0, Self.hash)) & (size - 1)
            while slots[k] >= 0 { k = (k + 1) & (size - 1) }
            slots[k] = Int16(i)
        }
    }

    private func put(_ word: Word, _ text: String) {
        var w = word
        let units = Array((foldsCase ? text.lowercased() : text).utf16)
        w.start = letters.count; w.length = units.count
        letters += units
        words.append(w)
    }
    private func add(_ start: Start) {
        starts[Int(start.open[0])].append(start)
        kinds[Int(start.open[0])] |= Self.special
    }

    @inline(__always) static func hash(_ h: UInt32, _ c: UInt16) -> UInt32 { (h ^ UInt32(c)) &* 16_777_619 }

    /// The keyword with these letters. `hash` is made of them, in small letters if case doesn't matter.
    @inline(__always) func word(_ s: UnsafePointer<UInt16>, _ length: Int, hash: UInt32) -> Word? {
        let mask = slots.count - 1
        var k = Int(hash) & mask
        search: while true {
            let i = Int(slots[k])
            if i < 0 { return nil }
            k = (k + 1) & mask
            if words[i].length != length { continue }
            let from = words[i].start
            for n in 0..<length {
                let c = s[n], small = foldsCase && c &- 65 < 26 ? c | 32 : c
                if small != letters[from + n] { continue search }
            }
            return words[i]
        }
    }
}
