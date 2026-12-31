import Foundation

public enum TokenKind: UInt8, CaseIterable { case keyword, type, function, string, number, comment, tag, heading }

/// Tokens never cross a newline, so each displayed line can be coloured by itself.
public struct Token: Equatable {
    public let start: Int32
    public let length: Int32
    public let kind: TokenKind
    public init(start: Int32, length: Int32, kind: TokenKind) { self.start = start; self.length = length; self.kind = kind }
}

public enum Highlighter {
    public static func tokens(_ text: SourceText, _ language: Language) -> [Token] {
        var lexer = Lexer(s: text.units, lang: language)
        switch language.mode {
        case .code: lexer.code()
        case .markdown: lexer.markdown(text)
        case .markup: lexer.markup()
        }
        return lexer.out
    }
}

private struct Lexer {
    let s: [UInt16]
    let lang: Language
    var out: [Token] = []

    init(s: [UInt16], lang: Language) { self.s = s; self.lang = lang }

    func isDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }
    func isUpper(_ c: UInt16) -> Bool { c >= 65 && c <= 90 }
    func isIdentStart(_ c: UInt16) -> Bool { (c >= 97 && c <= 122) || isUpper(c) || c == 95 || c == 36 || c > 127 }
    func isIdent(_ c: UInt16) -> Bool { isIdentStart(c) || isDigit(c) || (lang.hyphenIdentifiers && c == 45) }
    func isSpace(_ c: UInt16) -> Bool { c == 32 || c == 9 || c == 10 }

    func matches(_ p: [UInt16], _ i: Int) -> Bool {
        guard i + p.count <= s.count else { return false }
        for k in 0..<p.count where s[i + k] != p[k] { return false }
        return true
    }

    func find(_ p: [UInt16], from: Int) -> Int {
        var i = from
        while i + p.count <= s.count { if s[i] == p[0], matches(p, i) { return i + p.count }; i += 1 }
        return s.count
    }

    func lineEnd(_ i: Int) -> Int {
        var j = i
        while j < s.count, s[j] != 10 { j += 1 }
        return j
    }

    mutating func emit(_ a: Int, _ b: Int, _ kind: TokenKind) {
        var start = a
        var i = a
        while i < b {
            if s[i] == 10 {
                if i > start { out.append(Token(start: Int32(start), length: Int32(i - start), kind: kind)) }
                start = i + 1
            }
            i += 1
        }
        if b > start { out.append(Token(start: Int32(start), length: Int32(b - start), kind: kind)) }
    }

    /// End of the string that opens at i, or nil if this quote does not open one.
    func stringEnd(_ i: Int) -> Int? {
        let q = s[i]
        if lang.wordBoundary, q == 39, i > 0, isIdent(s[i - 1]) { return nil }
        if lang.charLiterals, q == 39 {
            guard i + 2 < s.count else { return nil }
            if s[i + 1] == 92 {
                let end = lineEnd(i)
                var j = i + 3
                while j < end { if s[j] == 39 { return j + 1 }; j += 1 }
                return nil
            }
            if s[i + 2] == 39 { return i + 3 }
            if i + 3 < s.count, s[i + 3] == 39, s[i + 1] >= 0xD800, s[i + 1] < 0xDC00 { return i + 4 }
            return nil
        }
        if lang.tripleQuotes, matches([q, q, q], i) { return find([q, q, q], from: i + 3) }
        let multiline = lang.multilineQuotes.contains(q)
        var j = i + 1
        while j < s.count {
            if s[j] == 92 { j += 2; continue }
            if s[j] == q { return j + 1 }
            if s[j] == 10, !multiline { return j }
            j += 1
        }
        return s.count
    }

    mutating func code() {
        var i = 0
        scan: while i < s.count {
            let c = s[i]
            if isSpace(c) { i += 1; continue }
            for b in lang.blockComments where matches(b.open, i) {
                let end = find(b.close, from: i + b.open.count)
                emit(i, end, .comment)
                i = end
                continue scan
            }
            if !lang.wordBoundary || i == 0 || isSpace(s[i - 1]) {
                for p in lang.lineComments where matches(p, i) {
                    let end = lineEnd(i)
                    emit(i, end, .comment)
                    i = end
                    continue scan
                }
            }
            if lang.quotes.contains(c), let end = stringEnd(i) {
                emit(i, end, .string)
                i = min(end, s.count)
                continue
            }
            if isDigit(c) {
                var j = i + 1
                while j < s.count, isDigit(s[j]) || isIdentStart(s[j]) || (s[j] == 46 && j + 1 < s.count && isDigit(s[j + 1])) { j += 1 }
                emit(i, j, .number)
                i = j
                continue
            }
            if isIdentStart(c) {
                var j = i + 1
                while j < s.count, isIdent(s[j]) { j += 1 }
                if j - i <= 18 {
                    let raw = String(decoding: s[i..<j], as: UTF16.self)
                    if lang.keywords.contains(lang.ignoreCase ? raw.lowercased() : raw), i == 0 || s[i - 1] != 46 {
                        emit(i, j, .keyword)
                        i = j
                        continue
                    }
                }
                if j < s.count, s[j] == 40 { emit(i, j, .function) }
                else if isUpper(c) { emit(i, j, .type) }
                i = j
                continue
            }
            i += 1
        }
    }

    mutating func markdown(_ text: SourceText) {
        var fenced = false
        for line in 0..<text.lineCount {
            let r = text.lineRange(line)
            var i = r.lowerBound
            while i < r.upperBound, s[i] == 32 { i += 1 }
            if matches([96, 96, 96], i) { fenced.toggle(); emit(r.lowerBound, r.upperBound, .comment); continue }
            if fenced { emit(r.lowerBound, r.upperBound, .string); continue }
            guard i < r.upperBound else { continue }
            if s[i] == 35 { emit(i, r.upperBound, .heading); continue }
            if s[i] == 62 { emit(i, r.upperBound, .comment); continue }
            if s[i] == 45 || s[i] == 42, i + 1 < r.upperBound, s[i + 1] == 32 { emit(i, i + 1, .keyword); i += 1 }
            while i < r.upperBound {
                if s[i] == 96, let close = s[(i + 1)..<r.upperBound].firstIndex(of: 96) {
                    emit(i, close + 1, .string)
                    i = close + 1
                } else { i += 1 }
            }
        }
    }

    mutating func markup() {
        let open = Array("<!--".utf16), close = Array("-->".utf16)
        var i = 0
        while i < s.count {
            guard s[i] == 60 else { i += 1; continue }
            if matches(open, i) {
                let end = find(close, from: i + 4)
                emit(i, end, .comment)
                i = end
                continue
            }
            var j = i + 1
            if j < s.count, s[j] == 47 || s[j] == 33 || s[j] == 63 { j += 1 }
            guard j < s.count, isIdentStart(s[j]) else { i += 1; continue }
            let nameStart = j
            while j < s.count, isIdent(s[j]) || s[j] == 45 || s[j] == 58 { j += 1 }
            emit(nameStart, j, .tag)
            while j < s.count, s[j] != 62, s[j] != 60 {
                if s[j] == 34 || s[j] == 39 {
                    let q = s[j]
                    var k = j + 1
                    while k < s.count, s[k] != q { k += 1 }
                    k = min(k + 1, s.count)
                    emit(j, k, .string)
                    j = k
                } else if isIdentStart(s[j]) {
                    var k = j + 1
                    while k < s.count, isIdent(s[k]) || s[k] == 45 || s[k] == 58 { k += 1 }
                    emit(j, k, .type)
                    j = k
                } else { j += 1 }
            }
            i = j
        }
    }
}
