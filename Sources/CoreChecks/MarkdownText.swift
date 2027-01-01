import Foundation
@testable import ReaderCore

/// What is read from Markdown before the parser of macOS sees it.
func checkMarkdownText() {
    func read(_ s: String) -> MarkdownText { MarkdownText(SourceText(s)) }
    func lines(_ m: MarkdownText) -> [Substring] { m.body.split(separator: "\n", omittingEmptySubsequences: false) }

    // Front matter
    let skill = read("---\nname: \"checker\"\ndescription: >\n  Checks the\n  code: all of it\n# a remark\ntools:\n  - Read\n  - Bash\nmodel: opus\n---\n# Title\n")
    check(skill.settings.map(\.name) == ["name", "description", "tools", "model"] && skill.settings.map(\.value) == ["checker", "Checks the code: all of it", "- Read\n- Bash", "opus"], "front matter is read \(skill.settings.map(\.value))")
    check(skill.settings[2].line == 6 && skill.body.hasPrefix("# Title") && skill.sourceLine(0) == 11, "lines below front matter keep their numbers")
    for not in ["---\nJust text\n---\n", "---\n---\n", "---\nname: x\n", "---", "text\n---\na: b\n---\n", "---\n  a: b\n---\n"] { check(read(not).settings.isEmpty && read(not).body.hasPrefix(not), "not front matter: \(not.debugDescription)") }

    // Footnotes
    let m = read("One[^b] and two[^long name] and[^a].\n\n[^a]: First\n  still first\n[^b]: Second\n\n    more of it\n\n[^unused]: Third\n\n```\n[^c]: code [^c]\n```\nLast")
    check(m.notes == ["b": 1, "a": 2, "unused": 3], "footnotes are numbered as they are mentioned \(m.notes)")
    check(m.body.contains("```\n[^c]: code [^c]\n```\nLast"), "code that looks like a footnote stays")
    check(m.body.hasSuffix("***\n\n1. Second\n   \n   more of it\n2. First\n     still first\n3. Third\n"), "footnotes are put at the end")
    let all = lines(m), second = all.firstIndex(of: "   more of it")!
    check(m.sourceLine(second) == 6 && m.sourceLine(all.firstIndex(of: "3. Third")!) == 8 && m.sourceLine(all.firstIndex(of: "Last")!) == 13, "every line knows where it came from")
    check(read("a[^1]\n\n[^1]: x\n\n~~~\nopen").body.contains("open\n~~~\n\n***"), "an unfinished code block doesn’t swallow the footnotes")
    for plain in ["", "\n", "[^", "[^]: x", "[^a b]: x", "a [^ b", "[^x]", "    [^a]: code"] { check(read(plain).notes.isEmpty, "not a footnote: \(plain.debugDescription)") }

    // Any mix of lines: what isn't moved keeps its place, and what is moved can be found again.
    var random = SystemRandomNumberGenerator()
    let kinds = ["[^a]: note", "[^b]: other", "    indented", "text[^a]", "", "```", "~~~~", "- item", "see[^b][^c]", "\tmore", "[^c]:"]
    var wrong = 0
    for _ in 0..<2000 {
        let source = (0..<Int.random(in: 1...14, using: &random)).map { _ in kinds.randomElement(using: &random)! }
        let m = read(source.joined(separator: "\n")), text = SourceText(source.joined(separator: "\n"))
        for (i, l) in lines(m).dropLast().enumerated() where !l.allSatisfy(\.isWhitespace) && l != "***" && !(i >= m.firstNoteLine && (l == "```" || l == "~~~~")) && !l.contains("\u{A0}") {
            let from = m.sourceLine(i), original = String(decoding: text.units[text.lineRange(from)], as: UTF16.self)
            let shown = i < m.firstNoteLine ? String(l) : String(l).replacingOccurrences(of: "^\\d+\\. ", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            if i < m.firstNoteLine ? shown != original : !original.contains(shown) { wrong += 1 }
        }
    }
    check(wrong == 0, "lines are right for any mix of footnotes and code (\(wrong) wrong)")

    // Names of headings, as GitHub makes them
    var names = HeadingNames()
    check(["Some Heading", "What’s new? (v2.0)", "Some heading", "`code_x` & more", "Über 日本", "some-heading-1", "Some heading", "🚀 Go", "!!!"].map { names.name(for: $0) }
          == ["some-heading", "whats-new-v20", "some-heading-1", "code_x--more", "über-日本", "some-heading-1-1", "some-heading-2", "-go", ""], "heading names follow GitHub")

    // HTML
    func pieces(_ s: String) -> [HTMLPiece.Kind] { HTMLPiece.read(s).map(\.kind) }
    check(pieces("<P align=center>\nA &amp; b<br/><!-- no\n<b> --></p>") == [.open("p", ["align": "center"]), .text("\nA & b"), .open("br", [:]), .close("p")], "tags, text and comments")
    check(pieces("<img src='a b.png' alt=\"x > y\" width = 10 hidden>") == [.open("img", ["src": "a b.png", "alt": "x > y", "width": "10", "hidden": ""])], "values with quotes, spaces and signs")
    check(pieces("<script>if (a < b) alert('<b>')</SCRIPT>x<style>p{}</style>y") == [.open("script", [:]), .close("script"), .text("x"), .open("style", [:]), .close("style"), .text("y")], "scripts and style sheets are left out")
    check(pieces("1 < 2 <3 a<b") == [.text("1 < 2 <3 a<b")], "a loose sign is text")
    check(HTMLPiece.read("<p>\n\nx\n<b>").map(\.line) == [0, 0, 3], "pieces know their line")
    check(HTMLPiece.decoded("&#8984;&#x2318;&nope;&#0;&#xD800;&&amp;") == "⌘⌘&nope; &#xD800;&&", "signs written as codes")
    // Tables in HTML
    /// Each table as rows, with the number of every cell in the places that it takes. Empty ones are dots.
    func tables(_ s: String, most: Int = 60) -> [String] {
        let all = HTMLPiece.read(s), known = TableGrid.all(in: all, most: most)
        var drawn: [[[Character]]] = known.map { [[Character]](repeating: [Character](repeating: "?", count: $0.columns), count: $0.rows) }, grids: [TableGrid] = [], open: [Int] = [], count: [Int] = []
        func put(_ c: TableGrid.Cell, _ sign: Character) { let t = open.last!; for r in c.row..<min(c.row + c.rows, known[t].rows) { for x in c.column..<(c.column + c.columns) { drawn[t][r][x] = drawn[t][r][x] == "?" ? sign : "!" } } }
        func endRow() { let t = open.last!; for c in grids[t].endRow(of: known[t].columns) { put(c, ".") } }
        func end() { endRow(); open.removeLast() }
        for piece in all {
            guard let step = TableGrid.Step(piece, in: open.last.map { grids[$0] }) else { continue }
            switch step {
            case .table(let endsLast): if endsLast { end() }; open.append(grids.count); grids.append(TableGrid(most: most)); count.append(0)
            case .cell(let columns, let rows): let t = open.last!; if let c = grids[t].open(columns: columns, rows: rows) { count[t] += 1; put(c, Character(String(count[t] % 10))) }
            case .endCell: grids[open.last!].close()
            case .row, .endRow: endRow()
            case .endTable: end()
            }
        }
        while !open.isEmpty { end() }
        return drawn.map { $0.map { String($0) }.joined(separator: "/") }
    }
    check(tables("<table><tr><td>a</td><td>b</td></tr><tr><td>c</td></tr></table>") == ["12/3."], "a table of HTML, with a cell missing")
    check(tables("<table><thead><tr><th>a<th>b<tbody><tr><td>c<td>d<tr><td>e</table>") == ["12/34/5."], "tags that end something may be left out")
    check(tables("<table><tr><td colspan=2>a<td>b<tr><td rowspan=2>c<td colspan='2'>d<tr><td>e<td>f</table>") == ["112/344/356"], "cells over several columns and rows")
    check(tables("<table><tr><td rowspan=0>a<td>b<tr><td>c<tr><td colspan=\"100%\">d</table>", most: 4) == ["12../13../1444"], "or over all that are left")
    check(tables("<table><tr><td rowspan=2>a<td>b<td rowspan=2>c<tr><td colspan=3>d</table>") == ["123/143"], "none goes over another")
    check(tables("<table> <caption>Title</caption> text <tr> <td>a</td> </tr> <tr></tr> lost <img src=x> <tr> <td>b </table> after") == ["1/2/3"], "text between the cells gets one of its own, and empty rows don’t count")
    check(tables("<table><tr><td>a<table><tr><td>b<td>c</table>d<td>e</table><table><table><tr><td>f</table></table>") == ["12", "12", "", "1"], "tables in tables, and one that begins too early")
    check(tables("<td>a</td><tr></table><table><tr><td>b") == ["1"] && tables("<table></table>") == [""], "parts without a table, and none at all")
    check(tables("<table><tr>" + String(repeating: "<td>a", count: 9) + "<tr><td>b</table>", most: 4) == ["1234/5..."], "too many columns")
    var odd = 0, chance = SystemRandomNumberGenerator()
    for _ in 0..<3000 {
        let parts = ["<table>", "</table>", "<tr>", "</tr>", "<td>", "<td>", "</td>", "<th colspan=3>", "<td rowspan=2>", "<td rowspan=3 colspan=2>", "<td rowspan=0>", "a", " ", "<img>", "<tbody>", "<td colspan=99>"]
        let html = (0..<Int.random(in: 1...40, using: &chance)).map { _ in parts.randomElement(using: &chance)! }.joined()
        // Every place has one cell, never none or two.
        if tables("<table>" + html, most: 7).contains(where: { $0.contains("?") || $0.contains("!") }) { odd += 1; if odd < 4 { print("      \(html) \(tables("<table>" + html, most: 7))") } }
    }
    check(odd == 0, "any mix of them fills every place once (\(odd) didn’t)")
    for bad in ["<", "</", "<a", "<a b=", "<a b='", "<!--", "<!", "<a <b>", "&", "<script>", "<\u{1F600}>"] { _ = HTMLPiece.read(bad) }
    let start = Date()
    for many in ["<a ", "<a b=\"", "<!-- ", "&", "<", "</script"] { _ = HTMLPiece.read(String(repeating: many, count: 60_000)) }
    check(Date().timeIntervalSince(start) < 5, "a long mess is read quickly (\(Int(Date().timeIntervalSince(start) * 1000)) ms)")
}
