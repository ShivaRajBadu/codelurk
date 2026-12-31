import Foundation

/// Files that hold settings and data, read line by line.
extension Lexer {
    // MARK: JSON

    mutating func json() {
        var depth = 0
        while i < end {
            let c = s[i]
            switch c {
            case 34, 39:
                let a = i
                i += 1
                while i < end, s[i] != c, s[i] != 10 { i += s[i] == 92 && at(i + 1) != 10 ? 2 : 1 }
                i = s[min(i, end - 1)] == c && i < end ? i + 1 : min(i, end)
                var next = i
                while next < end, s[next] == 32 { next += 1 }
                if next < end, s[next] == 58 { key(a, i, a + 1, max(a + 1, i - 1), depth) } else { mark(a, i, .string) }
            case 123, 91: openData(&depth)
            case 125, 93:
                i += 1
                depth -= 1
                if let f = frames.popLast(), f.name >= 0, wantsNames { names[Int(f.name)].last = i }
            case 47 where at(i + 1) == 47: let a = i; i = lineEnd(i); mark(a, i, .comment)
            case 47 where at(i + 1) == 42: let a = i; i = find([42, 47], from: i + 2); markLines(a, i, .comment)
            case 48...57:
                let a = i
                while i < end, isName(s[i]) || s[i] == 46 || ((s[i] == 45 || s[i] == 43) && s[i - 1] | 32 == 101) { i += 1 }
                mark(a, i, .number)
            case 65...90, 95, 97...122:
                let a = i
                i = nameEnd(i)
                if at(skipSpaces(i)) == 58 { key(a, i, a, i, depth) } else if isWord("true", a) || isWord("false", a) || isWord("null", a) { mark(a, i, .constant) }
            default: i += 1
            }
        }
    }
    private mutating func openData(_ depth: inout Int) {
        var f = Frame(close: 0)
        // Only the keys at the top have names, so only their brackets matter.
        if depth == 1, wantsNames, let n = names.last, n.last == n.end { f.name = Int32(names.count - 1) }
        frames.append(f)
        i += 1
        depth += 1
    }
    private mutating func key(_ a: Int, _ b: Int, _ from: Int, _ to: Int, _ depth: Int) {
        mark(a, b, .property)
        if depth == 1 { add(from, to, "key") }
    }

    // MARK: YAML

    mutating func yaml() {
        /// Where the keys above stand: a block of text below a key reaches further in than the key.
        var top = "", isPlainBlock = false
        while i < end {
            lineStart = i
            let e = lineEnd(i)
            var p = skipSpaces(i)
            let indent = p - i
            defer { i = min(max(i, e) + 1, end) }
            if p >= e { continue }
            if s[p] == 35 { mark(p, e, .comment); continue }
            if indent == 0, spells("---", p) || spells("...", p) { mark(p, p + 3, .comment); p = skipSpaces(p + 3) }
            var keyIndent = indent
            while at(p) == 45, p + 1 >= e || s[p + 1] == 32 { mark(p, p + 1, .keyword); p = skipSpaces(p + 1); keyIndent = p - lineStart }
            var last = ""
            if let colon = yamlKey(p, e) {
                var a = p, b = colon
                while b > a, s[b - 1] == 32 { b -= 1 }
                mark(a, b, .property)
                if b - a > 1, s[a] == 34 || s[a] == 39 { a += 1; b -= 1 }
                last = b - a < 60 ? string(a, b) : ""
                if keyIndent == 0 { top = last; add(a, b, "key") }
                else if ["jobs", "services"].contains(top), names.last.map({ $0.kind == "key" || skipSpaces(lineStart) == a && indentOf($0.start) >= keyIndent }) == true { add(a, b, top == "jobs" ? "job" : "service") }
                p = skipSpaces(colon + 1)
            }
            // Text that stands below its key
            while p < e, s[p] == 38 || s[p] == 42 || s[p] == 33 { // &name, *name, !type
                let a = p
                while p < e, s[p] > 32, s[p] != 44, s[p] != 93, s[p] != 125 { p += 1 }
                mark(a, p, s[a] == 33 ? .type : .variable)
                p = skipSpaces(p)
            }
            isPlainBlock = p < e && (s[p] == 124 || s[p] == 62)
            if isPlainBlock {
                mark(p, p + 1, .keyword)
                let from = min(e + 1, end)
                var to = from
                while to < end {
                    let q = skipSpaces(to)
                    if q < end, s[q] != 10, q - to <= (keyIndent > indent && last.isEmpty ? indent : keyIndent) { break }
                    to = min(lineEnd(to) + 1, end)
                }
                i = from
                let isScript = ["run", "script", "before_script", "after_script", "command", "shell"].contains(last)
                if isScript, let shell = Language.named("bash") { read(shell, to: to, wantsNames: false) } else { markLines(from, to, .string) }
                for line in [from] where line < to { continued.append(line) }
                i = to
                if to > from { i = to - 1 }
                continue
            }
            i = p
            yamlValue(e)
        }
    }
    private func indentOf(_ place: Int) -> Int { var k = place; while k > 0, s[k - 1] != 10 { k -= 1 }; return place - k }

