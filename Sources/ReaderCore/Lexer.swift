import Foundation

/// Reads a text once from start to end, and finds what to colour and which names are declared.
///
/// It knows how things are written, not what they mean, so it never fails on broken code. Nothing here calls itself for
/// nested code: open brackets and the text around `${…}` wait in `frames`. Looking ahead is limited, so the time stays in
/// proportion to the length of the text.
struct Lexer {
    /// A bracket, a tag, or a text that is interrupted by code.
    struct Frame {
        /// The character that ends it. Tags have numbers of their own.
        var close: UInt16
        /// The text that goes on afterwards, or -1.
        var rule: Int16 = -1, hashes: Int16 = 0
        /// The token of the name in front, -1 for none, or -2 for a keyword.
        var callee: Int32 = -1
        /// The declared name that ends here, or -1.
        var name: Int32 = -1
        /// Holds statements, so methods can't be declared in it.
        var isBody = false
        /// What each line declares, as in Go's "const (".
        var lists: String?
    }
    /// Something that is declared.
    struct Name {
        /// The name itself.
        var start: Int, end: Int
        var kind: String
        /// Shown instead of the name.
        var title: String?
        /// Where it was last seen to go on.
        var last: Int
        /// How deep a heading is.
        var level = 0
    }

    static let tag: UInt16 = 1, tagText: UInt16 = 2

    let s: UnsafePointer<UInt16>
    var i = 0
    /// Where the language being read ends.
    var end: Int
    var out: [Token] = []
    var names: [Name] = []
    var language: Language
    var r: Rules
    var traits: Language.Traits
    var frames: [Frame] = []
    var lineStart = 0
    /// Lines that begin inside brackets or a text, so their indentation means nothing.
    var continued: [Int] = []
    /// Lines with nothing but a comment, which may stand anywhere.
    var remarks: [Int] = []
    /// Ends the language early, as "%>" does in a template.
    var stop: [UInt16] = []
    private var stopSign: UInt16 = 0xFFFF
    var isStopped = false
    /// Off for code that is only an example.
    var wantsNames = true

    /// Whether what came before is a value, so "/" divides and "<" compares.
    var value = false
    /// The last name that could be called, and where its bracket would be.
    var callee: Int32 = -1, calleeEnd = -1
    var keywordEnd = -1, keywordStart = 0
    /// The last bracket that closed, for "name(…) {".
    private var closed = (callee: Int32(-1), end: -1, depth: 0)
    /// The last declared name, while its end hasn't been found.
    var pending = -1, pendingDepth = 0
    private var importEnd = -1, typedefDepth = -1, sawCreate = false
    /// Texts of a single line that are interrupted by code.
    private var shortTexts = 0
    private var heredocs: [(word: [UInt16], hasNames: Bool)] = []
    /// How often a guess may still turn out wrong. Keeps odd files from taking long.
    var patience = 200

    init(_ s: UnsafePointer<UInt16>, _ count: Int, _ language: Language) {
        self.s = s
        end = count
        self.language = language
        r = language.rules
        traits = language.traits
        out.reserveCapacity(count / 16)
    }

    mutating func start() {
        if end > 1, s[0] == 35, s[1] == 33, at(2) != 91 { i = lineEnd(0); mark(0, i, .comment) }
        language.read(&self)
    }

    /// Reads a part in another language, up to `end` or the sign that stops it.
    mutating func read(_ other: Language, to end: Int, stop: String = "", wantsNames: Bool = true) {
        // Emptied, so that everything found so far isn't copied for each small part of a page.
        var old = self
        (old.out, old.names, old.continued, old.remarks) = ([], [], [], [])
        self.end = min(end, old.end)
        (language, r, traits) = (other, other.rules, other.traits)
        self.stop = Array(stop.utf16)
        stopSign = self.stop.first ?? 0xFFFF
        isStopped = false
        self.wantsNames = wantsNames && old.wantsNames
        (frames, pending, value, calleeEnd, keywordEnd, closed.end, typedefDepth, shortTexts, heredocs) = ([], -1, false, -1, -1, -1, -1, 0, [])
        other.read(&self)
        let done = self
        self = old
        (i, out, names, lineStart, continued, remarks, patience) = (done.i, done.out, done.names, done.lineStart, done.continued, done.remarks, done.patience)
        isStopped = false
    }

    // MARK: Small steps

    @inline(__always) func isName(_ c: UInt16) -> Bool { c < 128 ? r.kinds[Int(c)] & Rules.inName != 0 : c != 160 }
    @inline(__always) func startsName(_ c: UInt16) -> Bool { c < 128 ? r.kinds[Int(c)] & 7 == Rules.name : c != 160 }
    @inline(__always) func at(_ i: Int) -> UInt16 { i < end ? s[i] : 0 }
    func skipSpaces(_ i: Int) -> Int { var i = i; while i < end, s[i] == 32 || s[i] == 9 { i += 1 }; return i }
    /// Also skips line ends, but only so far.
    func skipBlank(_ i: Int) -> Int { var i = i; let limit = min(end, i + 300); while i < limit, s[i] <= 32 { i += 1 }; return i }
    func nameEnd(_ i: Int) -> Int { var i = i; while i < end, isName(s[i]) { i += 1 }; return i }
    func lineEnd(_ i: Int) -> Int { var i = i; while i < end, s[i] != 10 { i += 1 }; return i }
    func string(_ a: Int, _ b: Int) -> String { String(decoding: UnsafeBufferPointer(start: s + a, count: max(0, b - a)), as: UTF16.self) }
    func matches(_ p: [UInt16], _ i: Int) -> Bool {
        if i + p.count > end { return false }
        for k in 0..<p.count where s[i + k] != p[k] { return false }
        return true
    }
    /// Whether these letters stand here, in small letters or capitals.
    func spells(_ word: StaticString, _ i: Int) -> Bool {
        if i + word.utf8CodeUnitCount > end { return false }
        for k in 0..<word.utf8CodeUnitCount { let c = s[i + k], w = UInt16(word.utf8Start[k]); if c != w, c | 32 != w || c &- 65 > 57 { return false } }
        return true
    }
    /// The same, but only for a whole word.
    func isWord(_ word: StaticString, _ i: Int) -> Bool { spells(word, i) && !isName(at(i + word.utf8CodeUnitCount)) }
    /// Behind the next place where these characters stand, or the end.
    func find(_ p: [UInt16], from: Int) -> Int {
        var i = from
        while i + p.count <= end { if s[i] == p[0], matches(p, i) { return i + p.count }; i += 1 }
        return end
    }
    /// The last character before a place that isn't a space, on the same line.
    func before(_ i: Int) -> UInt16 { var k = i - 1; while k >= lineStart, s[k] == 32 || s[k] == 9 { k -= 1 }; return k >= lineStart ? s[k] : 10 }
    private var firstPlace = (line: -1, place: 0)
    /// Whether only spaces come before a place on its line.
    mutating func isFirst(_ i: Int) -> Bool {
        if firstPlace.line != lineStart { firstPlace = (lineStart, skipSpaces(lineStart)) }
        return i <= firstPlace.place
    }

