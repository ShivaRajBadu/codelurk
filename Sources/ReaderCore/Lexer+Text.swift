import Foundation

/// Text with marks for people, and files made of instructions line by line.
extension Lexer {
    // MARK: Markdown

    mutating func markdown() {
        if spells("---\n", i), let yaml = Language.named("yaml") { // Settings at the top
            let e = find([10, 45, 45, 45], from: i + 3)
            if e < end || e >= 7 && spells("\n---", e - 4) {
                mark(i, i + 3, .comment)
                i += 4
                read(yaml, to: e - 3, wantsNames: false)
                mark(e - 3, e, .comment)
                i = e
            }
        }
        while i < end {
            lineStart = i
            let e = lineEnd(i), a = skipSpaces(i)
            let next = min(e + 1, end)
            if let length = fence(a, e) { codeBlock(a, e, length); continue }
            i = next
            guard a < e else { continue }
            if s[a] == 35 {
                var b = a
                while b < e, s[b] == 35 { b += 1 }
                if b - a <= 6, b == e || s[b] == 32 || s[b] == 9 { heading(a, b, e, b - a); continue }
            }
            if s[a] == 62 { mark(a, e, .comment); continue }
            var p = a
            if [45, 42, 43].contains(s[a]), at(a + 1) == 32, a + 1 < e { mark(a, a + 1, .keyword); p = a + 1 }
            else if s[a] &- 48 < 10 { while p < e, s[p] &- 48 < 10 { p += 1 }; if at(p) == 46 || at(p) == 41, at(p + 1) == 32 { p += 1; mark(a, p, .keyword) } else { p = a } }
            if p == a, isUnderline(next) { mark(a, e, .heading); add(a, e, "heading", title: string(a, e), level: s[next] == 61 ? 1 : 2) }
            else { inline(p, e) }
        }
    }
    /// Whether a line of "=" or "-" makes the line above it a heading.
    private func isUnderline(_ from: Int) -> Bool {
        let sign = at(from)
        guard sign == 61 || sign == 45, from > i - 1, from < end else { return false }
        var k = from
        while at(k) == sign { k += 1 }
        return k - from > 1 && (skipSpaces(k) == end || at(skipSpaces(k)) == 10)
    }

    /// How many signs open a block of code here. "```npm install```" on one line isn't one.
    private func fence(_ a: Int, _ e: Int) -> Int? {
        guard at(a) == 96 || at(a) == 126 else { return nil }
        var b = a
        while b < e, s[b] == s[a] { b += 1 }
        if b - a < 3 { return nil }
        if s[a] == 96 { for k in b..<max(b, e) where s[k] == 96 { return nil } }
        return b - a
    }
    private mutating func codeBlock(_ a: Int, _ e: Int, _ length: Int) {
        let sign = s[a], from = min(e + 1, end)
        mark(a, e, .comment)
        var close = from
        while close < end {
            let p = skipSpaces(close), b = lineEnd(close)
            var k = p
            while k < b, s[k] == sign { k += 1 }
            if k - p >= length, skipSpaces(k) >= b { break }
            close = min(b + 1, end)
        }
        let hint = string(a + length, min(e, a + length + 60)).trimmingCharacters(in: .whitespaces).lowercased().split { " {,:".contains($0) }.first.map(String.init) ?? ""
        i = from
        if let l = Language.named(hint), !l.isProse { read(l, to: close, wantsNames: false) } else { markLines(from, close, .string) }
        i = close
        let b = lineEnd(close)
        mark(close, b, .comment)
        i = min(b + 1, end)
    }

    private mutating func heading(_ a: Int, _ from: Int, _ e: Int, _ level: Int) {
        mark(a, e, .heading)
        let title = string(from, e).trimmingCharacters(in: CharacterSet(charactersIn: "#= \t"))
        if !title.isEmpty { add(a, e, "heading", title: title, level: level) }
    }

    /// `code` and links inside a line
    private mutating func inline(_ a: Int, _ e: Int) {
        var k = a, noTick = false
        while k < e {
            if s[k] == 96, !noTick {
                var b = k
                while b < e, s[b] == 96 { b += 1 }
                let width = b - k // As many signs end it as began it.
                var run = 0
                while b < e, run != width || s[b] == 96 { run = s[b] == 96 ? run + 1 : 0; b += 1 }
                if run == width { mark(k, b, .string); k = b; continue }
                k += width
                noTick = true
                continue
            } else if s[k] == 93, at(k + 1) == 40 {
                var b = k + 2
                while b < e, s[b] != 41, s[b] != 32 { b += 1 }
                if at(b) == 41 { mark(k + 2, b, .variable) }
                k = b
                continue
            }
            k += 1
        }
    }

