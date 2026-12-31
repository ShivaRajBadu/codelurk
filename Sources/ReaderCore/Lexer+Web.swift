import Foundation

/// Pages, templates and style sheets.
extension Lexer {
    // MARK: Pages

    /// HTML and XML, with scripts, styles and template code in their own languages.
    mutating func markup() {
        let inserts = Self.inserts(language), isWeb = language.family == "web" || !inserts.isEmpty
        if traits.contains(.bareCode), !hasMark(inserts) { if let l = inserts.first?.language { read(l, to: end) }; return }
        if traits.contains(.braceCode), spells("---", skipBlank(i)) { // The code at the top of an Astro page
            i = skipBlank(i)
            mark(i, i + 3, .comment)
            i += 3
            let e = find([10, 45, 45, 45], from: i)
            if let l = Language.named("typescript") { read(l, to: e < end || endsWith("\n---", e) ? e - 3 : e) }
            mark(i, min(i + 3, end), .comment)
            i = min(i + 3, end)
        }
        while i < end {
            let c = s[i]
            if c == 10 { i += 1; lineStart = i; continue }
            if c < 64, c != 60 { i += 1; continue }
            if insert(inserts) { continue }
            if c == 64, traits.contains(.atWords), startsName(at(i + 1)) || at(i + 1) == 123 || at(i + 1) == 40 { atWord(); continue }
            guard c == 60 else { i += 1; continue }
            if spells("<!--", i) { let a = i; i = find([45, 45, 62], from: i + 4); markLines(a, i, .comment); continue }
            if spells("<![CDATA[", i) { let a = i; i = find([93, 93, 62], from: i + 9); markLines(a, i, .string); continue }
            var j = i + 1
            if at(j) == 47 || at(j) == 33 || at(j) == 63 { j += 1 }
            guard startsName(at(j)) else { i += 1; continue }
            let isClosing = j > i + 1, a = j
            while j < end, isName(s[j]) || s[j] == 45 || s[j] == 58 || s[j] == 46 { j += 1 }
            mark(a, j, .tag)
            i = j
            let lang = attributes(inserts)
            guard !isClosing, isWeb, at(i) == 62, s[i - 1] != 47 else { continue }
            if isWord("script", a) { embed(lang.isEmpty ? "javascript" : lang, until: "</script") }
            else if isWord("style", a) { embed(lang.isEmpty ? "css" : lang, until: "</style") }
            else if isWord("template", a), lang == "pug" { embed(lang, until: "</template") }
        }
    }
    private func endsWith(_ word: StaticString, _ e: Int) -> Bool { e >= word.utf8CodeUnitCount && spells(word, e - word.utf8CodeUnitCount) }
    private func hasMark(_ inserts: [Insert]) -> Bool {
        for k in i..<max(i, end) where inserts.contains(where: { $0.open[0] == s[k] && matches($0.open, k) }) { return true }
        return false
    }

    /// Reads attributes up to ">", and returns what lang="…" says.
    private mutating func attributes(_ inserts: [Insert]) -> String {
        var lang = "", last = (0, 0)
        while i < end, s[i] != 62, s[i] != 60 || inserts.contains(where: { matches($0.open, i) }) {
            let c = s[i], a = i
            if c == 10 { i += 1; lineStart = i }
            else if c >= 64 || c == 60, insert(inserts) {}
            else if c == 34 || c == 39 {
                let name = string(last.0, last.1)
                // Vue writes code in attributes.
                if name.hasPrefix(":") || name.hasPrefix("@") || name.hasPrefix("v-") || name.hasPrefix("#"), traits.contains(.keys), let js = Language.named("typescript") {
                    i += 1
                    var e = i
                    while e < end, s[e] != c { e += 1 }
                    read(js, to: e, wantsNames: false)
                    i = min(e + 1, end)
                    continue
                }
                var from = i
                i += 1
                while i < end, s[i] != c {
                    if s[i] >= 60, inserts.contains(where: { matches($0.open, i) }) { markLines(from, i, .string); if !insert(inserts) { i += 1 }; from = i } else { i += 1 }
                }
                i = min(i + 1, end)
                markLines(from, i, .string)
                if name == "lang" || name == "type" { lang = string(a + 1, min(i - 1, a + 40)) }
            } else if startsName(c) || (c == 58 || c == 64 || c == 35) && startsName(at(i + 1)) {
                i += 1
                while i < end, isName(s[i]) || [45, 58, 46, 64].contains(s[i]) { i += 1 }
                mark(a, i, .property)
                last = (a, i)
            } else { i += 1 }
        }
        return lang
    }