    /// Colours a part of one line.
    @inline(__always) mutating func mark(_ a: Int, _ b: Int, _ kind: TokenKind) {
        if b > a { out.append(Token(start: Int32(truncatingIfNeeded: a), length: Int32(truncatingIfNeeded: b - a), kind: kind)) }
    }
    /// Colours a part that may have several lines.
    mutating func markLines(_ a: Int, _ b: Int, _ kind: TokenKind) {
        var from = a, k = a
        while k < b {
            if s[k] == 10 { mark(from, k, kind); from = k + 1; lineStart = from; if from < end { continued.append(from) } }
            k += 1
        }
        mark(from, b, kind)
    }

    /// Remembers a declared name.
    mutating func add(_ a: Int, _ b: Int, _ kind: String, title: String? = nil, level: Int = 0) {
        if wantsNames, b > a { names.append(Name(start: a, end: b, kind: kind, title: title, last: b, level: level)) }
    }
    /// The same, and waits for its end.
    mutating func open(_ a: Int, _ b: Int, _ kind: String, title: String? = nil) {
        add(a, b, kind, title: title)
        if wantsNames { pending = names.count - 1; pendingDepth = frames.count }
    }

    // MARK: Code

    mutating func code() {
        while i < end, !isStopped {
            if let f = frames.last, f.close <= Self.tagText { if f.close == Self.tag { readTag() } else { readTagText() }; continue }
            let c = s[i]
            if c == stopSign, stop.count > 1 || frames.isEmpty, matches(stop, i) { isStopped = true; return }
            let k = c < 128 ? r.kinds[Int(c)] : c == 160 ? Rules.space : Rules.name
            if k & Rules.special != 0, special(c) { continue }
            switch k & 7 {
            case Rules.space: i += 1
            case Rules.newline: newline()
            case Rules.name: word()
            case Rules.digit: number()
            case Rules.open: openBracket(c)
            case Rules.close: closeBracket(c)
            default:
                if c == 59 { semicolon() }
                i += 1
                value = false
            }
        }
    }

    private mutating func number() {
        let a = i
        let isHex = s[i] == 48 && at(i + 1) | 32 == 120
        i += 1
        while i < end {
            let c = s[i]
            if isName(c) { i += 1; if !isHex, c | 32 == 101, at(i) == 45 || at(i) == 43, at(i + 1) &- 48 < 10 { i += 1 } }
            else if c == 46, at(i + 1) &- 48 < 10 { i += 1 }
            else if c == 39, traits.contains(.directives), isName(at(i + 1)) { i += 1 } // 1'000 in C++
            else { break }
        }
        if !traits.contains(.prose) { mark(a, i, .number) }
        value = true
    }

    private mutating func newline() {
        i += 1
        lineStart = i
        if !heredocs.isEmpty { readHeredocs() }
        if shortTexts > 0 { // A text of one line ends here, whatever is still open in it.
            while let f = frames.popLast(), shortTexts > 0 { if f.rule >= 0, !r.quotes[Int(f.rule)].lines { shortTexts -= 1 } }
            shortTexts = 0
        }
        if language.ends == .indent { if !frames.isEmpty { continued.append(i) } }
        else if pending >= 0, pendingDepth == frames.count { checkEnd() }
        value = false
    }

    /// Whether the last declared name goes on in the next line.
    private mutating func checkEnd() {
        let n = names[pending]
        if n.kind == "variable" || n.kind == "constant" || n.kind == "type" {
            var k = i - 2
            while k > n.start, s[k] == 32 || s[k] == 9 { k -= 1 }
            if ![61, 62, 44, 40, 43, 124, 38, 63, 58].contains(s[k]), ![46, 63, 58, 124, 61, 38].contains(at(skipBlank(i))) { pending = -1 }
        } else if n.last > n.end { // The brackets behind a name are closed. A body may follow.
            let k = skipBlank(i), c = at(k)
            if ![123, 58, 45, 61, 44].contains(c), !["where", "throws", "const", "noexcept", "implements", "extends", "with"].contains(string(k, min(nameEnd(k), k + 12))) { pending = -1 }
        }
    }

    private mutating func semicolon() {
        if pending >= 0, pendingDepth >= frames.count { names[pending].last = i; pending = -1 }
        sawCreate = false
        if typedefDepth == frames.count {
            typedefDepth = -1
            var a = i
            while a > lineStart, isName(s[a - 1]) { a -= 1 }
            if a < i, startsName(s[a]) {
                if let t = out.last, Int(t.start) == a { out[out.count - 1].kind = .definition } else if Int(out.last.map { $0.start + $0.length } ?? 0) <= a { mark(a, i, .definition) }
                if names.last.map({ string($0.start, $0.end) }) != string(a, i) { add(a, i, "type") }
            }
        }
    }

    // MARK: Brackets

    private mutating func openBracket(_ c: UInt16) {
        var f = Frame(close: c == 40 ? 41 : c == 91 ? 93 : 125)
        if c == 40 {
            f.callee = calleeEnd == i ? callee : keywordEnd >= 0 && skipSpaces(keywordEnd) == i ? -2 : -1
        } else if c == 123 {
            f.isBody = opensBody()
        }
        if pending >= 0, pendingDepth == frames.count {
            // "let x = 1" and then "if y {" on the next line have nothing to do with each other.
            f.name = Int32(pending)
            if c == 123, names[pending].kind == "function" { f.isBody = true }
            pending = -1
        }
        frames.append(f)
        i += 1
        value = false
    }

