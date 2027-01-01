import AppKit
import ReaderCore
@testable import ReaderUI

private var page: FormattedView { code.preview as! FormattedView }
private var words: NSString { page.textView!.string as NSString }
private func at(_ s: String) -> Int { words.range(of: s).location }
private func value(_ key: NSAttributedString.Key, _ s: String) -> Any? { at(s) == NSNotFound ? nil : page.page.text.attribute(key, at: at(s), effectiveRange: nil) }
private func paragraph(_ s: String) -> NSParagraphStyle? { value(.paragraphStyle, s) as? NSParagraphStyle }
private func font(_ s: String) -> NSFont? { value(.font, s) as? NSFont }
private func isBold(_ s: String) -> Bool { font(s)?.fontDescriptor.symbolicTraits.contains(.bold) == true }
private func select(_ s: String) { page.textView!.setSelectedRange(words.range(of: s)) }
private func place(_ s: String) -> NSRect {
    let v = page.textView!
    return v.layoutManager!.boundingRect(forGlyphRange: v.layoutManager!.glyphRange(forCharacterRange: words.range(of: s), actualCharacterRange: nil), in: v.textContainer!).offsetBy(dx: v.textContainerOrigin.x, dy: v.textContainerOrigin.y)
}
/// How far some words are below the top of what is on screen.
private func height(of s: String) -> CGFloat { place(s).minY - page.textView!.visibleRect.minY }
private func follow(_ s: String) { _ = page.textView(page.textView!, clickedOnLink: value(.link, s)!, at: at(s)) }
private func settle() { wait(nil) { !reader.isLoading }; window.layoutIfNeeded() }