    /// The ":" behind a key, or nil.
    private func yamlKey(_ a: Int, _ e: Int) -> Int? {
        guard a < e, ![91, 93, 123, 125, 44, 35, 38, 42, 33, 124, 62, 37, 64, 96].contains(s[a]) || s[a] == 42 else { return nil }
        var k = a
        if s[a] == 34 || s[a] == 39 {
            k += 1
            while k < e, s[k] != s[a] { k += s[k] == 92 && s[a] == 34 ? 2 : 1 }
            k = skipSpaces(k + 1)
            return k < e && s[k] == 58 ? k : nil
        }
        while k < e {
            if s[k] == 58, k + 1 >= e || s[k + 1] == 32 { return k }
            if s[k] == 35, s[k - 1] == 32 { return nil }
            k += 1
        }
        return nil
    }

    /// The value behind a key, which can hold lists and texts of several lines.
    private mutating func yamlValue(_ e: Int) {
        var depth = 0, stop = e
        while i < stop {
            let c = s[i], a = i
            if c == 10 { i += 1; lineStart = i; continued.append(i); stop = lineEnd(i); continue }
            if c <= 32 { i += 1; continue }
            if c == 35, a == lineStart || s[a - 1] <= 32 { i = stop; mark(a, i, .comment) }
            else if c == 34 || c == 39 {
                let limit = min(end, a + 20_000)
                i += 1
                while i < limit, s[i] != c || c == 39 && at(i + 1) == 39 { i += s[i] == 92 && c == 34 || s[i] == 39 && c == 39 ? 2 : 1 }
                i = min(i + 1, end)
                if a + 20_000 <= i { i = stop }
                let isKey = depth > 0 && at(i) == 58
                markLines(a, i, isKey ? .property : .string)
                if i > stop { stop = lineEnd(i) }
            } else if c == 91 || c == 123 { depth += 1; i += 1 }
            else if c == 93 || c == 125 { depth -= 1; i += 1 }
            else if c == 36 || c == 123, let b = template(a, stop) { i = b; mark(a, b, .variable) }
            else {
                while i < stop, !(s[i] == 35 && s[i - 1] == 32), depth == 0 || ![44, 93, 125, 91, 123].contains(s[i]), !(s[i] == 36 && at(i + 1) == 123), depth == 0 || s[i] != 58 || at(i + 1) > 32 { i += 1 }
                if i == a { i += 1; continue }
                var b = i
                while b > a, s[b - 1] == 32 { b -= 1 }
                if depth > 0, at(i) == 58 { mark(a, b, .property) } else { plainValue(a, b) }
            }
            if i >= stop, depth > 0, stop < end { i = stop } // A list goes on in the next line.
            if i >= stop, depth > 0, stop < end, s[stop] == 10 { i = stop + 1; lineStart = i; continued.append(i); stop = lineEnd(i) }
        }
    }
    /// The end of "${{ … }}" and "{{ … }}".
    private func template(_ a: Int, _ e: Int) -> Int? {
        let from = s[a] == 36 ? a + 1 : a
        guard at(from) == 123 else { return nil }
        var k = from
        let e = min(e, a + 500)
        while k < e { if s[k] == 125 { return at(k + 1) == 125 ? k + 2 : k + 1 }; k += 1 }
        return nil
    }
    /// Numbers and words such as "true". Anything else is plain text.
    private mutating func plainValue(_ a: Int, _ b: Int) {
        if b - a <= 5, ["true", "false", "yes", "no", "on", "off", "null", "none", "~"].contains(string(a, b).lowercased()) { mark(a, b, .constant); return }
        let first = s[a] == 45 || s[a] == 43 ? a + 1 : a
        guard b - a < 30, first < b, s[first] &- 48 < 10 else { return }
        for k in first..<b where !(isName(s[k]) || s[k] == 46 || s[k] == 58) { return }
        mark(a, b, .number)
    }

