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
    for bad in ["<", "</", "<a", "<a b=", "<a b='", "<!--", "<!", "<a <b>", "&", "<script>", "<\u{1F600}>"] { _ = HTMLPiece.read(bad) }
    let start = Date()
    for many in ["<a ", "<a b=\"", "<!-- ", "&", "<", "</script"] { _ = HTMLPiece.read(String(repeating: many, count: 60_000)) }
    check(Date().timeIntervalSince(start) < 5, "a long mess is read quickly (\(Int(Date().timeIntervalSince(start) * 1000)) ms)")
}
