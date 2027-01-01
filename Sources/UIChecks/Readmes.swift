import AppKit
import ReaderCore
@testable import ReaderUI

private var page: FormattedView { code.preview as! FormattedView }
private var view: NSTextView { page.textView! }
private var words: NSString { view.string as NSString }
private func place(_ r: NSRange) -> NSRect {
    page.page.layout.boundingRect(forGlyphRange: page.page.layout.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: page.page.container).offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
}
private func place(_ s: String) -> NSRect { place(words.range(of: s)) }
private func cell(at i: Int) -> PictureCell? { (page.page.text.attribute(.attachment, at: i, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell as? PictureCell }
private func pictures() -> [(at: Int, place: NSRect)] { (0..<words.length).filter { words.character(at: $0) == 0xFFFC }.map { i in (i, page.page.container.sides.first { $0.at == i }.map { $0.frame!.offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y) } ?? place(NSRange(location: i, length: 1))) } }
private func near(_ a: CGFloat, _ b: CGFloat, _ by: CGFloat = 1.5) -> Bool { abs(a - b) <= by }
private func open(_ name: String) { openAndWait(name); wait("\(name) opens as a page") { !reader.isLoading && code.isPreviewing }; window.layoutIfNeeded() }
private func fill(_ p: String, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ width: Int = 40, _ height: Int = 40) {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1)); c.fill([CGRect(x: 0, y: 0, width: width, height: height)])
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/" + p))
}
/// The colour in the middle of a part of the page.
private func colour(_ r: NSRect) -> NSColor {
    let spot = NSRect(x: r.midX - 2, y: r.midY - 2, width: 4, height: 4), rep = view.bitmapImageRepForCachingDisplay(in: spot)!
    view.cacheDisplay(in: spot, to: rep)
    return rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
}
private func click(_ p: NSPoint) {
    func event(_ type: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
    // AppKit waits for the button to come up. If it didn’t, that is still there.
    let v = view
    app.postEvent(event(.leftMouseUp), atStart: true)
    v.mouseDown(with: event(.leftMouseDown))
    if let up = app.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true) { v.mouseUp(with: up) }
}