/// What GitHub does with Markdown, links to headings, and comments on a formatted page.
func checkFormatting() {
    let filler = (1...80).map { "Line \($0) of the filler.\n\n" }.joined()
    write("guide.md", """
    ---
    name: checker
    description: >
      Folded
      text
    ---
    # Guide

    - [ ] open task
    - [x] done task
      - nested item

        ```js
        const inner = 1
        ```

    Text with a note[^b], another[^a] and one that isn’t there[^c].

    > quiet quote
    >
    > | q1 | q2 |
    > | -- | -- |
    > | in quote | |

    - Words above
      a table
      | h1 | h2 |
      | -- | -- |
      | r1 | r2 |

    > [!WARNING]
    > Mind the *gap*.

    | Left | Middle | Right |
    | :-- | :-: | --: |
    | only | | |
    | x | y | z |

    ```diff
    -went
    +came
    ```

    <p align="center"><img src="pic.png" width="200" alt="Stripes"><br><b>Centred words</b> <a href="other.md#set-up">to set-up</a></p>

    <!-- secret comment -->

    <details><summary>More here</summary>

    Press <kbd>K</kbd>, H<sub>2</sub>O and x<sup>9</sup>.<br>New line. <blink>Odd tag</blink> &copy;

    </details>

    <img src="https://example.invalid/x.png" alt="far away"> <script>alert("ran")</script>

    ![wide](pic.png)

    [down](#set-up-1) [umlaut](#%C3%BCber-uns) [nowhere](#missing)

    ## Set-up

    first part

    \(filler)## Set-up

    second part

    ## Über *uns*!

    third part

    \(filler)Last line.

    [^a]: Note A.
    [^b]: Note B with **bold**.

    """)
    write("other.md", "# Other\n\n\(filler)## Set-up\n\nother part\n\n\(filler)")
    write("many.md", "|" + (1...70).map { "c\($0)|" }.joined() + "\n|" + String(repeating: "-|", count: 70) + "\n|" + (1...70).map { "v\($0)|" }.joined() + "\n\nAfter the table, a paragraph that is long enough to go over the end of the line if the window doesn’t hold it, and so shows whether text stays readable beside a table this wide.\n")
    write("notes.txt", "plain\n")
    let block = "## Part\n\nSome **bold** text, `code` and a [link](other.md) in a paragraph that is long enough to wrap.\n\n- one\n- two\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\n```js\nconst a = 1\n```\n\n"
    write("big.md", String(repeating: block, count: 950_000 / block.utf8.count) + "The end\n")
    try! fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    writePicture("pic.png", 3000, 600)
    openTestFolder()

    // How it looks
    openAndWait("guide.md"); settle()
    check(words.hasPrefix("name\nchecker\ndescription\nFolded text\n") && (value(.foregroundColor, "checker") as? NSColor) == .secondaryLabelColor, "front matter is a quiet table on top")
    check(words.contains("☐\topen task\n☑\tdone task\n"), "task lists have boxes")
    check(words.contains("•\tnested item\nconst inner = 1\n") && place("const inner").minX > place("nested item").minX, "code in a list is moved in")
    check(words.contains("note1, another2 and one that isn’t there[^c]."), "footnotes are numbered as they come up")
    check(words.contains("1.\tNote B with bold. ↩\n") && words.contains("2.\tNote A. ↩\n") && isBold("bold. ↩"), "footnotes are at the end")
    check(words.contains("Warning\nMind the gap.\n") && !words.contains("[!") && isBold("Warning"), "a note has a title")
    check(paragraph("Mind the")!.textBlocks[0].borderColor(for: .minX) != paragraph("quiet quote")!.textBlocks[0].borderColor(for: .minX), "and a coloured bar")
    check(paragraph("in quote")!.textBlocks.count == 2 && paragraph("in quote")!.textBlocks[1] is NSTextTableBlock, "a table in a quote")
    check(words.contains("Left\nMiddle\nRight\nonly\n\n\nx\ny\nz\n") && isBold("Middle"), "empty cells keep the columns of a table")
    check(paragraph("Middle")!.alignment == .center && paragraph("Right\n")!.alignment == .right && abs(place("only").minX - place("x\n").minX) < 1, "columns are aligned")
    check(value(.foregroundColor, "-went") as? NSColor == Theme.removed && value(.foregroundColor, "+came") as? NSColor == Theme.added, "changes in code are red and green")
    check(paragraph("Centred words")!.alignment == .center && isBold("Centred words") && paragraph("More here")!.alignment != .center, "centred HTML")
    check(words.contains("More here\n") && isBold("More here") && words.contains("H2O and x9.\u{2028}New line. Odd tag ©"), "HTML tags leave their text")
    check(!words.contains("secret comment") && !words.contains("alert") && !words.contains("<"), "comments and scripts are gone")
    check(words.contains("[Image: far away]"), "pictures from elsewhere are named")
    var pictures: [NSRect] = []
    page.page.text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: words.length)) { v, r, _ in if v != nil { pictures.append(page.page.layout.boundingRect(forGlyphRange: page.page.layout.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: page.page.container)) } }
    check(pictures.count == 2 && abs(pictures[0].width - 200) < 1 && pictures[1].width > 300 && pictures[1].maxX <= page.page.width, "a picture takes the width it asks for, and never more than there is: \(pictures.map(\.width))")
    let usual = window.frame
    window.setFrame(NSRect(x: usual.minX, y: usual.minY, width: 620, height: usual.height), display: false); settle()
    pictures = []
    page.page.text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: words.length)) { v, r, _ in if v != nil { pictures.append(page.page.layout.boundingRect(forGlyphRange: page.page.layout.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: page.page.container)) } }
    check(pictures[1].maxX <= page.textView!.enclosingScrollView!.contentSize.width - 48, "a wide picture still fits when the window gets narrow: \(pictures[1].width)")
    shot("f1-narrow")
    window.setFrame(usual, display: false); settle()
    shot("f2-top"); shot("f2-top-dark", dark: true)

    // Links and headings
    follow("down"); settle()
    check(height(of: "second part") > 0 && height(of: "second part") < 120, "a link goes to the second heading of the same name")
    follow("umlaut"); check(height(of: "third part") > 0 && height(of: "third part") < 120, "a link to a heading with an umlaut")
    follow("nowhere"); check(reader.status.stringValue.contains("missing"), "a link to nowhere says so")
    reader.goBack(); wait("Back returns to the heading before") { !reader.isLoading && height(of: "second part") > -20 && height(of: "second part") < 120 }
    follow("1, another"); check(height(of: "Note B") > 0 && height(of: "Note B") < page.bounds.height, "a number leads to its footnote")
    follow("↩"); check(height(of: "1, another") >= 0 && height(of: "1, another") < 120, "and back")
    follow("to set-up"); wait("a link opens another file at its heading") { reader.current == "other.md" && !reader.isLoading && code.isPreviewing }
    settle(); check(height(of: "other part") > 0 && height(of: "other part") < 120, "at the right place")
    reader.previewChoice["other.md"] = false
    openAndWait("guide.md"); follow("to set-up"); wait(nil) { reader.current == "other.md" && !reader.isLoading }
    check(!code.isPreviewing && abs(Int(code.topLine) - 162) < 40, "and in the source, if that is what was chosen: \(code.topLine)")
    openAndWait("guide.md")
    reader.showSymbols()
    check(reader.quickOpen.field.placeholderString?.contains("heading") == true, "Symbol in File lists headings")
    reader.quickOpen.field.stringValue = "uber uns"; reader.quickOpen.field.stringValue = "Über"
    reader.quickOpen.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: reader.quickOpen.field)); reader.quickOpen.openSelected(); settle()
    check(code.isPreviewing && height(of: "third part") > 0 && height(of: "third part") < 120, "choosing one scrolls there, still formatted")

    // Comments
    let lines = try! String(contentsOfFile: dir + "/guide.md", encoding: .utf8).components(separatedBy: "\n")
    func number(_ s: String, last: Bool = false) -> Int { (last ? lines.lastIndex { $0.contains(s) } : lines.firstIndex { $0.contains(s) })! + 1 }
    func commented(_ s: String, _ from: String, _ to: String? = nil) {
        select(s)
        let got = code.selectedLines(), a = number(from), b = to.map { number($0) } ?? a
        check(got?.first == a && got?.last == b && got?.code == lines[a - 1..<b].joined(separator: "\n"), "a comment on “\(s.split(separator: "\n")[0])” knows its source: \(got?.first ?? 0)–\(got?.last ?? 0), not \(a)–\(b)")
    }
    commented("checker", "name: checker"); commented("Guide", "# Guide"); commented("done task", "done task"); commented("nested item", "nested item"); commented("const inner", "const inner")
    commented("another", "another[^a]"); commented("in quote", "in quote"); commented("Words", "Words above"); commented("a table", "  a table"); commented("h2", "| h1 |"); commented("r1\nr2", "| r1 |"); commented("Mind", "Mind the"); commented("y\nz", "| x | y"); commented("+came", "+came")
    commented("Centred", "Centred words"); commented("More here", "More here"); commented("third part", "third part"); commented("Note A", "Note A"); commented("open task\n☑\tdone task", "open task", "done task")
    page.textView!.setSelectedRange(NSRange(location: at("quiet quote") + 3, length: 0))
    page.textView!.scrollRangeToVisible(page.textView!.selectedRange())
    check(code.selectedLines()?.first == number("quiet quote"), "without a selection, the paragraph with the cursor")
    check(page.textView!.selectedRange() == words.range(of: "quiet quote"), "which is then marked")
    select("Mind"); reader.writeNote()
    check(reader.asking.isOpen && reader.asking.box.place.stringValue == "\(reader.current!):\(number("Mind the"))" && !reader.status.stringValue.contains("Show Source"), "⌘E opens the comment on a formatted page (\(reader.asking.box.place.stringValue))")
    reader.asking.close()

    // One place in both
    let line = { (s: String) in Int32(number(s) - 1) }
    reader.goTo(line: line("third part")); settle()
    check(code.isPreviewing && height(of: "third part") > 0 && height(of: "third part") < 120, "Go to Line stays on the page")
    let top = code.topLine
    reader.togglePreview(); wait("to the source") { !reader.isLoading && !code.isPreviewing }; settle()
    check(abs(code.topLine - top) <= 1, "the source starts where the page did: \(top) \(code.topLine)")
    reader.togglePreview(); wait("and back") { !reader.isLoading && code.isPreviewing }; settle()
    check(abs(code.topLine - top) <= 2, "the page starts where the source did: \(top) \(code.topLine)")
    let was = height(of: "third part")
    reader.previewChoice["guide.md"] = true
    write("guide.md", lines.joined(separator: "\n").replacingOccurrences(of: "first part", with: "first part\n\nnew words\n\nand more"))
    wait(nil) { !reader.isLoading && reader.changes["guide.md"] != nil && words.contains("new words") }; settle()
    check(abs(height(of: "third part") - was) < 2, "text added above doesn’t move what is read: \(was) \(height(of: "third part"))")

    // Wide and big
    openAndWait("many.md"); settle()
    check(page.textView!.frame.width > page.bounds.width && words.contains("first 60 columns") && !words.contains("v61"), "a very wide table can be scrolled, and says what it leaves out")
    check(place("After the table").height > 30 || place("beside a table").maxX <= page.bounds.width, "text beside it stays as wide as the window")
    shot("f3-wide")
    var busy = 0.0, start = Date()
    reader.open("big.md")
    while reader.isLoading || reader.current != "big.md" { let t = Date(); spin(0.001); busy = max(busy, Date().timeIntervalSince(t)) }
    print(String(format: "      950 KB of Markdown: %.0f ms, main thread busy for at most %.0f ms", Date().timeIntervalSince(start) * 1000, busy * 1000))
    check(code.isPreviewing && words.hasSuffix("The end\n"), "a big page opens whole")
    start = Date(); _ = page.show(line: 30_000, isJump: true); draw()
    let jump = Date().timeIntervalSince(start) * 1000; print(String(format: "      a jump in it: %.0f ms", jump)); check(jump < 500, "moving in it is quick")

    // Broken input of every kind
    let pieces = ["|", "a", "\n", "\n\n", "> ", "- ", "  ", "    ", "```", "```mermaid\n", "[^1]", "[^1]: ", "<b>", "</b>", "<", "<!--", "-->", "<p align=\"center\">", "</p>", "<img src=x>", "<ul><li>", "<table><tr><td>", "\t", "\u{2028}", "\0", "é", "😀", "#", "# ", "|-|", "\n|-|-|\n", "1. ", "[ ] ", "[x](#", ")", "![", "---\n", "***", "&amp;", "&#x110000;", "[!NOTE]", "<details><summary>", "<hr>", "<br>", "\r\n", "$$"]
    var random = SystemRandomNumberGenerator()
    for _ in 0..<800 {
        let bad = (0..<Int.random(in: 1...40, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
        guard let p = Markdown.render(SourceText(bad), size: 14) else { continue }
        p.layOut(width: 500); p.layOut(width: 120)
        while let d = p.waiting.first { p.waiting.removeFirst(); p.replace(at: d.place, with: Markdown.broken(d, "No", size: 14)) }
        p.layout.ensureLayout(for: p.container)
        let count = SourceText(bad).lineCount
        var isRight = true
        p.text.enumerateAttribute(.sourceLines, in: NSRange(location: 0, length: p.text.length)) { v, _, _ in if let l = Markdown.lines(v), l.upperBound >= count { isRight = false } }
        if !isRight || p.parts.values.contains(where: { $0 > p.text.length }) { check(false, "broken Markdown has lines that don’t exist: \(count) \(bad.debugDescription)") }
    }
    check(true, "800 random pieces of broken Markdown do no harm")
    closeProject()

    // Named in the menu, and never shown here: only its contents are looked at.
    let licences = (Acknowledgements.window.contentView as! NSScrollView).documentView as! NSTextView
    check(["Knut Sveidqvist", "Mike Bostock", "Braintree", "Alexander Grooff"].allSatisfy(licences.string.contains), "licences of the parts others made")
    check(app.mainMenu!.item(withTitle: "Help")?.submenu?.item(withTitle: "Acknowledgements")?.action == #selector(AppDelegate.showAcknowledgements), "they are in the Help menu")
    if let shots {
        for dark in [false, true] {
            let v = Acknowledgements.window.contentView!
            Acknowledgements.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try! draw(v).image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/f4-licences\(dark ? "-dark" : "").png"))
        }
    }
}