    /// Looks back from "{" for "name(…)", which declares a function in many languages.
    private mutating func opensBody() -> Bool {
        if keywordEnd >= 0, skipSpaces(keywordEnd) == i, ["else", "try", "do", "finally", "unsafe", "loop"].contains(string(keywordStart, keywordEnd)) { return true }
        let p = before(i)
        if p == 62, i > lineStart + 1 { var k = i - 1; while s[k] != 62 { k -= 1 }; if k > 0, s[k - 1] == 61 || s[k - 1] == 45 { return true } }
        guard closed.end >= 0, closed.depth == frames.count, i - closed.end < 300, traits.contains(.bracedFunctions) else { return false }
        // Between ")" and "{" only a return type or a word like "const" may appear. A new line may only hold such a word.
        var k = closed.end, isNew = false
        while k < i {
            let c = s[k]
            if c == 10 { isNew = true; k += 1 }
            else if isName(c) {
                let e = nameEnd(k)
                if isNew, !["throws", "where", "const", "noexcept", "override", "final"].contains(string(k, e)) { return false }
                k = e
            } else if [32, 9, 58, 60, 62, 91, 93, 124, 38, 44, 46, 63, 42, 45].contains(c) { k += 1 }
            else { return false }
        }
        guard closed.callee >= 0 else { return true }
        let t = Int(closed.callee), a = Int(out[t].start), b = a + Int(out[t].length)
        var from = a - 1
        while from > 0, s[from] == 32 { from -= 1 }
        let sign = from >= 0 ? s[from] : 10
        if [46, 64, 61, 40, 44, 33, 63, 91, 43, 47, 37].contains(sign) || (sign == 62 && from > 0 && s[from - 1] == 45) || (sign == 58 && (from == 0 || s[from - 1] != 58)) { return true }
        if t > 0, out[t - 1].kind == .keyword, Int(out[t - 1].start + out[t - 1].length) == from + 1 {
            let word = string(Int(out[t - 1].start), from + 1)
            if word == "new" { return false }
            if ["return", "throw", "await", "else", "case", "yield", "in", "goto", "delete", "extends"].contains(word) { return true }
        }
        if frames.last.map({ $0.isBody || $0.close != 125 }) ?? traits.contains(.methodsOnly) { return true }
        if out[t].kind == .function { out[t].kind = .definition }
        if names.last?.start != a { open(a, b, "function") }
        return true
    }

    private mutating func closeBracket(_ c: UInt16) {
        i += 1
        // Skips a few brackets that were never closed, but not the text around.
        var k = frames.count - 1
        let lowest = max(0, k - 8)
        while k >= lowest, frames[k].close != c { if frames[k].rule >= 0 || frames[k].close <= Self.tagText { k = -1; break }; k -= 1 }
        guard k >= lowest, k >= 0 else { value = true; return }
        let f = frames[k]
        frames.removeLast(frames.count - k)
        leave(f)
        if f.rule >= 0 {
            if !r.quotes[Int(f.rule)].lines { shortTexts -= 1 }
            readString(Int(f.rule), hashes: Int(f.hashes), from: i)
        }
    }
    private mutating func leave(_ f: Frame) {
        if pending >= 0, pendingDepth > frames.count { pending = -1 }
        closed = (f.callee, i, frames.count)
        value = f.close == 93 || f.close == 41 && f.callee != -2
        if f.name >= 0 {
            names[Int(f.name)].last = i
            let kind = names[Int(f.name)].kind
            if f.close != 125 || kind == "variable" || kind == "constant" { pending = Int(f.name); pendingDepth = frames.count }
        }
    }

    // MARK: Words

    private mutating func word() {
        let a = i
        var j = a, h: UInt32 = 0
        let folds = r.foldsCase
        while j < end {
            let c = s[j]
            guard isName(c) else { break }
            h = Rules.hash(h, folds && c &- 65 < 26 ? c | 32 : c)
            j += 1
        }
        i = j
        let next = at(j)
        let isMember = a > 0 && s[a - 1] == 46 && (a < 2 || s[a - 2] != 46)
        if j - a <= 2, traits.contains(.perlQuotes), ["q", "qq", "qw", "qr", "m", "s", "y", "tr"].contains(string(a, j)), readPerlQuote(a, j) { return }

        if traits.contains(.keys), next == 58 || next == 63 || next == 32, isKey(a, j) {
            mark(a, j, .property)
            if traits.contains(.functionValues), next == 58, isFunction(skipSpaces(j + 1)) { open(a, j, "function"); out[out.count - 1].kind = .definition }
            value = false
            return
        }
        if j - a < 40, !isMember, let w = r.word(s + a, j - a, hash: h), !w.isLoose || isUsed(j), !traits.contains(.hashWords) || !frames.isEmpty || a > 0 && s[a - 1] == 35 || keywordEnd > lineStart {
            if w.isTest { mark(a, j, .function); nameTest(j); (callee, calleeEnd, value) = (-1, j, true); return }
            if traits.contains(.lists), a == 0 || s[a - 1] != 40, w.kind == .keyword { value = true; return }
            mark(a, j, w.kind)
            let isEnd = w.declares != nil && keywordEnd >= lineStart && isWord("end", keywordStart) && skipSpaces(keywordEnd) == a
            if w.kind == .keyword { keywordStart = a; keywordEnd = j }
            value = w.isValue
            if spells("import", a), j == a + 6 { importEnd = lineEnd(j) }
            if traits.contains(.typedefs), spells("typedef", a) { typedefDepth = frames.count }
            if traits.contains(.creates) { if spells("create", a) { sawCreate = true; return } else if !sawCreate { return } }
            if let kind = w.declares, !isEnd { declare(kind) }
            return
        }
        value = true
        if traits.contains(.prose) { return }
        if !traits.isDisjoint(with: Self.lineTraits), readFirst(a, j) { return }

        var bracket = j
        if next == 32, traits.contains(.spacedCalls) { bracket = skipSpaces(j) }
        if next == 60, traits.contains(.bracedFunctions) { bracket = afterAngles(j) ?? j }
        if at(bracket) == 40 || (next == 33 && traits.contains(.macros) && at(j + 1) != 61) {
            callee = Int32(out.count); calleeEnd = bracket
            mark(a, j, .function)
            return
        }
        if traits.contains(.lists), a > 0, s[a - 1] == 40 { mark(a, j, .function); return }
        if s[a] &- 65 < 26, !traits.contains(.plainCapitals) { mark(a, j, isConstant(a, j) ? .constant : .type) }
        if traits.contains(.functionValues), next == 32 || next == 61 || next == 60 {
            var p = skipSpaces(j)
            if at(p) == 60, at(p + 1) == 45 { p += 1 } // R: name <- function
            var from = a // "exports.name = function"
            if isMember { while from > lineStart, a - from < 100, isName(s[from - 1]) || s[from - 1] == 46 { from -= 1 } }
            if at(p) == 61 || at(p) == 45, isFirst(from), isFunction(skipSpaces(p + 1)) {
                if out.last.map({ Int($0.start) == a }) == true { out.removeLast() }
                mark(a, j, .definition)
                open(a, j, "function")
            }
        }
    }
    private static let lineTraits: Language.Traits = [.settings, .blocks, .commands, .labels, .signatures, .clauses, .goDeclarations]

    private func isConstant(_ a: Int, _ b: Int) -> Bool {
        if b - a < 2 { return false }
        for k in a..<b where s[k] &- 97 < 26 { return false }
        return true
    }

