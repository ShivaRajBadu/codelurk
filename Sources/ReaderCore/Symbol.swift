import Foundation

/// Something a file declares. Found from keywords and shapes rather than a full parser, so it is fast,
/// works in every supported language, and can miss unusual code.
public struct Symbol: Equatable {
    public let name: String
    public let kind: String
    public let line: Int32
    public let indent: Int

    private static let kinds: [String: String] = [
        "function": "function", "func": "function", "def": "function", "fn": "function", "fun": "function",
        "class": "class", "struct": "struct", "interface": "interface", "enum": "enum", "trait": "trait", "protocol": "protocol",
        "type": "type", "typealias": "type", "actor": "actor", "module": "module", "mod": "module", "namespace": "namespace",
        "object": "object", "union": "union", "record": "record", "extension": "extension",
        "const": "constant", "let": "variable", "var": "variable", "val": "variable", "static": "variable",
        "table": "table", "view": "view", "trigger": "trigger",
    ]

    private static let sqlModifiers: Set<Substring> = ["create", "or", "replace", "temp", "temporary", "unlogged", "materialized", "external", "global", "local", "virtual"]

    public static func list(_ text: SourceText, _ language: Language) -> [Symbol] {
        let s = text.units, tokens = Highlighter.tokens(text, language)
        var out: [Symbol] = []
        var line = 0

        func isWord(_ c: UInt16) -> Bool { (c | 32) &- 97 < 26 || c &- 48 < 10 || c == 95 || c == 36 || c > 127 }
        func string(_ a: Int, _ b: Int) -> String { String(decoding: s[a..<b], as: UTF16.self) }
        func skipSpaces(_ i: Int) -> Int { var i = i; while i < s.count, s[i] == 32 || s[i] == 9 { i += 1 }; return i }
        func wordEnd(_ i: Int) -> Int { var i = i; while i < s.count, isWord(s[i]) { i += 1 }; return i }
        func add(_ name: String, _ kind: String, at: Int) {
            while line + 1 < text.lineCount, text.lineStarts[line + 1] <= at { line += 1 }
            let start = text.lineStarts[line]
            if out.last?.line == Int32(line), out.last?.name == name { return }
            out.append(Symbol(name: name, kind: kind, line: Int32(line), indent: skipSpaces(start) - start))
        }

        for (i, t) in tokens.enumerated() {
            let start = Int(t.start), end = start + Int(t.length)
            switch t.kind {
            case .heading:
                let title = string(start, end).drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                if !title.isEmpty { add(title, "heading", at: start) }
            case .keyword:
                let raw = string(start, end), word = language.ignoreCase ? raw.lowercased() : raw
                guard let kind = kinds[word] else { continue }
                var p = skipSpaces(end)
                if language.isSQL {
                    // Only "create table x", not "alter table x" or a column called type.
                    var first = start
                    while first > 0, s[first - 1] != 10 { first -= 1 }
                    let leading = string(first, start).lowercased().split { $0 == " " || $0 == "\t" }
                    guard leading.first == "create", leading.allSatisfy(sqlModifiers.contains) else { continue }
                    while case let e = wordEnd(p), ["if", "not", "exists"].contains(string(p, e).lowercased()) { p = skipSpaces(e) }
                    var e = p
                    while e < s.count, isWord(s[e]) || s[e] == 46 || s[e] == 34 || s[e] == 96 { e += 1 }
                    if e > p { add(string(p, e).filter { $0 != "\"" && $0 != "`" }, kind, at: start) }
                    continue
                }
                let isFunction = kind == "function"
                if isFunction, p < s.count, s[p] == 40, word == "func" { // Go: func (r *Repo) Save()
                    while p < s.count, s[p] != 41, s[p] != 10 { p += 1 }
                    p = skipSpaces(min(p + 1, s.count))
                }
                while p < s.count, s[p] == 42 { p = skipSpaces(p + 1) } // JS generators
                let e = wordEnd(p)
                guard e > p, s[p] &- 48 >= 10 else { continue }
                // "const enum X" and "class func x" are declared by the next keyword.
                if !isFunction, i + 1 < tokens.count, tokens[i + 1].start == Int32(p), tokens[i + 1].kind == .keyword { continue }
                if word == "type" || word == "class", i > 0, tokens[i - 1].kind == .keyword, string(Int(tokens[i - 1].start), Int(tokens[i - 1].start + tokens[i - 1].length)) == "import" { continue }
                // "type = 1" and "module.exports" use the word as a name.
                if word == "type" || word == "module" || word == "object" || word == "record", start > 0, s[start - 1] == 46 { continue }
                if kind == "constant" || kind == "variable" {
                    var lineStart = start, lineEnd = e
                    while lineStart > 0, s[lineStart - 1] != 10 { lineStart -= 1 }
                    while lineEnd < s.count, s[lineEnd] != 10 { lineEnd += 1 }
                    let rest = string(e, min(lineEnd, e + 400))
                    let arrow = rest.contains("=>") && rest.prefix(3).contains("=") || rest.contains("= function") || rest.contains("= async")
                    // Local variables would drown everything else.
                    guard skipSpaces(lineStart) == lineStart || arrow else { continue }
                    add(string(p, e), arrow ? "function" : kind, at: start)
                } else { add(string(p, e), kind, at: start) }
            case .function where language.bracedFunctions:
                var before = start
                while before > 0, s[before - 1] == 32 { before -= 1 }
                if before > 0, [46, 64, 61, 40, 44, 33, 63].contains(s[before - 1]) { continue } // . @ = ( , ! ?
                if i > 0, tokens[i - 1].kind == .keyword {
                    let previous = string(Int(tokens[i - 1].start), Int(tokens[i - 1].start + tokens[i - 1].length))
                    if ["new", "return", "throw", "await", "else"].contains(previous), Int(tokens[i - 1].start + tokens[i - 1].length) == before { continue }
                }
                var p = end, depth = 0
                let limit = min(s.count, end + 2000)
                while p < limit { if s[p] == 40 { depth += 1 } else if s[p] == 41 { depth -= 1; if depth == 0 { break } }; p += 1 }
                guard p < limit else { continue }
                p += 1
                // Between ")" and "{" only a return type or a word like "const" may appear.
                let bodyLimit = min(s.count, p + 200)
                while p < bodyLimit, isWord(s[p]) || [32, 9, 10, 58, 60, 62, 91, 93, 124, 38, 44, 46].contains(s[p]) { p += 1 }
                if p < bodyLimit, s[p] == 123 { add(string(start, end), "function", at: start) }
            default: break
            }
        }
        return out
    }
}
