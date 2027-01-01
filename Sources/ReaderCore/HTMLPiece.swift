/// A part of some HTML: a tag, or the text between tags. Nothing is ever run or loaded.
public struct HTMLPiece: Equatable {
    public enum Kind: Equatable { case text(String), open(String, [String: String]), close(String) }
    public let kind: Kind
    /// The line it is on, counted from 0.
    public let line: Int
    public init(kind: Kind, line: Int = 0) { self.kind = kind; self.line = line }

    /// Splits HTML into its parts. Leaves out comments, scripts and style sheets.
    public static func read(_ html: String) -> [HTMLPiece] {
        let s = Array(html.utf16)
        var out: [HTMLPiece] = [], i = 0, start = 0, line = 0, counted = 0
        func isLetter(_ c: UInt16) -> Bool { (c | 32) &- 97 < 26 }
        func isSpace(_ c: UInt16) -> Bool { c == 32 || c == 9 || c == 10 }
        func string(_ r: Range<Int>) -> String { String(decoding: s[r], as: UTF16.self) }
        func add(_ kind: Kind, at: Int) {
            while counted < at { if s[counted] == 10 { line += 1 }; counted += 1 }
            out.append(HTMLPiece(kind: kind, line: line))
        }
        /// The position after some signs, or the end if they don't come.
        func after(_ signs: String, from: Int) -> Int {
            let p = Array(signs.utf16)
            var j = from
            while j + p.count <= s.count { if zip(s[j...], p).allSatisfy({ $0 == $1 || isLetter($0) && $0 | 32 == $1 }) { return j + p.count }; j += 1 }
            return s.count
        }
        /// Everything until the next `<` that starts a tag is text.
        func finishText() { if start < i { add(.text(decoded(string(start..<i))), at: start) } }

        while i < s.count {
            guard s[i] == 60, i + 1 < s.count else { i += 1; continue }
            let next = s[i + 1]
            if next == 33 || next == 63 { // <! and <?
                finishText()
                i = s[i...].starts(with: Array("<!--".utf16)) ? after("-->", from: i + 4) : after(">", from: i + 2)
                start = i
                continue
            }
            let isClosing = next == 47
            var j = i + (isClosing ? 2 : 1)
            guard j < s.count, isLetter(s[j]) else { i += 1; continue }
            let nameStart = j
            while j < s.count, isLetter(s[j]) || s[j] &- 48 < 10 || s[j] == 45 { j += 1 }
            let name = string(nameStart..<j).lowercased()
            var values: [String: String] = [:], isTag = false
            // Longer than this isn't a tag but a sign that got loose.
            let limit = min(s.count, i + 20_000)
            while j < limit {
                if s[j] == 62 { isTag = true; j += 1; break }
                if s[j] == 60 { break }
                if isSpace(s[j]) || s[j] == 47 { j += 1; continue }
                let keyStart = j
                while j < limit, !isSpace(s[j]), ![61, 62, 60].contains(s[j]) { j += 1 }
                let key = string(keyStart..<j).lowercased()
                while j < limit, isSpace(s[j]) { j += 1 }
                guard j < limit, s[j] == 61 else { values[key] = ""; continue }
                j += 1
                while j < limit, isSpace(s[j]) { j += 1 }
                guard j < limit else { break }
                let quote = s[j] == 34 || s[j] == 39 ? s[j] : nil
                if quote != nil { j += 1 }
                let valueStart = j
                while j < limit, quote.map({ s[j] != $0 }) ?? (!isSpace(s[j]) && s[j] != 62) { j += 1 }
                values[key] = decoded(string(valueStart..<j))
                if quote != nil { j += 1 }
            }
            guard isTag else { i += 1; continue }
            finishText()
            add(isClosing ? .close(name) : .open(name, values), at: i)
            i = j
            if !isClosing, name == "script" || name == "style" {
                let end = after("</" + name, from: i)
                if end < s.count { add(.close(name), at: end) }
                i = after(">", from: end)
            }
            start = i
        }
        finishText()
        return out
    }

    private static let names: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "copy": "©", "reg": "®", "trade": "™", "hellip": "…", "ndash": "–", "mdash": "—",
                                                  "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "bull": "•", "middot": "·", "times": "×", "rarr": "→", "larr": "←", "uarr": "↑", "darr": "↓", "check": "✓"]

    /// Puts the real signs in place of `&amp;`, `&#8984;` and the like.
    static func decoded(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = "", rest = s[...]
        while let at = rest.firstIndex(of: "&") {
            out += rest[..<at]
            rest = rest[at...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else { out += "&"; rest = rest.dropFirst(); continue }
            let name = rest[rest.index(after: at)..<end]
            var sign = names[String(name)]
            if name.hasPrefix("#") {
                let code = name.dropFirst()
                sign = (code.first == "x" || code.first == "X" ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)).flatMap(Unicode.Scalar.init).map { $0.value < 32 ? " " : String($0) }
            }
            if let sign { out += sign; rest = rest[rest.index(after: end)...] } else { out += "&"; rest = rest.dropFirst() }
        }
        return out + rest
    }
}