    private mutating func embed(_ lang: String, until close: StaticString) {
        i += 1
        var e = i
        while e < end, !(s[e] == 60 && spells(close, e)) { e += 1 }
        // type="module" is a script like any other, and type="text/x-template" isn't one.
        let title = lang.split(separator: "/").last.map(String.init) ?? lang
        if let l = Language.named(title == "module" ? "javascript" : title.hasSuffix("+json") ? "json" : title) { read(l, to: e, wantsNames: l.names[0] != "json") }
        i = e
    }

    // MARK: Code between marks

    struct Insert { let open: [UInt16]; let close: String; let language: Language?; let kind: TokenKind }
    /// Entries such as "<%= %> ruby", or "{# #} comment".
    private static func inserts(_ l: Language) -> [Insert] {
        l.inserts.map { entry in
            let p = entry.parts
            return Insert(open: Array(p[0].utf16), close: p[1], language: p[2] == "comment" ? nil : Language.named(p[2]), kind: .comment)
        }
    }
    private mutating func insert(_ inserts: [Insert]) -> Bool {
        for m in inserts where m.open[0] == s[i] && matches(m.open, i) {
            let a = i
            if let l = m.language {
                i += m.open.count
                mark(a, i, .attribute)
                read(l, to: end, stop: m.close)
                if i < end { let b = i; i += m.close.utf16.count; mark(b, i, .attribute) }
            } else { i = find(Array(m.close.utf16), from: i + m.open.count); markLines(a, i, .comment) }
            return true
        }
        return false
    }

    /// @if (…) in Blade and Razor
    private mutating func atWord() {
        let a = i
        i = nameEnd(i + 1)
        if a > 0, isName(s[a - 1]) { return } // An address
        let isRazor = language.names[0] == "razor"
        let isName = isRazor && at(i) != 40 && ![123, 40].contains(at(skipSpaces(i))) && !["model", "using", "page", "inject", "inherits", "section", "functions", "code", "namespace", "attribute", "implements", "layout"].contains(string(a + 1, i))
        mark(a, max(i, a + 1), isName ? .variable : .keyword)
        if i == a + 1 || at(i) == 40 || at(skipSpaces(i)) == 40, let l = Language.named(isRazor ? "csharp" : "php-code") {
            let p = skipSpaces(i)
            guard at(p) == 40 || at(p) == 123, patience > 0 else { return }
            let close: UInt16 = s[p] == 40 ? 41 : 125
            var k = p + 1, depth = 1
            let limit = min(end, p + 20_000)
            while k < limit {
                if s[k] == 34 || s[k] == 39 { let q = s[k]; var b = k + 1; while b < limit, s[b] != q, s[b] != 10 { b += s[b] == 92 ? 2 : 1 }; if at(b) == q { k = b + 1; continue } }
                if s[k] == s[p] { depth += 1 } else if s[k] == close { depth -= 1; if depth == 0 { break } }
                k += 1
            }
            guard k < limit else { patience -= 10; return }
            i = p + 1
            read(l, to: k)
            i = k + 1
        }
    }

    // MARK: Style sheets