    // MARK: reStructuredText, AsciiDoc and Org

    mutating func document() {
        let kind = language.names[0]
        var levels: [UInt16] = [] // In reStructuredText the first kind of underline is the highest.
        while i < end {
            lineStart = i
            let e = lineEnd(i), a = skipSpaces(i), next = min(e + 1, end)
            i = next
            guard a < e else { continue }
            let c = s[a]
            var text = a
            if kind == "rst" {
                if next < end, c > 32, let line = underline(next), lineEnd(next) - next >= e - a, underline(lineStart) == nil {
                    if !levels.contains(line) { levels.append(line) }
                    heading(a, a, e, levels.firstIndex(of: line)! + 1)
                    lineStart = next
                    mark(next, lineEnd(next), .heading)
                    i = min(lineEnd(next) + 1, end)
                    continue
                }
                if spells(".. ", a) {
                    var k = a + 3
                    while k < e, s[k] != 58 { k += 1 }
                    if at(k) == 58, at(k + 1) == 58 { mark(a, k + 2, .keyword); mark(skipSpaces(k + 2), e, .string) } else { mark(a, e, .comment) }
                    continue
                }
                if c == 58 { var k = a + 1; while k < e, s[k] != 58, s[k] != 96 { k += 1 }; if at(k) == 58 { mark(a, k + 1, .property); text = k + 1 } }
            } else {
                let sign: UInt16 = kind == "org" ? 42 : 61
                if c == sign, a == lineStart {
                    var b = a
                    while b < e, s[b] == sign { b += 1 }
                    if at(b) == 32 { heading(a, b, e, b - a); if let n = names.last, n.start == a { names[names.count - 1].title = n.title?.trimmingCharacters(in: CharacterSet(charactersIn: "* ")) }; continue }
                }
                if kind == "org" {
                    if spells("#+begin_src", a) || spells("#+BEGIN_SRC", a) { block(a, e, hint: string(skipSpaces(a + 11), nameEnd(skipSpaces(a + 11)))) { l, p in l.spells("#+end_src", p) }; continue }
                    if spells("#+", a) { mark(a, e, .keyword); continue }
                    if c == 35 { mark(a, e, .comment); continue }
                } else {
                    if spells("//", a) { mark(a, e, .comment); continue }
                    if spells("----", a), a == lineStart { block(a, e, hint: "") { l, p in l.spells("----", p) }; continue }
                    if c == 58 { var k = a + 1; while k < e, s[k] != 58 { k += 1 }; if k < e { mark(a, k + 1, .property); text = k + 1 } }
                    if c == 91 { mark(a, e, .attribute); continue }
                }
            }
            if [45, 42, 43].contains(c), at(a + 1) == 32 { mark(a, a + 1, .keyword) }
            inline(text, e)
        }
    }
    /// The sign that a whole line is made of.
    private func underline(_ a: Int) -> UInt16? {
        let c = at(a), e = lineEnd(a)
        guard e - a >= 3, "=-~^\"'`#*+.:_".utf16.contains(c) else { return nil }
        for k in a..<e where s[k] != c { return nil }
        return c
    }
    private mutating func block(_ a: Int, _ e: Int, hint: String, _ isEnd: (Lexer, Int) -> Bool) {
        mark(a, e, .comment)
        let from = min(e + 1, end)
        var to = from
        while to < end, !isEnd(self, skipSpaces(to)) { to = min(lineEnd(to) + 1, end) }
        i = from
        if let l = Language.named(hint), !l.isProse { read(l, to: to, wantsNames: false) } else { markLines(from, to, .string) }
        lineStart = to
        mark(to, lineEnd(to), .comment)
        i = min(lineEnd(to) + 1, end)
    }

    // MARK: Makefiles

