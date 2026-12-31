import Foundation
import ReaderCore

/// What can be collapsed, in several kinds of languages.
func checkFolds() {
    func folding(_ name: String, _ s: String) -> Folding { let t = SourceText(s); return Folding(Symbol.list(t, Language.forFile(name, text: t)!), t) }
    /// What stays on screen when everything is collapsed.
    func left(_ name: String, _ s: String) -> [String] {
        let f = folding(name, s), lines = s.components(separatedBy: "\n"), rows = (0..<SourceText(s).lineCount).map { Row(kind: .same, line: Int32($0)) }
        var gone = Set<Int>(); for r in f.rows(rows, f.all) { gone.formUnion(r) }
        return rows.indices.filter { !gone.contains($0) }.map { lines[$0].trimmingCharacters(in: .whitespaces) }
    }
    let ts = "import a\nclass A {\n  one() {\n    x()\n    function inner() {\n      y()\n    }\n  }\n\n  two() { return 1 }\n}\nfunction b(\n  p: string,\n) {\n  z()\n}\n"
    let gotTS = left("a.ts", ts); check(gotTS == ["import a", "class A {", "one() {", "}", "", "two() { return 1 }", "}", "function b(", "}"], "a class stays open and its functions close \(gotTS)")
    let gotPy = left("a.py", "class A:\n    def one(self):\n        x()\n\n        y()\n\n    def two(self):\n        return 1\n\nz = 1\n"); check(gotPy == ["class A:", "def one(self):", "", "def two(self):", "", "z = 1"], "Python too, without the empty lines after \(gotPy)")
    let gotRb = left("a.rb", "def one\n  x\nend\ny\n"); check(gotRb == ["def one", "end", "y"], "and Ruby \(gotRb)")
    let gotMd = left("a.md", "# One\n\ntext\n\n## Two\n\nmore\n\n## Three\nend\n"); check(gotMd == ["# One", "", "text", "", "## Two", "## Three"], "sections of a text \(gotMd)")
    let f = folding("a.ts", ts)
    check(f.around(5)?.fold.name == "inner" && f.around(3)?.fold.name == "one" && f.around(1)?.fold.name == "A" && f.around(0) == nil, "the smallest function around a line")
    check(f.around(5, except: [Fold(name: "inner", line: 4)])?.fold.name == "one", "and then the one around that")
    check(f.find([Fold(name: "one", line: 2), Fold(name: "gone", line: 4)], line: { $0 + 3 }) == [Fold(name: "one", line: 2)], "names that are gone are forgotten")
    let t = SourceText(ts), rows = (0..<t.lineCount).map { Row(kind: .same, line: Int32($0)) }
    check(f.rows(rows, [Fold(name: "A", line: 1), Fold(name: "one", line: 2)]) == [2..<10], "one inside another goes along")
    check(f.rows(rows, [Fold(name: "A", line: 1)], kept: [5]) == [2..<5, 6..<10], "lines that must be seen stay")
    // Any file, any choice: rows are in order, apart, and never the first line of an outer part.
    var ok = true
    for seed in 0..<300 {
        var x = UInt64(seed + 1); func next(_ n: Int) -> Int { x = x &* 6364136223846793005 &+ 1442695040888963407; return Int(x >> 33) % n }
        var s = "", depth = 0; for i in 0..<40 { let k = next(3); if k == 0 { s += "function f\(i)() {\n"; depth += 1 } else if k == 1, depth > 0 { s += "}\n"; depth -= 1 } else { s += "  x()\n" } }
        let f = folding("r.ts", s), n = SourceText(s).lineCount, some = Set(f.parts.map(\.fold).filter { _ in next(2) == 0 })
        let r = f.rows((0..<n).map { Row(kind: .same, line: Int32($0)) }, some)
        for (i, g) in r.enumerated() where g.isEmpty || g.upperBound > n || g.lowerBound == 0 || (i > 0 && r[i - 1].upperBound > g.lowerBound) { ok = false }
    }
    check(ok, "whatever is collapsed, rows go away in order")
}