    mutating func styles() {
        let isIndented = language.names[0] == "sass", hasLineComments = language.names[0] != "css"
        while i < end {
            let c = s[i]
            if c == 10 { i += 1; lineStart = i; continue }
            if c <= 32 || c == 59 { i += 1; continue }
            if c == 47, at(i + 1) == 42 { let a = i; i = find([42, 47], from: i + 2); markLines(a, i, .comment); continue }
            if c == 47, at(i + 1) == 47, hasLineComments { let a = i; i = lineEnd(i); mark(a, i, .comment); continue }
            if c == 125 {
                i += 1
                if let f = frames.popLast(), f.name >= 0 { names[Int(f.name)].last = i }
                continue
            }
            if c == 123 { frames.append(Frame(close: 125)); i += 1; continue }
            // What ends the statement tells what it is.
            let a = i
            var e = i, depth = 0
            while e < end {
                let d = s[e]
                if d == 34 || d == 39 { e += 1; while e < end, s[e] != d, s[e] != 10 { e += s[e] == 92 ? 2 : 1 }; e += 1; continue }
                if d == 47, at(e + 1) == 42 { e = find([42, 47], from: e + 2); continue }
                if d == 47, at(e + 1) == 47, hasLineComments, s[e - 1] != 58 { e = lineEnd(e); continue }
                if d == 40 { depth += 1 } else if d == 41 { depth -= 1 }
                if d == 35 || d == 64, at(e + 1) == 123 { while e < end, s[e] != 125, s[e] != 10 { e += 1 }; e += 1; continue } // #{$name}
                if d == 123 || d == 125 || (d == 59 && depth <= 0) || (isIndented && d == 10) { break }
                e += 1
            }
            e = min(e, end)
            var colon = a
            while colon < e, s[colon] != 58, s[colon] != 32, s[colon] != 10 { colon += 1 }
            let isRule = at(e) == 123 || isIndented && !(at(skipSpaces(colon)) == 58 && (at(colon + 1) == 32 || s[a] == 36))
            if s[a] == 64 { // @media, and @name: value in Less
                i = a + 1
                while i < e, isName(s[i]) || s[i] == 45 { i += 1 }
                if at(skipSpaces(i)) == 58 { mark(a, i, .variable) } else {
                    mark(a, i, .keyword)
                    let p = skipSpaces(i)
                    if isWord("mixin", a + 1) || isWord("function", a + 1) || isWord("keyframes", a + 1) || isWord("layer", a + 1), startsName(at(p)) || at(p) == 45 {
                        i = p
                        while i < e, isName(s[i]) || s[i] == 45 { i += 1 }
                        mark(p, i, .definition)
                        add(p, i, string(a + 1, nameEnd(a + 1)))
                    }
                }
                styleValue(e)
            } else if isRule {
                var b = e
                while b > a, s[b - 1] <= 32 { b -= 1 }
                add(a, b, "selector", title: string(a, min(b, a + 200)).split(whereSeparator: \.isWhitespace).joined(separator: " "))
                selector(e)
            } else {
                i = a
                while i < e, isName(s[i]) || s[i] == 45 { i += 1 }
                if at(a) == 36 || at(a) == 45 && at(a + 1) == 45 { mark(a, i, .variable) } else { mark(a, i, .property) }
                if i == a { i += 1 }
                styleValue(e)
            }
            i = max(i, e)
            if at(i) == 123, i < end {
                var f = Frame(close: 125)
                if wantsNames, let n = names.last, n.start >= a { f.name = Int32(names.count - 1) }
                frames.append(f)
                i += 1
            }
        }
    }

    private mutating func selector(_ e: Int) {
        while i < e {
            let c = s[i], a = i
            i += 1
            if c == 10 { lineStart = i }
            else if c == 46 || c == 35 || c == 37 {
                if at(i) == 123 { while i < e, s[i] != 125, s[i] != 10 { i += 1 }; if at(i) == 125 { i += 1 }; mark(a, i, .variable); continue }
                while i < e, isName(s[i]) || s[i] == 45 || s[i] == 92 { i += s[i] == 92 ? 2 : 1 }
                i = min(i, end)
                markLines(a, i, .type)
            } else if c == 58 {
                while i < e, isName(s[i]) || s[i] == 45 || s[i] == 58 { i += 1 }
                mark(a, i, .keyword)
            } else if c == 91 {
                while i < e, s[i] != 93, s[i] != 61, s[i] != 10 { i += 1 }
                mark(a + 1, i, .property)
            } else if c == 34 || c == 39 { while i < e, s[i] != c, s[i] != 10 { i += 1 }; if at(i) == c { i += 1 }; markLines(a, i, .string) }
            else if c == 47, at(i) == 42 { i = min(find([42, 47], from: i + 1), e); markLines(a, i, .comment) }
            else if c == 47, at(i) == 47 { i = min(lineEnd(i), e); mark(a, i, .comment) }
            else if startsName(c) { while i < e, isName(s[i]) || s[i] == 45 { i += 1 }; mark(a, i, .tag) }
        }
    }