    mutating func makefile() {
        let shell = Language.named("bash")
        while i < end {
            lineStart = i
            let from = i, p = skipSpaces(i)
            var e = lineEnd(i)
            if at(from) == 9, names.last != nil {
                while e < end, e > from, s[e - 1] == 92 { e = lineEnd(e + 1) }
                var a = p
                while a < e, s[a] == 64 || s[a] == 45 || s[a] == 43 { a += 1 }
                mark(p, a, .attribute)
                i = a
                if let shell { read(shell, to: e, wantsNames: false) }
                if let n = names.indices.last { names[n].last = e }
                i = min(e + 1, end)
                continue
            }
            defer { i = min(max(i, e) + 1, end) }
            if p >= e { continue }
            if s[p] == 35 { mark(p, e, .comment); continue }
            let word = string(p, min(e, nameEnd(p)))
            if ["include", "sinclude", "ifeq", "ifneq", "ifdef", "ifndef", "else", "endif", "define", "endef", "export", "unexport", "override", "vpath"].contains(word) { mark(p, p + word.utf16.count, .keyword); variables(p, e); continue }
            // What comes first, "=" or ":", tells a variable from a target.
            var k = p, depth = 0
            while k < e {
                if s[k] == 40 || s[k] == 123 { depth += 1 } else if s[k] == 41 || s[k] == 125 { depth -= 1 }
                if depth <= 0, s[k] == 61 || s[k] == 58 { break }
                k += 1
            }
            guard k < e else { variables(p, e); continue }
            if s[k] == 61 || at(k + 1) == 61 || at(k + 1) == 58 && at(k + 2) == 61 {
                var b = k
                while b > p, [32, 63, 43, 33, 58].contains(s[b - 1]) { b -= 1 }
                mark(p, b, .variable)
                if p == from { add(p, b, "variable") }
                while e < end, e > from, s[e - 1] == 92 { e = lineEnd(e + 1) }
                variables(k + 1, e)
            } else {
                var b = k
                while b > p, s[b - 1] == 32 { b -= 1 }
                mark(p, b, s[p] == 46 ? .attribute : .definition)
                if s[p] != 46 || b - p > 1 && !isWord("PHONY", p + 1) { add(p, b, "target") }
                while e < end, e > from, s[e - 1] == 92 { e = lineEnd(e + 1) }
                variables(k + 1, e)
            }
        }
    }
    /// $(name) and comments in a line that isn't for the shell
    private mutating func variables(_ a: Int, _ e: Int) {
        var k = a
        while k < e {
            if s[k] == 10 { lineStart = k + 1 }
            if s[k] == 35, k > a, s[k - 1] <= 32 { mark(k, lineEnd(k), .comment); k = lineEnd(k); continue }
            guard s[k] == 36, k + 1 < e else { k += 1; continue }
            var b = k + 2
            if s[k + 1] == 40 || s[k + 1] == 123 {
                var depth = 1
                while b < e, depth > 0, s[b] != 10 { if s[b] == 40 || s[b] == 123 { depth += 1 } else if s[b] == 41 || s[b] == 125 { depth -= 1 }; b += 1 }
            }
            mark(k, min(b, e), .variable)
            k = b
        }
    }

    // MARK: Containers

