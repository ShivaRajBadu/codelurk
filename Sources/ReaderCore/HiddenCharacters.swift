/// Characters that nobody sees but a compiler or an AI agent reads. Some change the order in which code is shown, some make
/// two names look the same, and some carry whole sentences. Each gets a sign of the same length, so places stay as they are.
public enum HiddenCharacters {
    /// Where they are, in order. Neighbours are joined.
    public static func ranges(_ units: [UInt16]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        units.withUnsafeBufferPointer { s in
            var i = 0
            while i < s.count {
                let c = s[i]
                if c &- 32 < 95 || c == 10 || c == 9 { i += 1; continue } // Nearly all code
                let length = hidden(s, i)
                if length == 0 { i += 1; continue }
                if let last = out.last, last.upperBound == i { out[out.count - 1] = last.lowerBound..<(i + length) } else { out.append(i..<(i + length)) }
                i += length
            }
        }
        return out
    }

    /// The lines that have any.
    public static func lines(_ text: SourceText) -> Set<Int32> {
        var out: Set<Int32> = [], line = 0
        for r in ranges(text.units) {
            while line + 1 < text.lineCount, text.lineStarts[line + 1] <= r.lowerBound { line += 1 }
            out.insert(Int32(line))
        }
        return out
    }

    /// How many characters a range from `ranges` has. The ones made of two halves count once.
    public static func count(_ units: [UInt16], in ranges: [Range<Int>]) -> Int {
        ranges.reduce(0) { n, r in n + units[r].reduce(0) { $0 + ($1 & 0xFC00 == 0xDC00 ? 0 : 1) } }
    }

    /// The same text with a visible sign for each hidden character.
    public static func replaced(_ units: [UInt16], _ ranges: [Range<Int>]) -> [UInt16] {
        var out = units // Not copied until something is written.
        for r in ranges {
            for i in r {
                let c = units[i]
                switch c {
                case 0..<32: out[i] = 0x2400 + c // ␀, ␛ and so on
                case 127: out[i] = 0x2421
                case 0x202A...0x202E, 0x2066...0x2069, 0x200E, 0x200F, 0x61C: out[i] = 0x21C4 // ⇄
                case 0xD800...0xDBFF: out[i] = 0xD834 // 𝌆
                case 0xDC00...0xDFFF: out[i] = 0xDF06
                default: out[i] = 0x25AF // ▯
                }
            }
        }
        return out
    }

    /// Makes the name of a file, branch or person safe to show. It keeps its length in UTF-16. Only for showing: files are
    /// opened by their real names.
    public static func safe(_ name: String) -> String {
        if name.utf8.allSatisfy({ $0 &- 32 < 95 }) { return name }
        var units = Array(name.utf16)
        units = replaced(units, ranges(units))
        // These have a place in a text, but not in a name.
        for i in units.indices where units[i] == 10 || units[i] == 9 { units[i] += 0x2400 }
        return String(decoding: units, as: UTF16.self)
    }

    /// The same for several lines of text.
    public static func readable(_ text: String) -> String { let units = Array(text.utf16); return String(decoding: replaced(units, ranges(units)), as: UTF16.self) }

    /// What a hidden stretch consists of, for people.
    public static func describe(_ units: ArraySlice<UInt16>) -> String {
        let text = String(decoding: units, as: UTF16.self).unicodeScalars
        var names: [(name: String, count: Int)] = []
        for c in text {
            let name = Self.name(c)
            if let i = names.firstIndex(where: { $0.name == name }) { names[i].count += 1 } else if names.count < 6 { names.append((name, 1)) }
        }
        var out = names.map { $0.count == 1 ? $0.name : "\($0.name) (\($0.count) times)" }.joined(separator: ", ")
        // Tag characters are copies of ordinary letters, so what they say can be read.
        let words = String(String.UnicodeScalarView(text.lazy.filter { (0xE0020...0xE007E).contains($0.value) }.prefix(300).map { UnicodeScalar($0.value - 0xE0000)! }))
        if !words.isEmpty { out += "\nIt says: “\(words)”" }
        return "Hidden: " + out
    }