    // MARK: Lines of "name = value"

    mutating func settings() {
        let isShell = language.names[0] == "dotenv"
        while i < end {
            lineStart = i
            let e = lineEnd(i)
            var p = skipSpaces(i)
            i = min(e + 1, end)
            if p >= e { continue }
            if s[p] == 35 || s[p] == 59 || s[p] == 33 && !isShell { mark(p, e, .comment); continue }
            if s[p] == 91 {
                var b = p
                while b < e, s[b] != 93 { b += 1 }
                b = min(b + 1, e)
                mark(p, b, .heading)
                if b - p > 2 { add(p + 1, b - 1, "section") }
                continue
            }
            if isShell, isWord("export", p) { mark(p, p + 6, .keyword); p = skipSpaces(p + 6) }
            var k = p
            while k < e, s[k] != 61, !(s[k] == 58 && !isShell) { k += 1 }
            var b = k
            while b > p, s[b - 1] == 32 || s[b - 1] == 9 { b -= 1 }
            mark(p, b, .property)
            if isShell || names.isEmpty || names.last?.kind == "key" { add(p, b, "key") }
            guard k < e else { continue }
            var a = skipSpaces(k + 1), v = e
            if at(a) == 34 || at(a) == 39 {
                let q = s[a], from = a
                var z = a + 1
                let limit = isShell ? min(end, a + 20_000) : e
                while z < limit, s[z] != q { z += s[z] == 92 ? 2 : 1 }
                if z < limit { z += 1; markLines(a, z, .string); i = max(i, min(lineEnd(z) + 1, end)); a = z; v = lineEnd(z) } else { mark(from, e, .string); continue }
            }
            let all = v
            for z in a..<max(a, v) where (s[z] == 35 || s[z] == 59) && s[z - 1] <= 32 { v = z; break }
            let comment = v
            while v > a, s[v - 1] <= 32 { v -= 1 }
            if v > a { plainValue(a, v) }
            mark(comment, all, .comment)
        }
    }

    // MARK: Patches

    mutating func patch() {
        /// Lines still to come in the present part, so "--- x" that was removed isn't taken for a file name.
        var old = 0, new = 0
        while i < end {
            lineStart = i
            let a = i, e = lineEnd(i), c = at(a)
            i = min(e + 1, end)
            if a == e { if old > 0 { old -= 1; new -= 1 }; continue }
            if old > 0 || new > 0 {
                if c == 43 { mark(a, e, .added); new -= 1; continue }
                if c == 45 { mark(a, e, .removed); old -= 1; continue }
                if c == 32 { old -= 1; new -= 1; continue }
                if c == 92 { mark(a, e, .comment); continue }
                old = 0; new = 0
            }
            if spells("@@", a) {
                var k = a + 2, counts: [Int] = []
                while k < e, s[k] != 64 {
                    if s[k] == 45 || s[k] == 43 {
                        var n = 0, size = 1
                        k += 1
                        while k < e, s[k] &- 48 < 10 { k += 1 }
                        if at(k) == 44 { k += 1; while k < e, s[k] &- 48 < 10, n < 100_000_000 { n = n * 10 + Int(s[k] - 48); k += 1 }; size = n }
                        counts.append(size)
                    } else { k += 1 }
                }
                (old, new) = (counts.first ?? 0, counts.count > 1 ? counts[1] : 0)
                k = min(e, k + 2)
                mark(a, k, .attribute)
                mark(skipSpaces(k), e, .function)
            } else if spells("diff ", a) || spells("Index: ", a) {
                mark(a, e, .heading)
                var from = e
                while from > a, s[from - 1] != 32, s[from - 1] != 47 || !spells(" b/", from - 3) { from -= 1 }
                add(from, e, "file")
            } else if spells("--- ", a) || spells("+++ ", a) || spells("*** ", a) { mark(a, e, .heading) }
            else if c == 43 || c == 62 { mark(a, e, .added) } // Also without counts, as other programs write them
            else if c == 45 || c == 60 { mark(a, e, .removed) }
            else if c == 33 { mark(a, e, .variable) }
            else if c != 32 { mark(a, e, c &- 48 < 10 ? .attribute : .comment) }
        }
    }