    mutating func dockerfile() {
        let shell = Language.named("bash")
        while i < end {
            lineStart = i
            let a = skipSpaces(i)
            var e = lineEnd(i)
            defer { i = min(max(i, e) + 1, end) }
            if a >= e { continue }
            if s[a] == 35 { mark(a, e, .comment); continue }
            // An instruction goes on after "\", also past comments.
            while e < end, e > a {
                var b = e
                while b > a, s[b - 1] == 32 { b -= 1 }
                let isComment = at(skipSpaces(wholeLineStart(e))) == 35
                if s[b - 1] != 92, !(isComment && wholeLineStart(e) > a) { break }
                e = lineEnd(e + 1)
            }
            let b = min(nameEnd(a), e)
            mark(a, b, .keyword)
            i = b
            guard let shell else { continue }
            if isWord("from", a) || isWord("FROM", a) {
                var p = skipSpaces(b)
                while at(p) == 45 { let q = p; while p < e, s[p] > 32 { p += 1 }; mark(q, p, .property); p = skipSpaces(p) }
                let image = p
                while p < e, s[p] > 32 { p += 1 }
                mark(image, p, .string)
                let word = skipSpaces(p), name = skipSpaces(nameEnd(word))
                var last = name
                while last < e, s[last] > 32 { last += 1 }
                if string(word, nameEnd(word)).lowercased() == "as", last > name { mark(word, nameEnd(word), .keyword); mark(name, last, .definition); add(name, last, "stage") }
                else { add(image, p, "stage") }
                i = e
            } else if ["RUN", "CMD", "ENTRYPOINT", "HEALTHCHECK", "SHELL"].contains(string(a, b).uppercased()) {
                var p = skipSpaces(b)
                while spells("--", p) { let q = p; while p < e, s[p] > 32 { p += 1 }; mark(q, p, .property); p = skipSpaces(p) }
                i = p
                // The text of a heredoc comes behind the instruction.
                var to = e, k = p
                while k + 2 < e, !(s[k] == 60 && s[k + 1] == 60) { k += 1 }
                if k + 2 < e {
                    var w = k + 2
                    while w < e, s[w] == 45 || s[w] == 34 || s[w] == 39 { w += 1 }
                    let mark = (w..<min(e, nameEnd(w))).map { s[$0] }
                    if !mark.isEmpty, patience > 0 { let found = find([10] + mark, from: e); if found < end || matches([10] + mark, found - mark.count - 1) { to = found } else { patience -= 10 } }
                }
                read(shell, to: to, wantsNames: false)
                e = max(e, to)
                i = e
            } else {
                while i < e {
                    let c = s[i], p = i
                    i += 1
                    if c == 10 { lineStart = i; let q = skipSpaces(i); if at(q) == 35 { i = lineEnd(q); mark(q, i, .comment) } }
                    else if c == 34 || c == 39 { while i < e, s[i] != c, s[i] != 10 { i += s[i] == 92 ? 2 : 1 }; i = min(i, end); if at(i) == c { i += 1 }; markLines(p, i, .string) }
                    else if c == 36 { if at(i) == 123 { while i < e, s[i] != 125, s[i] != 10 { i += 1 }; if at(i) == 125 { i += 1 } } else { i = nameEnd(i) }; mark(p, i, .variable) }
                    else if spells("--", p) { while i < e, s[i] > 32, s[i] != 61 { i += 1 }; mark(p, i, .property) }
                    else if c &- 48 < 10 { while i < e, isName(s[i]) || s[i] == 46 { i += 1 }; mark(p, i, .number) }
                    else if startsName(c) { while i < e, isName(s[i]) || s[i] == 45 { i += 1 }; if at(i) == 61 { mark(p, i, .property) } }
                }
            }
        }
    }
    private func wholeLineStart(_ e: Int) -> Int { var k = e; while k > 0, s[k - 1] != 10 { k -= 1 }; return k }

    // MARK: Gherkin

    mutating func scenarios() {
        while i < end {
            lineStart = i
            let a = skipSpaces(i), e = lineEnd(i)
            i = min(e + 1, end)
            guard a < e else { continue }
            if s[a] == 35 { mark(a, e, .comment); continue }
            if s[a] == 64 { mark(a, e, .attribute); continue }
            if spells("\"\"\"", a) { i = find([34, 34, 34], from: a + 3); markLines(a, i, .string); i = min(lineEnd(i) + 1, end); continue }
            var p = a
            for w in ["Feature:", "Rule:", "Background:", "Scenario Outline:", "Scenario Template:", "Scenario:", "Examples:", "Example:"] as [StaticString] where spells(w, a) {
                p = a + w.utf8CodeUnitCount
                mark(a, p, .keyword)
                let title = skipSpaces(p)
                if title < e { mark(title, e, .heading); add(title, e, String(describing: w).dropLast().lowercased()) }
                break
            }
            if p > a { continue }
            if s[a] == 124 { for k in a..<e where s[k] == 124 { mark(k, k + 1, .keyword) }; continue }
            for w in ["Given", "When", "Then", "And", "But", "*"] as [StaticString] where spells(w, a) { p = a + w.utf8CodeUnitCount; mark(a, p, .keyword); break }
            while p < e {
                let c = s[p]
                if c == 34 || c == 60 { let q = p; p += 1; while p < e, s[p] != (c == 34 ? 34 : 62) { p += 1 }; p = min(p + 1, e); mark(q, p, c == 34 ? .string : .variable) }
                else if c &- 48 < 10 { let q = p; while p < e, isName(s[p]) || s[p] == 46 { p += 1 }; mark(q, p, .number) } else { p += 1 }
            }
        }
    }
}