    /// Whether a word is followed by something it could belong to, or is just a name.
    private func isUsed(_ j: Int) -> Bool {
        let p = skipSpaces(j), c = at(p)
        return p > j && (startsName(c) || [34, 39, 96, 123, 42, 91].contains(c)) && !isWord("in", p) && !isWord("of", p)
    }

    /// "name:" or "name?:" in front of a value.
    private mutating func isKey(_ a: Int, _ j: Int) -> Bool {
        var p = j
        if at(p) == 63 { p += 1 }
        if at(p) == 32 { p = skipSpaces(p) }
        guard at(p) == 58, at(p + 1) != 58 else { return false }
        // Ruby and Elixir write "name: value" anywhere, always with a space.
        if !r.starts[58].isEmpty { return p == j && (at(p + 1) == 32 || at(p + 1) == 10) && before(a) != 63 }
        guard frames.last?.close == 125 else { return false }
        let c = before(a)
        return ([123, 44, 59, 10].contains(c) || (keywordEnd >= lineStart && skipSpaces(keywordEnd) == a && !isWord("case", keywordStart))) && !isWord("default", a) && !isWord("case", a)
    }

    /// Whether a function is written here: "function", "async (a) =>", "a =>" or "(a, b): Type =>".
    private func isFunction(_ from: Int) -> Bool {
        var p = from
        if isWord("async", p) { p = skipSpaces(p + 5) }
        if isWord("function", p) || (isWord("sub", p) && at(skipSpaces(p + 3)) == 123) { return true }
        if at(p) == 60 { guard let q = afterAngles(p) else { return false }; p = q }
        let limit = min(end, p + 1_000)
        if at(p) == 40 {
            var depth = 0
            while p < limit { if s[p] == 40 { depth += 1 } else if s[p] == 41 { depth -= 1; if depth == 0 { break } }; p += 1 }
            guard p < limit else { return false }
            p = skipSpaces(p + 1)
            if at(p) == 58 { // The type of the result
                while p < limit, s[p] != 10, s[p] != 59, !(s[p] == 61 && at(p + 1) == 62) { p += 1 }
            }
        } else {
            guard startsName(at(p)) else { return false }
            p = skipSpaces(nameEnd(p))
        }
        return at(p) == 61 && at(p + 1) == 62
    }

    /// Behind "<A, B<C>>", or nil when it isn't a list of types.
    private func afterAngles(_ from: Int) -> Int? {
        var p = from, depth = 0
        let limit = min(end, from + 120)
        while p < limit {
            let c = s[p]
            if c == 60 { depth += 1 } else if c == 62 { if s[p - 1] != 61 { depth -= 1 }; if depth == 0 { return p + 1 } }
            else if !isName(c), ![32, 44, 46, 58, 63, 91, 93, 38, 42, 61, 124, 39].contains(c) { return nil }
            p += 1
        }
        return nil
    }

    /// Names that mean something because of where they stand on their line. Returns whether nothing is left to do.
    private mutating func readFirst(_ a: Int, _ j: Int) -> Bool {
        let first = isFirst(a), p = skipSpaces(j), c = at(p)
        if traits.contains(.commands) {
            if c == 61, p == j || traits.contains(.plainCapitals) { // x=1
                mark(a, j, .variable)
                if a == lineStart { add(a, j, "variable") }
                return true
            }
            let sign = before(a)
            let isAfterLine = first && lineStart > 1 && s[lineStart - 2] == 92
            if at(j) != 40, first && !isAfterLine || [124, 59, 38, 40, 96, 123, 33].contains(sign) && !first || (keywordEnd > lineStart && skipSpaces(keywordEnd) == a && !isWord("in", keywordStart) && !isWord("for", keywordStart) && !isWord("case", keywordStart)) { mark(a, j, .function); return true }
            return false
        }
        if let kind = frames.last?.lists, first {
            mark(a, j, kind == "type" ? .definition : .constant)
            add(a, j, kind)
            return true
        }
        guard first else { return false }
        if traits.contains(.settings), c == 61 && at(p + 1) != 61 || c == 46 || (c == 43 && at(p + 1) == 61) {
            var k = j, from = a
            while at(k) == 46, isName(at(k + 1)) { mark(from, k, .property); from = k + 1; k = nameEnd(from) }
            if at(skipSpaces(k)) == 61 {
                mark(from, k, .property)
                if a == lineStart, frames.isEmpty, traits.contains(.sections), names.last?.kind != "table" { add(a, j, "key") }
                i = k
                return true
            }
            while let t = out.last, Int(t.start) >= a { _ = t; out.removeLast() }
        }
        if traits.contains(.blocks), frames.last.map({ $0.close == 125 }) ?? true {
            var e = p
            while e < end, s[e] != 10, s[e] != 123, s[e] != 61, e - p < 300 { e += 1 }
            if at(e) == 123 {
                let labels = string(p, e).split { " \"\t".contains($0) }.joined(separator: ".")
                mark(a, j, .keyword)
                if !labels.isEmpty || frames.isEmpty {
                    let from = labels.isEmpty ? a : at(p) == 34 ? p + 1 : p
                    open(from, labels.isEmpty ? j : e, string(a, j), title: labels.isEmpty ? string(a, j) : labels)
                }
                return true
            }
        }
        guard a == lineStart else { return false }
        if traits.contains(.labels), at(j) == 58 { mark(a, j, .definition); add(a, j, "label"); return true }
        if traits.contains(.signatures), c == 58, frames.isEmpty { mark(a, j, .definition); add(a, j, "function"); return true }
        if traits.contains(.clauses), at(j) == 40, frames.isEmpty {
            var k = j, depth = 0
            let limit = min(end, j + 500)
            while k < limit { if s[k] == 40 { depth += 1 } else if s[k] == 41 { depth -= 1; if depth == 0 { break } }; k += 1 }
            k = skipBlank(k + 1)
            if at(k) == 45 && at(k + 1) == 62 || isWord("when", k) || at(k) == 58 && at(k + 1) == 45 {
                mark(a, j, .definition)
                if names.last.map({ string($0.start, $0.end) }) != string(a, j) { add(a, j, "function") }
                return true
            }
        }
        return false
    }

    /// Takes the name of a test from its first text: it("adds numbers").
    private mutating func nameTest(_ j: Int) {
        var p = j
        while at(p) == 46 { p = nameEnd(p + 1) }
        if at(p) == 40 { p = skipBlank(p + 1) } else if at(p) == 32, traits.contains(.spacedTests) { p = skipSpaces(p) } else { return }
        let q = at(p), a = p + 1
        guard q == 34 || q == 39 || q == 96 else { return }
        var b = a
        while b < end, s[b] != q, s[b] != 10, b - a < 200 { b += s[b] == 92 ? 2 : 1 }
        open(a, min(b, end), "test")
    }

    // MARK: Declared names