/// READMEs as people write them for GitHub: tables of HTML, pictures at the side, badges and dark pictures.
func checkReadmes() {
    try! fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    write("start.txt", "x\n")
    writePicture("wide.png", 1200, 600); writePicture("tall.png", 100, 200); writePicture("small.png", 64, 64)
    fill("blue.png", 0, 0, 1); fill("red.png", 1, 0, 0)
    let some = "Some words that go on for long enough to need a few lines beside the picture. "
    write("row.md", "# Row\n\n<table>\n  <tr>\n" + (1...5).map { "    <td align=\"center\" valign=\"top\" width=\"20%\"><img src=\"tall.png\" height=\"88\" alt=\"\"><br><b>Step \($0)</b><br><sub>What it does, in a few more words than fit</sub></td>\n" }.joined() + "  </tr>\n</table>\n\nAfter\n")
    write("cells.md", """
    <table>
      <tr><td width="50%"><img src="wide.png" width="100%"></td><td width="50%">

    Words in **Markdown**, `code` and

    - a list
      - in a list

    ```js
    const inCell = 1
    ```

    | inner | table |
    | - | - |
    | n1 | n2 |

    </td></tr>
      <tr><td colspan="2" align="right">Over both</td></tr>
      <tr><td rowspan="2">High</td><td valign="top">Top right</td></tr>
      <tr><td>Bottom right</td></tr>
      <tr><th>Head</th></tr>
      <tr><td align="center"><h3>Title</h3><p align="left">Left again</p></td><td><table><tr><td>deep 1</td><td>deep 2</td></tr></table></td></tr>
    </table>

    After it

    <table align="center"><tr><td>mid</td><td>last 2 versions</td></tr></table>

    | Short | Long |
    | --- | --- |
    | `a` | A sentence that is long enough to need most of the page, so that the table may be as wide as that. |
    """)
    write("side.md", """
    # Side

    <img src="tall.png" align="right" height="120" alt="Tall">

    \(String(repeating: some, count: 12))

    Second paragraph.

    ## Next

    <img align="left" src="small.png"><img align="left" src="small.png" width="32">

    Near them.

    ```sh
    below
    ```

    <a href="start.txt"><img align="right" src="small.png"></a> \(some)

    <br clear="both">

    Cleared.

    > a quote

    Last. <img align="right" src="tall.png">
    """)
    write("looks.md", """
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="red.png">
      <img src="blue.png" alt="One">
    </picture>

    ![a](blue.png#gh-light-mode-only)![b](red.png#gh-dark-mode-only)

    ![c](red.png#gh-dark-mode-only)
    ![d](blue.png#gh-light-mode-only)

    [![Badge](blue.png)](start.txt) [![](red.png)](start.txt) [![][blue]](start.txt) [![far](https://example.invalid/b.svg)](https://example.com) [![](https://example.invalid/c.svg)](https://example.com)

    See [the
    **bold** `code`](start.txt), [`only code`](start.txt), [<kbd>K</kbd> key](start.txt) and [a<br>b](start.txt).

    ## Heading [![far](https://example.invalid/b.svg)](https://example.com)

    | [<img src="blue.png" alt="E" width="20px" height="20px" />](start.txt)</br>Edge | [`x`](start.txt) |
    | --- | --- |
    | a | b |

    [blue]: blue.png "Title"
    """)
    write("big.md", "<table>\n" + (1...6000).map { "<tr><td>Row \($0)</td><td><b>bold</b> and <code>code</code></td><td width=\"30%\">some more words in this one</td></tr>\n" }.joined() + "</table>\n\nThe end\n")
    openTestFolder()

    // A row of pictures
    open("row.md")
    var all = pictures()
    check(all.count == 5 && all.allSatisfy { near($0.place.minY, all[0].place.minY) && near($0.place.height, 88, 8) && near($0.place.width, 44) }, "five pictures stand beside each other, as high as they were asked to be: \(all.map { "\(Int($0.place.minX)) \(Int($0.place.height))" })")
    let steps = zip(all, all.dropFirst()).map { $1.place.midX - $0.place.midX }
    check(steps.allSatisfy { near($0, steps[0], 2) } && near(page.page.tables[0].fit(page.page.width - 10), page.page.width - 10, 6), "in columns of the same width, as wide as the page")
    check((1...5).allSatisfy { near(place("Step \($0)").midX, all[$0 - 1].place.midX, 2) } && place("Step 1").minY > all[0].place.maxY - 8, "with their words in the middle below them")
    check(place("After").minY > place("Step 5").maxY + 20 && near(place("After").minX, 5 + view.textContainerOrigin.x), "and the text goes on below")
    shot("r1-row"); shot("r1-row-dark", dark: true)

    // All kinds of cells
    open("cells.md")
    let left = view.textContainerOrigin.x + 5, half = page.page.width / 2
    all = pictures()
    check(near(all[0].place.width, half - 24, 10) && place("Words in").minX > left + half - 20, "a picture fills its half, and the text is in the other one: \(all[0].place.width)")
    check(words.contains("•\ta list\n•\tin a list\n") && words.contains("const inCell = 1\n") && !words.contains("**") && ["a list", "in a list", "const inCell", "inner", "n2"].allSatisfy { place($0).minX > left + half - 20 }, "Markdown in a cell stays there: lists, code and tables")
    check(place("n1").minY > place("inner").maxY && place("Over both").minY > place("n2").maxY, "one below the other")
    check(place("Over both").maxX > left + 2 * half - 60, "a cell over both columns")
    check(near(place("High").minX, place("Left again").minX, 2) && near(place("Top right").minX, place("Bottom right").minX, 2) && place("Bottom right").minX > left + half - 30 && place("Head").minY > place("Bottom right").maxY, "and one over two rows")
    check(place("High").minY > place("Top right").minY + 4, "in the middle of its height, if nothing else is said")
    check(near(place("Title").midX, left + half / 2, 10) && near(place("Left again").minX, all[0].place.minX + 5, 8), "a part of a cell can be on another side")
    check(place("deep 1").minX > left + half - 20 && near(place("deep 1").minY, place("deep 2").minY) && place("deep 2").minX > place("deep 1").maxX && place("Title").minY - place("Head").maxY < 24 && place("deep 1").minY - place("Head").maxY < 50, "a table in a table: \(place("deep 1").minY - place("Head").maxY)")
    check(near(place("After it").minX, left) && place("After it").minY > place("Left again").maxY, "the text after it is outside")
    check(place("mid").minX > left + half / 2 && place("last 2 versions").height < 30, "a small table in the middle, with words on one line if there is room")
    check(place("as wide as that").maxX > left + 1.6 * half && place("Short").maxX < left + 80, "a long text gets the room that is left")
    shot("r2-cells"); shot("r2-cells-dark", dark: true)
    view.setSelectedRange(words.range(of: "const inCell")); check(code.selectedLines()?.first == 10 && code.selectedLines()?.last == 10, "a comment on code in a cell knows its line: \(code.selectedLines()?.first ?? 0)")
    view.setSelectedRange(words.range(of: "Bottom right")); check(code.selectedLines()?.first == 20, "and one on a cell of HTML: \(code.selectedLines()?.first ?? 0)")

    // Pictures at the side
    open("side.md")
    all = pictures()
    let right = left + page.page.width - 10
    check(all.count == 5 && near(all[0].place.maxX, right) && near(all[0].place.height, 120) && near(all[0].place.minY, place("Some words").minY, 3), "a picture stands on the right, beside the text that follows")
    var beside = 0, under = 0
    page.page.layout.enumerateLineFragments(forGlyphRange: page.page.layout.glyphRange(forCharacterRange: words.paragraphRange(for: words.range(of: some)), actualCharacterRange: nil)) { _, used, _, _, _ in
        let r = used.offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
        if r.minY < all[0].place.maxY { beside += 1; check(r.maxX < all[0].place.minX, "line \(beside) ends before it") } else { under += 1; if under == 1 { check(r.maxX > all[0].place.minX + 20, "below it, lines are long again") } }
    }
    check(beside > 3 && under > 1, "the text flows around it: \(beside) lines beside, \(under) below")
    check(near(all[1].place.minX, left) && all[2].place.minX > all[1].place.maxX + 10 && near(all[2].place.minY, all[1].place.minY) && place("Near them").minX > all[2].place.maxX + 8, "two on the left stand beside each other, and then the text")
    check(place("below").minY > all[1].place.maxY, "code begins below them")
    check(place("Cleared").minY > all[3].place.maxY, "and so does what comes after a break that says so")
    check(near(all[4].place.maxX, right) && view.frame.height > all[4].place.maxY, "the page is long enough for one at its end: \(view.frame.height) \(all[4].place.maxY)")
    shot("r3-side"); shot("r3-side-dark", dark: true)
    click(NSPoint(x: all[0].place.midX, y: all[0].place.midY)); check(page.zoom != nil, "a click opens it"); page.closePicture()
    view.scrollToVisible(all[3].place); click(NSPoint(x: all[3].place.midX, y: all[3].place.midY)); wait("or follows its link") { reader.current == "start.txt" && !reader.isLoading }
    openAndWait("side.md"); window.layoutIfNeeded()
    let usual = window.frame
    window.setFrame(NSRect(x: usual.minX, y: usual.minY, width: 600, height: usual.height), display: false); wait(nil) { !reader.isLoading }; window.layoutIfNeeded()
    all = pictures(); let narrow = view.textContainerOrigin.x + page.page.width - 5
    check(near(all[0].place.maxX, narrow) && place(words.range(of: "Some words")).maxX < all[0].place.minX, "it moves with the edge of the window")
    window.setFrame(usual, display: false); wait(nil) { !reader.isLoading }; window.layoutIfNeeded()

    // Pictures for the dark, and in links
    open("looks.md")
    all = pictures()
    check(all.count == 7, "a picture for the dark and one for the light are one: \(all.count)")
    func isRed(_ i: Int) -> Bool { let c = colour(all[i].place); return c.redComponent > 0.8 && c.blueComponent < 0.3 }
    let was = window.appearance
    for (dark, name) in [(false, "light"), (true, "dark")] {
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        check((0..<3).allSatisfy { isRed($0) == dark } && !isRed(3) && isRed(4), "the right one of them is shown when it’s \(name)")
    }
    window.appearance = was
    check((3...6).allSatisfy { page.page.text.attribute(.link, at: all[$0].at, effectiveRange: nil) != nil }, "linked pictures are shown, also without a name or with their address elsewhere")
    check(words.contains("[Image: far]") && !words.contains("c.svg") && !words.contains("<") && !words.contains("\u{2060}"), "one from elsewhere is named, if it has a name")
    print("      \(words.substring(from: words.range(of: "See").location).prefix(60).debugDescription)")
    check(words.contains("See the bold code, only code, K") && words.contains("a\u{2028}b."), "a line break in a link is a space")
    func font(_ s: String) -> NSFont { page.page.text.attribute(.font, at: words.range(of: s).location, effectiveRange: nil) as! NSFont }
    check(font("bold").fontDescriptor.symbolicTraits.contains(.bold) && font("code,").isFixedPitch && font("only code").isFixedPitch && font("K").isFixedPitch, "words in a link keep their look")
    check(page.headings?.map(\.title) == ["Heading"] && page.page.parts["heading"] != nil, "the name of a picture isn’t part of a heading")
    shot("r4-looks")
    click(NSPoint(x: all[3].place.midX, y: all[3].place.midY)); wait("a click on a linked picture follows the link") { reader.current == "start.txt" && !reader.isLoading }

    // Much of it
    var busy = 0.0; let start = Date()
    reader.open("big.md")
    while reader.isLoading || reader.current != "big.md" { let t = Date(); spin(0.001); busy = max(busy, Date().timeIntervalSince(t)) }
    print(String(format: "      6,000 rows of HTML: %.0f ms, main thread busy for at most %.0f ms", Date().timeIntervalSince(start) * 1000, busy * 1000))
    check(words.contains("Row 6000") && words.contains("The end") && busy < 0.5, "a long table opens without a pause")

    // Any mix of parts, whole or broken
    let pieces = ["<table>", "<table align=center>", "</table>", "<tr>", "</tr>", "<tr align=right>", "<td>", "<td>", "</td>", "<th>", "<td colspan=2>", "<td rowspan=2>", "<td rowspan=0 colspan=3>", "<td width=\"50%\">", "<td width=300 valign=top>", "<thead>", "<caption>c", "a", "words in it ", " ", "\n", "\n\n", "\n\n",
                  "<img src=small.png>", "<img src=wide.png align=right>", "<img src=tall.png align=left width=\"40%\">", "<br>", "<br clear=all>", "<h3>t</h3>", "<p align=center>", "</p>", "<ul><li>", "</ul>", "<hr>", "<pre>", "</pre>", "- ", "> ", "> [!NOTE]\n", "# h\n", "```\ncode\n```\n", "| x | y |\n|--|--|\n| 1 |\n", "[![](red.png)](a)", "[a\nb](c)", "**b**", "`c`", "![x](small.png#gh-dark-mode-only)", "<picture><source media=\"(prefers-color-scheme: dark)\" srcset=\"red.png\">", "</picture>", "```mermaid\ngraph TD; A-->B\n```\n", "[^1]", "\n[^1]: note\n", "    ", "<details><summary>", "</details>", "<div align=right>", "</div>"]
    var random = SystemRandomNumberGenerator(), lost = 0
    let small = NSImage(contentsOfFile: dir + "/small.png")!, large = NSImage(contentsOfFile: dir + "/wide.png")!
    for n in 0..<1500 {
        var bad = (0..<Int.random(in: 1...45, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
        // Words that have to be there in the end.
        if n % 3 == 0 { bad = "<table><tr><td>alpha " + bad + "\n\n</td><td>beta</td></tr></table>\n\nomega\n" }
        let source = SourceText(bad)
        guard let p = Markdown.render(source, size: 14, picture: { $0.hasPrefix("wide") ? large : small }) else { continue }
        p.layOut(width: 700); p.layOut(width: 200)
        while let d = p.waiting.first { p.waiting.removeFirst(); p.replace(at: d.place, with: Markdown.broken(d, "No", size: 14)) }
        p.layOut(width: 500)
        p.layout.ensureLayout(for: p.container)
        var isRight = p.parts.values.allSatisfy { $0 <= p.text.length } && p.container.sides.allSatisfy { $0.at < p.text.length && p.text.mutableString.character(at: $0.at) == 0xFFFC && $0.frame.map { $0.maxX <= 500 && $0.minX >= 0 } == true }
        p.text.enumerateAttribute(.sourceLines, in: NSRange(location: 0, length: p.text.length)) { v, _, _ in if let l = Markdown.lines(v), l.upperBound >= source.lineCount { isRight = false } }
        // Lines never lie on a picture at the side.
        p.layout.enumerateLineFragments(forGlyphRange: p.layout.glyphRange(for: p.container)) { _, used, _, glyphs, _ in
            for s in p.container.sides { if let f = s.frame, used.width > 12, used.insetBy(dx: 5, dy: 2).intersects(f.insetBy(dx: 1, dy: 2)) { isRight = false } }
        }
        if !isRight { lost += 1; if lost < 4 { print("      \(bad.debugDescription)") } }
    }
    check(lost == 0, "1,500 random pages are whole, and nothing lies on a picture (\(lost) aren’t)")
    closeProject()
}
