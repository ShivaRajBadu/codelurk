import Foundation
@testable import ReaderCore

/// How changes are worked out: blocks, words, and lines that count as unchanged.
func checkChanges() {
    func text(_ lines: [String]) -> SourceText { SourceText(lines.joined(separator: "\n")) }
    func cut(_ t: SourceText, _ r: Range<Int>) -> String { String(decoding: t.units[r], as: UTF16.self) }
    func marks(_ old: [String], _ new: [String]) -> (marks: WordDiff.Marks, old: [String], new: [String]) {
        let o = text(old), n = text(new), m = WordDiff.marks(LineDiff.blocks(LineDiff.rows(old: o, new: n)), old: o, new: n)
        return (m, m.old.map { cut(o, $0) }, m.new.map { cut(n, $0) })
    }
    func expect(_ old: String, _ new: String, _ a: [String], _ b: [String], _ name: String) {
        let got = marks([old], [new])
        check(got.old == a && got.new == b, name)
        if got.old != a || got.new != b { print("   got", got.old, got.new) }
    }

    // Exactly which parts are marked
    expect("  return format(item)", "  return trim(item)", ["format"], ["trim"], "one word")
    expect("let total = 12.5 + a1", "let total = 12.75 + a2", ["12.5", "a1"], ["12.75", "a2"], "numbers and names are compared whole")
    expect("a(b, c)", "a(b, c, d)", [], [", d"], "added words")
    expect("run(a.b)", "run(c.d)", ["a.b"], ["c.d"], "marks with one sign between them are joined")
    expect("say hello world now", "say good day now", ["hello world"], ["good day"], "and with one space between them")
    expect("\tx = 1;", "    x = 1;", ["\t"], ["    "], "a tab and spaces are different")
    expect("x = 1;", "x = 1;  ", [], ["  "], "spaces at the end")
    expect("ok = '👩‍👩‍👧' + name", "ok = '👩‍👩‍👦' + name", ["👩‍👩‍👧"], ["👩‍👩‍👦"], "an emoji is never cut in half")
    expect("flag 🇳🇵 here", "flag 🇳🇴 here", ["🇳🇵"], ["🇳🇴"], "nor is a flag")
    expect("key 1️⃣ pressed", "key 2️⃣ pressed", ["1️⃣"], ["2️⃣"], "nor a number in a box")
    expect("un cafe\u{301} noir", "un cafe noir", ["cafe\u{301}"], ["cafe"], "a letter keeps its accent")
    expect("मेरो नाम राम हो", "मेरो नाम श्याम हो", ["राम"], ["श्याम"], "Nepali words are compared whole")
    expect("我喜欢红色的花", "我喜欢蓝色的花", ["红"], ["蓝"], "Chinese is compared character by character")
    expect("import os, sys", "while True:", [], [], "unrelated lines are left plain")
    expect("}", "end", [], [], "so are lines with nothing in common")

    // Which lines belong together
    let moved = marks(["const a = one(1)", "const b = two(2)"], ["// a new comment", "const a = one(10)", "const b = two(20)"])
    check(moved.marks.pairs.map(\.old) == [0, 1] && moved.marks.pairs.map(\.new) == [1, 2] && moved.old == ["1", "2"], "lines are paired by likeness, not by position")
    let best = marks(["value = compute(alpha, beta)"], ["value = other(gamma)", "value = compute(alpha, delta)"])
    check(best.marks.pairs.map(\.new) == [1] && best.new == ["delta"], "the line most alike wins")

    // Random lines against slow, simple versions of the same thing
    let parts = ["foo", "bar", "x1", "1.5", "42", " ", " ", "  ", "\t", "(", ")", ",", ".", "=", "é", "e\u{301}", "👩‍👩‍👧", "🇳🇵", "नाम", "राम", "红", "色", "_", "-"]
    func line(_ n: Int) -> String { (0..<n).map { _ in parts.randomElement()! }.joined() }
    /// Whether two neighbouring characters belong to one word, number or run of spaces.
    func joined(_ a: Character, _ b: Character, _ after: Character?, _ start: Character) -> Bool {
        func isWord(_ c: Character) -> Bool { (c.isLetter || c.isNumber || c == "_") && c != "红" && c != "色" }
        if a.isWhitespace || b.isWhitespace { return a.isWhitespace && b.isWhitespace }
        if b == "." { return start.isNumber && isWord(a) && after?.isNumber == true }
        return (isWord(a) || (a == "." && start.isNumber && b.isNumber)) && isWord(b)
    }
    func cuts(_ s: String) -> [String] {
        let c = Array(s)
        var out: [String] = [], start: Character = " ", inNumber = false
        for i in c.indices {
            let goesOn = i > 0 && joined(c[i - 1], c[i], i + 1 < c.count ? c[i + 1] : nil, start) && (c[i - 1] != "." || inNumber)
            if goesOn { out[out.count - 1].append(c[i]) } else { out.append(String(c[i])); start = c[i] }
            inNumber = goesOn && c[i] == "."
        }
        return out
    }
    func common(_ a: [String], _ b: [String]) -> Int {
        var best = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in a.indices.reversed() { for j in b.indices.reversed() { best[i][j] = a[i] == b[j] ? best[i + 1][j + 1] + 1 : max(best[i + 1][j], best[i][j + 1]) } }
        return best[0][0]
    }
    func size(_ s: String) -> Int { s.filter { !$0.isWhitespace }.utf16.count }
    var bad: String?, marked = 0
    for _ in 0..<4000 where bad == nil {
        let a = line(.random(in: 0...9)), b = Int.random(in: 0..<5) == 0 ? line(.random(in: 0...9)) : cuts(a).map { Int.random(in: 0..<5) == 0 ? parts.randomElement()! : $0 }.joined()
        if a == b { continue }
        let o = SourceText(a), n = SourceText(b), m = WordDiff.marks([.init(old: 0..<1, new: 0..<1)], old: o, new: n)
        func rest(_ t: SourceText, _ marks: [Range<Int>]) -> String { var u = t.units; for r in marks.reversed() { u.removeSubrange(r) }; return String(decoding: u, as: UTF16.self) }
        func edges(_ s: String) -> Set<Int> { var at = 0, out: Set<Int> = [0]; for c in cuts(s) { at += c.utf16.count; out.insert(at) }; return out }
        func isTorn(_ t: SourceText, _ marks: [Range<Int>]) -> Bool {
            zip(marks, marks.dropFirst()).contains { let gap = cuts(cut(t, $0.upperBound..<$1.lowerBound)); return gap.isEmpty || (gap.count == 1 && !gap[0].contains { $0.isLetter || $0.isNumber || $0 == "_" }) }
        }
        if m.pairs.isEmpty { if !m.old.isEmpty || !m.new.isEmpty { bad = "marks without a pair" }; continue }
        marked += 1
        let left = rest(o, m.old)
        if left != rest(n, m.new) { bad = "the unmarked rest differs" }
        else if !(m.old.allSatisfy { edges(a).contains($0.lowerBound) && edges(a).contains($0.upperBound) } && m.new.allSatisfy { edges(b).contains($0.lowerBound) && edges(b).contains($0.upperBound) }) { bad = "a word is cut" }
        else if isTorn(o, m.old) || isTorn(n, m.new) { bad = "marks are torn" }
        else if size(a) + size(b) > 0, size(left) * 200 < 40 * (size(a) + size(b)) { bad = "too little in common" }
        if let bad { print("  ", bad, a.debugDescription, b.debugDescription, m.old.map { cut(o, $0) }, m.new.map { cut(n, $0) }) }
    }
    check(bad == nil && marked > 1000, "4000 random lines: the unmarked rest is equal, words stay whole (\(marked) marked)")
    var allShortest = true
    for _ in 0..<1500 where allShortest {
        let a = (0..<Int.random(in: 0...12)).map { _ in Int32.random(in: 0...4) }, b = (0..<Int.random(in: 0...12)).map { _ in Int32.random(in: 0...4) }
        allShortest = LineDiff.edits(a, b, limit: 100)?.filter { $0.kind == .same }.count == common(a.map(String.init), b.map(String.init))
    }
    check(allShortest, "1500 random comparisons keep as much as possible")
    var allBest = true
    for _ in 0..<1500 where allBest {
        let n = Int.random(in: 0...5), m = Int.random(in: 0...5), like = (0..<n * m).map { _ in Int.random(in: 0...100) }
        func total(_ p: [(Int, Int)]) -> Int { p.map { like[$0.0 * m + $0.1] - 39 }.reduce(0, +) }
        func slow(_ i: Int, _ j: Int) -> Int {
            if i == n || j == m { return 0 }
            let gain = like[i * m + j] - 39
            return max(slow(i + 1, j), slow(i, j + 1), gain > 0 ? gain + slow(i + 1, j + 1) : 0)
        }
        let got = WordDiff.pair(n, m) { like[$0 * m + $1] }
        allBest = total(got) == slow(0, 0) && got.allSatisfy { like[$0.0 * m + $0.1] >= 40 } && zip(got, got.dropFirst()).allSatisfy { $0.0 < $1.0 && $0.1 < $1.1 }
    }
    check(allBest, "1500 random blocks are paired in the best way")

    // Side by side, lines that became each other sit level
    var level = true
    for _ in 0..<1500 where level {
        let a = (0..<Int.random(in: 1...9)).map { _ in "word\(Int.random(in: 0...4)) = value\(Int.random(in: 0...9))" }, b = (0..<Int.random(in: 1...9)).map { _ in "word\(Int.random(in: 0...4)) = value\(Int.random(in: 0...9))" }
        let rows = LineDiff.rows(old: text(a), new: text(b)), m = WordDiff.marks(LineDiff.blocks(rows), old: text(a), new: text(b)), s = LineDiff.sideBySide(rows, pairs: m.pairs)
        let beside = zip(s.old, s.new).filter { $0.kind == .removed && $1.kind == .added }.map { [Int($0.line), Int($1.line)] }
        level = m.pairs.allSatisfy { beside.contains([$0.old, $0.new]) } && s.old.count == s.new.count
            && s.old.filter { $0.kind != .filler }.map(\.line) == Array(0..<Int32(a.count)) && s.new.filter(\.isCurrent).map(\.line) == Array(0..<Int32(b.count))
            && !zip(s.old, s.new).contains { ($0.kind == .filler && $1.kind == .filler) || ($0.kind == .same) != ($1.kind == .same) }
        if !level { print(a, b, m.pairs) }
    }
    check(level, "1500 random changes: paired lines sit beside each other")

    // Many changes, and files that were rewritten
    func timed(_ body: () -> Void) -> Double { let start = Date(); body(); return Date().timeIntervalSince(start) * 1000 }
    let many = (0..<60_000).map { "  const value\($0) = compute(input\($0 % 90), \($0 % 5)); // step \($0)" }
    var edited = many
    for i in stride(from: 6, to: 60_000, by: 12) { edited[i] = edited[i].replacingOccurrences(of: "compute", with: "evaluate") }
    let big = text(many), bigNew = text(edited)
    var rows: [Row] = [], found = WordDiff.Marks()
    let diffTime = timed { rows = LineDiff.rows(old: big, new: bigNew) }, markTime = timed { found = WordDiff.marks(LineDiff.blocks(rows), old: big, new: bigNew) }
    print(String(format: "      60,000 lines with 5,000 changes: %.0f ms, words %.0f ms", diffTime, markTime))
    check(LineDiff.blocks(rows).count == 5000 && found.pairs.count == 5000 && found.old.allSatisfy { cut(big, $0) == "compute" } && found.new.allSatisfy { cut(bigNew, $0) == "evaluate" }, "5,000 changes are found one by one")
    let inOne = Array(many[..<5000]), inOneNew = inOne.map { $0.replacingOccurrences(of: "compute", with: "evaluate") }
    let whole = marks(inOne, inOneNew)
    check(whole.old.count == 5000 && whole.old.allSatisfy { $0 == "compute" }, "5,000 changed lines in one block are marked")
    let other = text((0..<30_000).map { "nothing here is like it was \($0 * 7)" }), rewritten = [LineDiff.Block(old: 0..<60_000, new: 0..<30_000)]
    let rewriteTime = timed { found = WordDiff.marks(rewritten, old: big, new: other) }
    check(found.pairs.isEmpty && rewriteTime < 5, "a rewritten file costs nothing (\(String(format: "%.2f", rewriteTime)) ms)")
    let long = [String(repeating: "a+", count: 1_000_000)], longTime = timed { found = marks(long, [long[0] + "b"]).marks }
    check(found.pairs.isEmpty && longTime < 1500, "nor does a line of 2 MB")

    let before = text((1...6).map { "let value\($0) = compute(alpha)" }), after = text((1...6).map { "let value\($0) = compute(beta)" })
    // Leaving out unchanged lines: nothing that changed is hidden, and gaps are in order and apart.
    var gapsRight = true
    for seed in 0..<400 {
        var x = UInt64(seed + 1); func next(_ n: Int) -> Int { x = x &* 6364136223846793005 &+ 1442695040888963407; return Int(x >> 33) % n }
        let rows = (0..<next(60)).map { Row(kind: next(12) == 0 ? .added : .same, line: Int32($0)) }, shown = next(3) == 0 ? [Int32(5)...Int32(9)] : []
        let gaps = LineDiff.gaps(rows, shown: shown)
        for (i, g) in gaps.enumerated() where g.count < 4 || (i > 0 && gaps[i - 1].upperBound >= g.lowerBound) || rows[max(0, g.lowerBound - 3)..<min(rows.count, g.upperBound + 3)].contains(where: { $0.kind != .same }) || rows[g].contains(where: { r in shown.contains { $0.contains(r.line) } }) { gapsRight = false }
    }
    check(gapsRight && LineDiff.gaps([]).isEmpty, "only unchanged lines away from changes are left out")
    let all = LineDiff.rows(old: before, new: after), pairs = WordDiff.marks(LineDiff.blocks(all), old: before, new: after).pairs
    check(pairs.count == 6 && (0...all.count).allSatisfy { let s = LineDiff.sideBySide(Array(all[..<$0]), pairs: pairs); return s.old.count == s.new.count }, "a file cut off inside a changed block is no trouble side by side")
}