    /// Marks the name that a word such as "func" declares. The place is behind the word.
    private mutating func declare(_ kind: String) {
        let from = i
        var p = skipSpaces(from), kind = kind, isBracketed = false
        if traits.contains(.goDeclarations), at(p) == 40 {
            if kind != "function" { frames.append(Frame(close: 41, lists: kind)); i = p + 1; return }
            let e = lineEnd(p)
            while p < e, s[p] != 41 { p += 1 }
            p = skipSpaces(min(p + 1, end))
        } else if traits.contains(.bracketedNames), at(p) == 40, startsName(at(skipSpaces(p + 1))) {
            frames.append(Frame(close: 41))
            isBracketed = true
            p = skipSpaces(p + 1)
            i = p
        } else if at(p) == 46 { p = skipSpaces(p + 1) } // PROGRAM-ID. NAME in COBOL
        if at(p) == 60, let q = afterAngles(p) { p = skipSpaces(q) }
        while at(p) == 42 || at(p) == 33 { p = skipSpaces(p + 1) } // "function* x" in JavaScript, "function! x" in Vim
        if at(p) == 36, !r.starts[36].isEmpty { p += 1 } // (func $name in WebAssembly
        if traits.contains(.transposes), kind == "function" { // function result = name(x)
            var q = p
            while q < end, s[q] != 10, s[q] != 40, s[q] != 61 { q += 1 }
            if at(q) == 61 { p = skipSpaces(q + 1) }
        }
        if traits.contains(.curried) {
            while isWord("rec", p) || isWord("inline", p) || isWord("private", p) || isWord("mutable", p) || at(p) == 39 { // let rec f, type 'a tree
                let e = at(p) == 39 ? nameEnd(p + 1) : nameEnd(p)
                mark(p, e, at(p) == 39 ? .variable : .keyword)
                p = skipSpaces(e)
                i = e
            }
        }
        if traits.contains(.creates) { declareInDatabase(kind, p); return }
        if kind == "test" || at(p) == 96 {
            let q = at(p)
            guard q == 34 || q == 96 else { return }
            let a = p + 1
            var b = a
            while b < end, s[b] != q, s[b] != 10 { b += 1 }
            if q == 96 { i = at(b) == 96 ? b + 1 : b; mark(p, i, .definition) }
            open(a, b, kind)
            return
        }
        guard startsName(at(p)) else { return }
        var a = p, b = nameEnd(p)
        // "enum class X" and "class func x" are declared by the next word.
        if b - a < 40, case let h = (a..<b).reduce(UInt32(0), { Rules.hash($0, r.foldsCase && s[$1] &- 65 < 26 ? s[$1] | 32 : s[$1]) }), let w = r.word(s + a, b - a, hash: h), w.kind == .keyword, !w.isLoose || isUsed(b) {
            if kind != "function" || w.declares != nil && startsName(at(skipSpaces(b))) && b < skipSpaces(b) { return }
        }
        if importEnd >= p, kind != "module" { return }
        // "User.name", "A::b", "String.slug" and "M:open" are named after their last part.
        while true {
            var q = b
            if at(q) == 60, let e = afterAngles(q), at(e) == 46 || at(e) == 63 { q = e }
            if at(q) == 63 { q += 1 }
            if at(q) == 58, at(q + 1) == 58 { q += 1 } else if at(q) != 46, !(at(q) == 58 && traits.contains(.longBrackets)) { break }
            guard startsName(at(q + 1)) else { break }
            a = q + 1
            b = nameEnd(a)
        }
        while kind == "function", at(b) == 63 || at(b) == 33, traits.contains(.quoteWords), at(b + 1) != 61 { b += 1 } // valid? in Ruby
        if traits.contains(.needsBody), kind != "function", kind != "macro" {
            var q = skipBlank(b), words = 0
            while startsName(at(q)), words < 8 { // "class EXPORT Name final {"
                words += 1
                if !isWord("final", q) { a = q; b = nameEnd(q) }; q = skipBlank(nameEnd(q)) }
            guard at(q) == 123 || (at(q) == 58 && at(q + 1) != 58) else { return }
        }
        if kind == "type", case let c = at(skipBlank(b)), [0, 44, 125, 41, 93, 58, 59, 46].contains(c) || language.family == "web" && c != 61 && c != 60 { return }
        if kind == "constant" || kind == "variable" {
            let isLambda = traits.contains(.functionValues) && at(skipSpaces(b)) != 0 && isFunctionValue(b)
            // Local variables would drown everything else.
            let c = at(skipSpaces(b)), isCurried = traits.contains(.curried) && c != 61 && c != 58 && c != 44
            guard isLambda || isCurried || (lineStart < end && s[lineStart] != 32 && s[lineStart] != 9 && frames.isEmpty) else { return }
            if isLambda || isCurried { kind = "function" } else {
                open(a, b, kind)
                i = b
                value = true
                if isConstant(a, b) { mark(a, b, .constant) }
                return
            }
        }
        mark(a, b, .definition)
        open(a, b, kind)
        i = b
        value = true
        var bracket = b
        if at(b) == 60 { bracket = afterAngles(b) ?? b }
        callee = Int32(out.count - 1)
        calleeEnd = bracket
        if wantsNames, traits.contains(.lists), frames.count > (isBracketed ? 1 : 0) { frames[frames.count - (isBracketed ? 2 : 1)].name = Int32(names.count - 1); pending = -1 }
    }

    /// Whether "= (a) => …" follows, maybe after a type.
    private func isFunctionValue(_ from: Int) -> Bool {
        var p = skipSpaces(from)
        if at(p) == 58 {
            let limit = min(end, p + 300)
            while p < limit, s[p] != 10, s[p] != 59, !(s[p] == 61 && at(p + 1) != 62) { p += 1 }
        }
        return at(p) == 61 && at(p + 1) != 61 && isFunction(skipBlank(p + 1))
    }

    /// "create table if not exists public.users"
    private mutating func declareInDatabase(_ kind: String, _ from: Int) {
        var p = from
        while true { if isWord("if", p) || isWord("not", p) || isWord("exists", p) || isWord("concurrently", p) { p = skipSpaces(nameEnd(p)) } else { break } }
        var b = p
        while b < end, isName(s[b]) || [46, 34, 96, 91, 93].contains(s[b]) { b += 1 }
        guard b > p, !isWord("on", p) else { return }
        sawCreate = false
        mark(p, b, .definition)
        open(p, b, kind, title: string(p, b).filter { !"\"`[]".contains($0) })
        i = b
        value = true
    }

    // MARK: Texts, comments and signs