    private static func name(_ c: UnicodeScalar) -> String {
        switch c.value {
        case 0x200B: return "zero-width space"
        case 0x200C: return "zero-width non-joiner"
        case 0x200D: return "zero-width joiner"
        case 0x200E: return "left-to-right mark"
        case 0x200F: return "right-to-left mark"
        case 0x61C: return "Arabic letter mark"
        case 0x2028: return "line separator"
        case 0x2029: return "paragraph separator"
        case 0x202A: return "left-to-right embedding"
        case 0x202B: return "right-to-left embedding"
        case 0x202C: return "end of a change of direction"
        case 0x202D: return "left-to-right override"
        case 0x202E: return "right-to-left override"
        case 0x2060: return "word joiner"
        case 0x2061...0x2064: return "invisible operator"
        case 0x2066: return "left-to-right isolate"
        case 0x2067: return "right-to-left isolate"
        case 0x2068: return "first strong isolate"
        case 0x2069: return "end of an isolate"
        case 0xFEFF: return "byte order mark"
        case 0xAD: return "soft hyphen"
        case 0x115F, 0x1160, 0x3164, 0xFFA0: return "invisible Hangul letter"
        case 0xFE00...0xFE0F, 0xE0100...0xE01EF: return "variation selector"
        case 0xE0000...0xE007F: return "tag character"
        case 0: return "null character"
        case 8: return "backspace"
        case 12: return "page break"
        case 27: return "escape character"
        case 0..<32, 127..<160: return "control character " + c.value.hex(2)
        default: return "invisible character " + c.value.hex(4)
        }
    }

    /// How many units a hidden character at a place takes. 0 if there is none.
    private static func hidden(_ s: UnsafeBufferPointer<UInt16>, _ i: Int) -> Int {
        let c = s[i]
        switch c {
        case 0..<32, 127..<160, 0xAD, 0x34F, 0x61C, 0x115F, 0x1160, 0x17B4, 0x17B5, 0x180E, 0x200B, 0x200E, 0x200F, 0x2028...0x202E, 0x2060...0x206F, 0x3164, 0xFEFF, 0xFFA0, 0xFFF9...0xFFFB: return 1
        case 0x200C, 0x200D: return isJoining(s, i) ? 0 : 1
        case 0xFE00...0xFE0F: // One chooses how the character before it looks. More of them have no use but to hide something.
            guard i > 0 else { return 1 }
            let before = s[i - 1]
            return before >= 0xA0 && !(0xFE00...0xFE0F).contains(before) && !isLateSelector(s, i - 2) || before &- 48 < 10 || before == 35 || before == 42 ? 0 : 1
        case 0xDB40:
            guard i + 1 < s.count, s[i + 1] & 0xFC00 == 0xDC00 else { return 0 }
            if s[i + 1] < 0xDC80 { return isFlag(s, i) ? 0 : 2 }
            guard isLateSelector(s, i) else { return 0 }
            let before = i > 0 ? s[i - 1] : 0
            return (0x3400...0x9FFF).contains(before) || (0xF900...0xFAFF).contains(before) || before & 0xFC00 == 0xDC00 && !isLateSelector(s, i - 2) ? 0 : 2
        default: return 0
        }
    }
    /// The 240 further selectors, which belong behind Chinese characters.
    private static func isLateSelector(_ s: UnsafeBufferPointer<UInt16>, _ i: Int) -> Bool { i >= 0 && i + 1 < s.count && s[i] == 0xDB40 && (0xDD00...0xDDEF).contains(s[i + 1]) }

    /// Emoji are joined into families, and many scripts, such as Nepali, Hindi and Persian, need joiners to be spelled right.
    private static func isJoining(_ s: UnsafeBufferPointer<UInt16>, _ i: Int) -> Bool {
        guard i > 0 else { return false }
        let before = s[i - 1], next = i + 1 < s.count ? s[i + 1] : 0
        switch before {
        case 0x600...0x109F, 0x1780...0x18AF, 0x1900...0x1CFF, 0xA800...0xABFF, 0xFB50...0xFDFF, 0xFE70...0xFEFC: return before != 0x61C && before != 0x180E
        case 0xDC00...0xDFFF, 0x2190...0x2BFF, 0xFE0F:
            if i > 1, (0xD802...0xD806).contains(s[i - 2]) { return true } // Scripts with characters of two halves
            return s[i] == 0x200D && (next & 0xFC00 == 0xD800 && next != 0xDB40 || (0x2190...0x2BFF).contains(next))
        default: return false
        }
    }

    /// The flags of England, Scotland and Wales are a black flag followed by tags.
    private static func isFlag(_ s: UnsafeBufferPointer<UInt16>, _ i: Int) -> Bool {
        var a = i
        while a >= 2, i - a < 12, s[a - 2] == 0xDB40, s[a - 1] < 0xDC7F { a -= 2 }
        guard a >= 2, s[a - 2] == 0xD83C, s[a - 1] == 0xDFF4 else { return false }
        var b = a
        while b + 1 < s.count, b - a < 14, s[b] == 0xDB40, (0xDC30...0xDC7A).contains(s[b + 1]) { b += 2 }
        return b > a && b + 1 < s.count && s[b] == 0xDB40 && s[b + 1] == 0xDC7F && i <= b
    }
}