    private mutating func styleValue(_ e: Int) {
        while i < e {
            let c = s[i], a = i
            i += 1
            if c == 10 { lineStart = i }
            else if c == 34 || c == 39 { while i < e, s[i] != c, s[i] != 10 { i += s[i] == 92 ? 2 : 1 }; i = min(i, end); if at(i) == c { i += 1 }; markLines(a, i, .string) }
            else if c == 47, at(i) == 42 { i = min(find([42, 47], from: i + 1), end); markLines(a, i, .comment) }
            else if c == 47, at(i) == 47, s[a - 1] != 58, language.names[0] != "css" { i = min(lineEnd(i), e); mark(a, i, .comment) }
            else if c == 35 { while i < e, isName(s[i]) { i += 1 }; mark(a, i, .number) }
            else if c &- 48 < 10 || (c == 46 || c == 45) && (at(i) &- 48 < 10 || at(i) == 46) { while i < e, isName(s[i]) || s[i] == 46 || s[i] == 37 { i += 1 }; mark(a, i, .number) }
            else if c == 33 { while i < e, isName(s[i]) { i += 1 }; mark(a, i, .keyword) }
            else if c == 36 || c == 64 || (c == 45 && at(i) == 45) { while i < e, isName(s[i]) || s[i] == 45 { i += 1 }; mark(a, i, .variable) }
            else if startsName(c) || c == 45 {
                while i < e, isName(s[i]) || s[i] == 45 { i += 1 }
                if at(i) == 40 {
                    mark(a, i, .function)
                    if isWord("url", a), at(i + 1) != 34, at(i + 1) != 39 { let p = i + 1; while i < e, s[i] != 41, s[i] != 10 { i += 1 }; mark(p, i, .string) }
                }
            }
        }
    }

    // MARK: Pug and Haml

    mutating func outline() {
        let isPug = language.names[0] == "pug"
        while i < end {
            lineStart = i
            let e = lineEnd(i), a = skipSpaces(i), next = min(e + 1, end)
            i = next
            if a >= e { continue }
            let c = s[a]
            if spells("//", a) || spells("-#", a) || c == 47 { // Lines further in belong to it.
                var to = next
                while to < end { let p = skipSpaces(to); if p < end, s[p] != 10, p - to <= a - lineStart { break }; to = min(lineEnd(to) + 1, end) }
                i = to
                markLines(a, to, .comment)
                continue
            }
            if c == 45 || c == 61 { i = a + 1; if let l = Language.named(isPug ? "javascript" : "ruby") { read(l, to: e, wantsNames: false) }; i = next; continue }
            if c == 124 || c == 58 { mark(a, a + 1, .keyword); continue }
            var p = c == 37 ? a + 1 : a
            if startsName(at(p)) {
                let b = p
                while p < e, isName(s[p]) || s[p] == 45 { p += 1 }
                let isWord = isPug && ["if", "else", "each", "for", "while", "case", "when", "default", "include", "extends", "block", "mixin", "doctype", "unless"].contains(string(b, p))
                mark(b, p, isWord ? .keyword : .tag)
                if isWord { continue }
            } else if ![35, 46].contains(at(p)) { continue }
            while at(p) == 35 || at(p) == 46, p + 1 < e { let b = p; p += 1; while p < e, isName(s[p]) || s[p] == 45 { p += 1 }; mark(b, p, .type) }
            if at(p) == 40 || at(p) == 123 {
                let close: UInt16 = s[p] == 40 ? 41 : 125
                var k = p, depth = 0
                let limit = min(end, p + 5_000)
                while k < limit { if s[k] == s[p] { depth += 1 } else if s[k] == close { depth -= 1; if depth == 0 { break } }; k += 1 }
                guard k < limit else { continue }
                i = p + 1
                if close == 41 { let old = end; end = k; _ = attributes([]); end = old } else if let l = Language.named("ruby") { read(l, to: k, wantsNames: false) }
                i = max(next, min(lineEnd(k) + 1, end))
                p = k + 1
            }
            if at(p) == 61 { let after = i; i = p + 1; if let l = Language.named(isPug ? "javascript" : "ruby") { read(l, to: lineEnd(p), wantsNames: false) }; i = after }
        }
    }
}