    /// Reads what begins with a character that has a meaning. Returns whether there was anything.
    private mutating func special(_ c: UInt16) -> Bool {
        let a = i
        for start in r.starts[Int(c)] {
            if start.open.count > 1, !matches(start.open, a) {
                guard case .string(let q) = start.action, r.quotes[q].hashes, matches(Array(start.open[..<r.quotes[q].prefix]), a) else { continue }
            }
            if start.place == .line, !isFirst(a) || (start.open.count > 1 && s[a] == 61 && a != lineStart) { continue }
            if start.place == .word, a > lineStart, s[a - 1] > 32, ![40, 41, 59, 124, 38, 123].contains(s[a - 1]) { continue }
            switch start.action {
            case .comment:
                if traits.contains(.longBrackets), let close = longBracket(a + start.open.count) { i = find(close, from: a + start.open.count); markLines(a, i, .comment); return true }
                i = commentEnd(a)
                if language.ends == .indent, isFirst(a) { remarks.append(lineStart) }
                traits.contains(.directives) ? markLines(a, i, .comment) : mark(a, i, .comment) // Comments of C can go on in the next line after "\".
            case .block(let close, let kind):
                i = blockEnd(start.open, close, a)
                markLines(a, i, kind)
            case .string(let q):
                var quote = r.quotes[q]
                if quote.hashes {
                    var k = a + quote.prefix, hashes = 0
                    while at(k) == 35, hashes < 20 { k += 1; hashes += 1 }
                    guard matches(Array(quote.open[quote.prefix...]), k) else { continue }
                    i = k + quote.open.count - quote.prefix
                    readString(q, hashes: hashes, from: a)
                    return true
                }
                if quote.fence {
                    var k = a + quote.open.count
                    while k < end, s[k] != 40, s[k] > 32, k - a < 24 { k += 1 }
                    guard at(k) == 40 else { continue }
                    quote.close = [41] + (a + quote.open.count..<k).map { s[$0] } + [34]
                    i = find(quote.close, from: k)
                    markLines(a, i, .string)
                    value = true
                    return true
                }
                if traits.contains(.characters) || traits.contains(.transposes) && value, c == 39, quote.open.count == 1 { continue }
                i = a + quote.open.count
                readString(q, hashes: 0, from: a)
            case .mark(let kind):
                guard readMark(c, kind) else { continue }
            }
            return true
        }
        switch c {
        case 39 where traits.contains(.characters): return readCharacter()
        case 47 where traits.contains(.patterns): return !value && readPattern()
        case 60:
            if traits.contains(.heredocs), at(a + 1) == 60, startHeredoc() { return true }
            guard traits.contains(.tags), !value, startsName(at(a + 1)) || at(a + 1) == 62 else { return false }
            let e = skipSpaces(nameEnd(a + 1))
            if at(e) == 44 || isWord("extends", e) { return false } // <T,>(x: T) => …
            openTag()
            return true
        case 91:
            if traits.contains(.longBrackets), let close = longBracket(a) { i = find(close, from: a); markLines(a, i, .string); value = true; return true }
            guard traits.contains(.sections), frames.isEmpty, isFirst(a) else { return false }
            i = lineEnd(a)
            var e = a
            while e < i, s[e] != 93 { e += 1 }
            while e < i, s[e] == 93 { e += 1 }
            i = e
            mark(a, e, .heading)
            let title = string(a, e).trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            if !title.isEmpty { add(a, e, "table", title: title) }
            return true
        case 35 where traits.contains(.directives) && isFirst(a): readDirective(); return true
        case 36 where traits.contains(.dollarQuotes):
            let e = nameEnd(a + 1)
            guard at(e) == 36, a == 0 || !isName(s[a - 1]) else { return false }
            let close = (a...e).map { s[$0] }, stop = find(close, from: e + 1)
            if wantsNames, matches(close, stop - close.count), stop - close.count > e, isWord("as", keywordStart) || isWord("do", keywordStart), skipBlank(keywordEnd) == a {
                // The body of a function is a text to SQL, but code to people.
                mark(a, e + 1, .attribute)
                i = e + 1
                read(language, to: stop - close.count, wantsNames: false)
                mark(stop - close.count, stop, .attribute)
            } else { markLines(a, stop, .string) }
            i = stop
            value = true
            return true
        case 37, 126:
            return traits.contains(.quoteWords) && (c == 126 || traits.contains(.patterns)) && readQuoteWord()
        case 43, 45:
            guard traits.contains(.selectors), isFirst(a), frames.isEmpty else { return false }
            let p = skipSpaces(a + 1)
            guard at(p) == 40 else { return false }
            var k = p
            while k < end, s[k] != 41, s[k] != 10 { k += 1 }
            k = skipSpaces(k + 1)
            guard startsName(at(k)) else { return false }
            let b = nameEnd(k)
            // The type in front keeps its colours.
            let stopped = end
            end = k; i = a + 1; code(); end = stopped
            i = b
            mark(k, b, .definition)
            open(k, b, "function")
            return true
        case 61 where traits.contains(.hashWords) && a == lineStart && frames.isEmpty:
            var b = a
            while at(b) == 61 { b += 1 }
            guard at(b) == 32 else { return false }
            i = lineEnd(a)
            mark(a, i, .heading)
            add(skipSpaces(b), i, "heading", level: b - a)
            return true
        case 92 where traits.contains(.backslashNames):
            i = max(a + 2, nameEnd(a + 1))
            i = min(i, end)
            if traits.contains(.prose), at(i) == 123 || at(i) == 42, let level = ["part", "chapter", "section", "subsection", "subsubsection", "paragraph"].firstIndex(of: string(a + 1, i)) {
                mark(a, i, .keyword)
                let from = min(i + (at(i) == 42 ? 2 : 1), end), e = lineEnd(from)
                var b = from, depth = 1
                while b < e { if s[b] == 123 { depth += 1 } else if s[b] == 125 { depth -= 1; if depth == 0 { break } }; b += 1 }
                mark(from, b, .heading)
                add(from, b, "heading", level: level + 1)
                i = b
                return true
            }
            if at(a + 1) == 10 { i = a + 1 } else { mark(a, i, startsName(at(a + 1)) ? .function : .constant) }
            return true
        default: return false
        }
    }

    private func commentEnd(_ a: Int) -> Int {
        var e = a
        while e < end, s[e] != 10 {
            if s[e] == stopSign, stop.count > 1, matches(stop, e) { return e }
            e += 1
            if at(e) == 10, s[e - 1] == 92, traits.contains(.directives) { e += 1 }
        }
        return min(e, end)
    }
    private func blockEnd(_ open: [UInt16], _ close: [UInt16], _ a: Int) -> Int {
        guard traits.contains(.nestedComments) else { return find(close, from: a + open.count) }
        var k = a + open.count, depth = 1
        while k < end {
            if s[k] == close[0], matches(close, k) { depth -= 1; k += close.count; if depth == 0 { return k } }
            else if s[k] == open[0], matches(open, k) { depth += 1; k += open.count }
            else { k += 1 }
        }
        return end
    }
    /// What ends "[[" or "[==[".
    private func longBracket(_ a: Int) -> [UInt16]? {
        var k = a + 1
        guard at(a) == 91 else { return nil }
        while at(k) == 61 { k += 1 }
        return at(k) == 91 ? [93] + [UInt16](repeating: 61, count: k - a - 1) + [93] : nil
    }