    // MARK: Lists of file names, and git's own files

    mutating func patterns() {
        while i < end {
            lineStart = i
            let p = skipSpaces(i), e = lineEnd(i)
            i = min(e + 1, end)
            guard p < e else { continue }
            if s[p] == 35 { mark(p, e, .comment) } else if s[p] == 33 { mark(p, e, .removed) }
            else {
                // "*.png binary" in .gitattributes, "/src @team" in CODEOWNERS
                var k = p
                while k < e, s[k] > 32 { k += s[k] == 92 ? 2 : 1 }
                if k < e { mark(p, k, .string); mark(skipSpaces(k), e, .property) }
            }
        }
    }

    mutating func commitMessage() {
        var isFirstLine = true
        while i < end {
            lineStart = i
            let a = i, e = lineEnd(i)
            if spells("# ------------------------ >8", a) || spells("diff --git ", a) { if at(a) == 35 { mark(a, e, .comment); i = min(e + 1, end) }; patch(); return }
            i = min(e + 1, end)
            if at(a) == 35 { mark(a, e, .comment) } else if a < e, isFirstLine { mark(a, e, .heading); isFirstLine = false }
            else if a < e, s[a] &- 65 < 26 { // Signed-off-by: …
                var k = a
                while k < e, isName(s[k]) || s[k] == 45 { k += 1 }
                if at(k) == 58, at(k + 1) == 32, k - a > 3 { mark(a, k, .property) }
            }
        }
    }

    mutating func rebaseList() {
        while i < end {
            lineStart = i
            let a = skipSpaces(i), e = lineEnd(i)
            i = min(e + 1, end)
            if at(a) == 35 { mark(a, e, .comment); continue }
            let b = min(e, nameEnd(a)), c = skipSpaces(b), d = min(e, nameEnd(c))
            mark(a, b, .keyword)
            if c < e { mark(c, d, .constant) }
        }
    }

    // MARK: Requests

    mutating func requests() {
        var isBody = false, hasTitle = false
        while i < end {
            lineStart = i
            let a = skipSpaces(i), e = lineEnd(i), next = min(e + 1, end)
            i = next
            if spells("###", a) { mark(a, e, .heading); isBody = false; let t = skipSpaces(a + 3); hasTitle = t < e; if hasTitle { add(t, e, "request") }; continue }
            if at(a) == 35 || spells("//", a) { mark(a, e, .comment); continue }
            if isBody {
                // Everything up to the next ### is sent.
                var to = a
                while to < end, !spells("###", to) { to = min(lineEnd(to) + 1, end) }
                i = a
                if at(a) == 123 || at(a) == 91, let json = Language.named("json") { read(json, to: to, wantsNames: false) }
                i = to
                isBody = false
                continue
            }
            if a >= e { isBody = names.last != nil || !out.isEmpty; continue }
            if at(a) == 64 { let b = min(nameEnd(a + 1), e); mark(a, b, .variable); continue }
            var k = a
            while k < e, isName(s[k]) || s[k] == 45 { k += 1 }
            if at(k) == 58 { mark(a, k, .property) }
            else if at(k) == 32 { mark(a, k, .keyword); mark(skipSpaces(k), e, .string); if !hasTitle { add(a, e, "request") }; hasTitle = true }
        }
    }
}