    /// Reads on in a text until it ends or is interrupted by code. `i` is behind its opening sign, and `a` is where to colour from.
    private mutating func readString(_ index: Int, hashes: Int, from a: Int) {
        let q = r.quotes[index], first = q.close[0], close = hashes == 0 ? q.close : q.close + [UInt16](repeating: 35, count: hashes)
        let c1 = q.inner.first?.open[0] ?? 0xFFFF, c2 = q.inner.last?.open[0] ?? 0xFFFF
        let escape = hashes == 0 ? q.escape : 0xFFFF
        var from = a, k = i
        value = true
        while k < end {
            let c = s[k]
            if c == c1 || c == c2 {
                var entered = false
                for p in q.inner where hashes > 0 || matches(p.open, k) {
                    if p.close == 0 { // "$name"
                        guard let e = nameInText(k) else { continue }
                        markLines(from, k, .string)
                        mark(k, e, .variable)
                        from = e; k = e; entered = true
                        break
                    }
                    if p.open.count == 1, at(k + 1) == p.open[0] { k += 2; entered = true; break } // {{ is a plain sign.
                    var start = k + p.open.count
                    if hashes > 0 { // \#( in a text with one #
                        start = k + 1
                        guard hashes == (0..<hashes).filter({ at(start + $0) == 35 }).count, at(start + hashes) == p.open.last! else { continue }
                        start += hashes + 1
                    }
                    markLines(from, k, .string)
                    frames.append(Frame(close: p.close, rule: Int16(index), hashes: Int16(hashes)))
                    if !q.lines { shortTexts += 1 }
                    i = start
                    value = false
                    return
                }
                if entered { continue }
            }
            if c == escape { k += 2; continue }
            if c == first, matches(close, k) {
                if q.doubles, at(k + close.count) == first { k += 2 * close.count; continue }
                k += close.count
                break
            }
            if c == 10, !q.lines { break }
            k += 1
        }
        i = min(k, end)
        let isKey = traits.contains(.quotedKeys) && at(skipSpaces(i)) == 58 || traits.contains(.settings) && at(skipSpaces(i)) == 61 && isFirst(from)
        markLines(from, i, isKey ? .property : .string)
    }

    /// The end of "$name", "${name:-x}" or "$1", or nil.
    private func nameInText(_ a: Int) -> Int? {
        let c = at(a + 1)
        if c == 123 {
            var k = a + 2, depth = 1
            let limit = min(end, k + 500)
            while k < limit, s[k] != 10 {
                if s[k] == 92, at(k + 1) != 10 { k += 2; continue }
                if s[k] == 123 { depth += 1 } else if s[k] == 125 { depth -= 1; if depth == 0 { return k + 1 } }
                k += 1
            }
            return nil
        }
        if startsName(c) { return nameEnd(a + 1) }
        return c &- 48 < 10 || c != 0 && [64, 63, 33, 42, 35, 45, 36].contains(c) ? a + 2 : nil
    }

    /// A sign in front of a name: $name, @name, :name.
    private mutating func readMark(_ c: UInt16, _ kind: TokenKind) -> Bool {
        let a = i
        if c == 36 {
            guard let e = nameInText(a) else { return false }
            i = e
        } else {
            var k = a + 1
            if c == 64, at(k) == 64 { k += 1 } // @@name in Ruby
            guard startsName(at(k)), c != 58 || a == 0 || !isName(s[a - 1]) && s[a - 1] != 58 && s[a - 1] != 41, !value || c != 38 && c != 37 || !traits.contains(.perlQuotes) else { return false }
            i = nameEnd(k)
            if c == 37, at(i) == 37, !traits.contains(.perlQuotes) { i += 1 } // %NAME% in Batch
            if kind == .attribute { while at(i) == 46, startsName(at(i + 1)) { i = nameEnd(i + 1) } }
            if kind == .keyword {
                keywordStart = k; keywordEnd = i
                mark(a, i, kind)
                let h = (k..<i).reduce(UInt32(0)) { Rules.hash($0, s[$1]) }
                value = false
                if let declared = r.word(s + k, i - k, hash: h)?.declares { declare(declared) }
                return true
            }
        }
        mark(a, i, kind)
        value = true
        return true
    }

    private mutating func readCharacter() -> Bool {
        let a = i
        if at(a + 1) == 92, at(a + 2) != 10 {
            var k = a + 3
            while k < end, s[k] != 39, s[k] != 10, k - a < 14 { k += 1 }
            if at(k) == 39 { i = k + 1; mark(a, i, .string); value = true; return true }
            return false
        }
        let length = at(a + 2) == 39 && at(a + 1) != 10 ? 3 : at(a + 3) == 39 && at(a + 1) & 0xFC00 == 0xD800 ? 4 : 0
        if length > 0 { i = a + length; mark(a, i, .string); value = true; return true }
        guard startsName(at(a + 1)) else { return false }
        i = nameEnd(a + 1)
        mark(a, i, .variable)
        value = true
        return true
    }

    /// /…/ up to the end of the line.
    private mutating func readPattern() -> Bool {
        let a = i
        guard patience > 0, at(a + 1) != 32 else { return false }
        var k = a + 1, isInClass = false
        let limit = min(end, a + 2_000)
        while k < limit, s[k] != 10 {
            if s[k] == 92, at(k + 1) != 10 { k += 2; continue }
            if s[k] == 91 { isInClass = true } else if s[k] == 93 { isInClass = false }
            else if s[k] == 47, !isInClass { i = min(nameEnd(k + 1), end); mark(a, i, .string); value = true; return true }
            k += 1
        }
        patience -= 1
        return false
    }

    private mutating func readDirective() {
        let a = i, name = skipSpaces(a + 1)
        i = nameEnd(name)
        mark(a, max(a + 1, i), .attribute)
        i = max(a + 1, i)
        value = false
        let p = skipSpaces(i)
        if isWord("include", name) || isWord("import", name), at(p) == 60 { i = p; while i < end, s[i] != 62, s[i] != 10 { i += 1 }; if at(i) == 62 { i += 1 }; mark(p, i, .string) }
        else if isWord("define", name), startsName(at(p)) {
            i = nameEnd(p)
            mark(p, i, .definition)
            if at(i) != 10, i < end { add(p, i, "macro") } // Without a value it is only a switch.
        } else if isWord("error", name) || isWord("warning", name) || isWord("region", name) || isWord("pragma", name) { i = min(commentEnd(i), end); if at(i - 1) != 10 { value = false } }
    }

    // MARK: Heredocs

    private mutating func startHeredoc() -> Bool {
        let a = i
        var p = a + 2
        if language.names[0] == "php-code" { guard at(p) == 60 else { return false }; p += 1 } else if at(p) == 60 { i = p + 1; return true }
        let isLoose = at(p) == 45 || at(p) == 126
        if isLoose { p += 1 }
        let q = at(p), isQuoted = q == 39 || q == 34 || q == 96
        if isQuoted { p += 1 }
        let e = nameEnd(p)
        guard e > p, startsName(s[p]), !isQuoted || at(e) == q, isQuoted || isLoose || s[p] &- 65 < 26 || traits.contains(.commands) && !value || traits.contains(.commands) else { return false }
        if value, traits.contains(.patterns), !isLoose, !isQuoted { return false } // a <<B in Ruby
        i = isQuoted ? e + 1 : e
        mark(a, i, .attribute)
        heredocs.append(((p..<e).map { s[$0] }, q != 39))
        value = true
        return true
    }
    private mutating func readHeredocs() {
        for doc in heredocs {
            // Without its last line this was something else.
            guard patience > 0 else { break }
            var line = i, found = -1
            while line < end {
                let p = skipSpaces(line)
                if s[min(p, end - 1)] == doc.word[0], matches(doc.word, p), !isName(at(p + doc.word.count)) { found = p; break }
                line = lineEnd(line) + 1
            }
            if found < 0 { patience -= 20; continue }
            var from = i, k = i
            while doc.hasNames, k < line {
                if s[k] == 92 { k += 2; continue }
                if s[k] == 36 || s[k] == 35 && at(k + 1) == 123, let e = nameInText(k), e <= line { markLines(from, k, .string); mark(k, e, .variable); from = e; k = e } else { k += 1 }
            }
            markLines(from, line, .string)
            i = found + doc.word.count
            lineStart = line
            mark(found, i, .attribute)
        }
        heredocs = []
    }

    /// %w[…], %r{…} and %(…) in Ruby, ~s(…) in Elixir.
    private mutating func readQuoteWord() -> Bool {
        let a = i, isTilde = s[i] == 126
        guard patience > 0, isTilde || !value || at(a + 1) != 32 && at(a - 1 < 0 ? 0 : a - 1) == 32 else { return false }
        var p = a + 1
        while at(p) | 32 &- 97 < 26, p < a + 3 { p += 1 }
        if p == a + 1, isTilde || at(p) != 40 && at(p) != 123 && at(p) != 91 || value { return false }
        guard let e = quoted(p, times: 1) else { patience -= 1; return false }
        i = e
        while at(i) | 32 &- 97 < 26 { i += 1 }
        markLines(a, i, .string)
        value = true
        return true
    }
    /// The end of a text between two equal signs or a pair of brackets.
    private func quoted(_ a: Int, times: Int) -> Int? {
        let open = at(a)
        guard open > 32, !isName(open), open != 44, open != 59, open != 41, open != 61 else { return nil }
        if matches([open, open, open], a), open == 34 || open == 39 { let e = find([open, open, open], from: a + 3); return e }
        let close: UInt16 = open == 40 ? 41 : open == 91 ? 93 : open == 123 ? 125 : open == 60 ? 62 : open
        var k = a + 1, depth = 1, left = times
        let limit = min(end, a + 20_000)
        while k < limit {
            let c = s[k]
            if c == 92 { k += 2; continue }
            if c == close {
                depth -= 1
                if depth == 0 {
                    left -= 1
                    if left == 0 { return k + 1 }
                    if open != close { let n = skipBlank(k + 1); guard at(n) == open else { return nil }; k = n }
                    depth = 1
                }
            } else if c == open { depth += 1 }
            k += 1
        }
        return nil
    }
    /// q(…), qw(…), m/…/, s/…/…/ in Perl. `j` is behind the letters.
    mutating func readPerlQuote(_ a: Int, _ j: Int) -> Bool {
        let p = at(j) == 32 ? skipSpaces(j) : j
        guard patience > 0, a == 0 || ![36, 64, 37, 38, 62, 123].contains(s[a - 1]), !(p > j && at(p) == 61), at(p) != 61, !(at(p) == 35 && p > j) else { return false }
        let isTwo = isWord("s", a) || isWord("y", a) || isWord("tr", a)
        guard let e = quoted(p, times: isTwo ? 2 : 1) else { if at(p) > 32 { patience -= 1 }; return false }
        i = e
        while at(i) | 32 &- 97 < 26 { i += 1 }
        markLines(a, i, .string)
        value = true
        return true
    }

    // MARK: Tags in code

    private mutating func openTag() {
        frames.append(Frame(close: Self.tag))
        i += 1
        readTagName()
    }
    private mutating func readTagName() {
        let a = i
        while i < end, isName(s[i]) || s[i] == 45 || s[i] == 46 || s[i] == 58 { i += 1 }
        mark(a, i, .tag)
    }
    /// Inside <name … >
    private mutating func readTag() {
        let c = s[i]
        if c == 47, at(i + 1) == 62 {
            i += 2
            frames.removeLast()
            value = true
        } else if c == 62 {
            i += 1
            frames[frames.count - 1].close = Self.tagText
        } else if c == 34 || c == 39 {
            let a = i
            i += 1
            while i < end, s[i] != c { i += 1 }
            i = min(i + 1, end)
            markLines(a, i, .string)
        } else if c == 123 {
            frames.append(Frame(close: 125))
            i += 1
            value = false
        } else if c == 10 { i += 1; lineStart = i }
        else if c == 47, at(i + 1) == 42 { let a = i; i = find([42, 47], from: i); markLines(a, i, .comment) }
        else if startsName(c) {
            let a = i
            while i < end, isName(s[i]) || s[i] == 45 || s[i] == 58 { i += 1 }
            mark(a, i, .property)
        } else { i += 1 }
    }
    /// Between <name> and </name>
    private mutating func readTagText() {
        while i < end {
            let c = s[i]
            if c == 10 { lineStart = i + 1 }
            if c == 123 { frames.append(Frame(close: 125)); i += 1; value = false; return }
            if c == 60 {
                if at(i + 1) == 47 {
                    i += 2
                    readTagName()
                    while i < end, s[i] != 62, s[i] != 10 { i += 1 }
                    if at(i) == 62 { i += 1 }
                    frames.removeLast()
                    value = true
                    return
                }
                if startsName(at(i + 1)) || at(i + 1) == 62 { openTag(); return }
            }
            i += 1
        }
    }
}
