import AppKit
import ReaderCore
@testable import ReaderUI

/// The code view itself: places, selecting, the keyboard, finding, accessibility, and speed with very long files.
func checkText() {
    let odd = ["plain(text, 42)", "\ttab\tin the\tmiddle", "", "a😀b 👩‍👩‍👧 e\u{301}é", "नेपाली पाठ क्षेत्र", "let s = \"שלום עולם\" // end", "中文字符 and ASCII", "    indented_name.other", "last"]
    write("odd.txt", odd.joined(separator: "\n") + "\n")
    write("short.swift", "import Foundation\nlet answer = 42 // why\n")
    openTestFolder()
    openAndWait("odd.txt")
    let all = text.string as NSString

    // Places
    var wrong: [String] = []
    all.enumerateSubstrings(in: NSRange(location: 0, length: all.length), options: .byComposedCharacterSequences) { c, r, _, _ in
        if c == "\n" { return }
        guard let place = text.rects(for: r).first, place.width > 0 else { wrong.append("\(c!) has no place"); return }
        let row = text.row(at: r.location), hit = text.index(at: NSPoint(x: place.midX, y: place.midY))
        if hit < r.location || hit > NSMaxRange(r) { wrong.append("\(c!) at \(r.location) found at \(hit)") }
        if abs(place.minY - text.y(ofRow: row)) > 0.01 || place.height != text.lineHeight { wrong.append("\(c!) is off its row") }
    }
    check(wrong.isEmpty, "a click lands on the character under it, in every script \(wrong)")
    var backwards = 0
    for row in odd.indices where !odd[row].contains("ש") {
        var last: CGFloat = 0
        for i in text.characters(ofRow: row).location...NSMaxRange(text.characters(ofRow: row)) { let x = text.place(of: i).x; if x < last { backwards += 1 }; last = x }
    }
    check(backwards == 0, "places never run backwards in text that reads left to right")
    let tab = text.rects(for: all.range(of: "tab"))[0], column = text.rects(for: all.range(of: "plain"))[0].width / 5
    check(abs(tab.minX - CodeTextView.margin.width - 4 * column) < 0.01, "a tab is 4 columns wide")
    let hebrew = all.range(of: "\"שלום עולם\""), covered = text.rects(for: hebrew).reduce(0) { $0 + $1.width }
    check(abs(covered - (text.place(of: NSMaxRange(hebrew)).x - text.place(of: hebrew.location).x)) < 1, "text in two directions is covered completely")
    check(text.index(at: NSPoint(x: 5000, y: text.y(ofRow: 0) + 3)) == odd[0].count && text.index(at: NSPoint(x: 20, y: -50)) == 0 && text.index(at: NSPoint(x: 20, y: 9000)) == all.length, "places outside the text")

    // The mouse
    func mouse(_ type: NSEvent.EventType, at i: Int, clicks: Int = 1, _ flags: NSEvent.ModifierFlags = []) {
        let p = text.convert(NSPoint(x: text.place(of: i).x + 1, y: text.place(of: i).y + 5), to: nil)
        let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        switch type { case .leftMouseDown: text.mouseDown(with: e); case .leftMouseDragged: text.mouseDragged(with: e); default: text.mouseUp(with: e) }
    }
    func selected() -> String { text.substring(text.selectedRange()) }
    let at = { (s: String) in all.range(of: s, options: .literal).location }
    mouse(.leftMouseDown, at: at("text")); mouse(.leftMouseDragged, at: at("tab") + 3); mouse(.leftMouseUp, at: at("tab"))
    check(selected() == "text, 42)\n\ttab", "dragging selects across rows")
    mouse(.leftMouseDown, at: at("42")); mouse(.leftMouseDragged, at: at("text")); mouse(.leftMouseUp, at: 0)
    check(selected() == "text, ", "dragging backwards")
    mouse(.leftMouseDown, at: at("indented") + 2, clicks: 2); check(selected() == "indented_name", "a double click selects a name")
    mouse(.leftMouseDragged, at: at("other") + 1); check(selected() == "indented_name.other", "and then grows by whole names")
    mouse(.leftMouseDragged, at: at("ASCII") + 1); check(selected() == "ASCII\n    indented_name", "in both directions"); mouse(.leftMouseUp, at: 0)
    mouse(.leftMouseDown, at: at("tab"), clicks: 3); check(selected() == odd[1] + "\n", "a triple click selects the row"); mouse(.leftMouseUp, at: 0)
    mouse(.leftMouseDown, at: at("plain")); mouse(.leftMouseUp, at: 0); check(selected().isEmpty, "a click lets go of the selection")
    mouse(.leftMouseDown, at: at("(text"), .shift); check(selected() == "plain", "a click with Shift selects up to it"); mouse(.leftMouseUp, at: 0)
    check(text.sheet.name(at: at("answer") == NSNotFound ? at("indented") + 13 : 0) == "indented_name" && text.sheet.name(at: at(", 42") + 3) == nil, "names, but not numbers")

    // Copying
    text.setSelectedRange(all.range(of: "b 👩‍👩‍👧 e", options: .literal)); text.copy(nil)
    check(copied() == "b 👩‍👩‍👧 e", "selected text is copied")
    text.selectAll(nil); text.copy(nil); check(copied() == odd.joined(separator: "\n"), "select all")
    let copyItem = NSMenuItem(title: "", action: #selector(CodeTextView.copy(_:)), keyEquivalent: "")
    text.setSelectedRange(NSRange(location: 3, length: 0)); check(!text.validateMenuItem(copyItem), "nothing to copy without a selection")

    // The keyboard
    func press(_ commands: String...) -> Int { for c in commands { text.doCommand(by: Selector(c + ":")) }; return text.head }
    text.setSelectedRange(NSRange(location: 0, length: 0))
    check(press("moveRight", "moveRight") == 2 && press("moveLeft") == 1, "arrow keys")
    text.setSelectedRange(NSRange(location: at("😀"), length: 0)); check(press("moveRight") == at("b 👩"), "an emoji is one step")
    text.setSelectedRange(NSRange(location: at("👩"), length: 0)); check(press("moveRight") == at(" e"), "so is a family of them")
    check(press("moveToBeginningOfDocument", "moveWordRight") == 5 && press("moveWordRight") == 10 && press("moveWordLeft") == 6, "word by word")
    check(press("moveToEndOfLine") == odd[0].count && press("moveToBeginningOfLine") == 0, "ends of a row")
    text.setSelectedRange(NSRange(location: 10, length: 0))
    check(press("moveDown", "moveDown") == at("a😀") - 1 && text.row(at: press("moveUp", "moveUp")) == 0 && text.head == 10, "up and down keep their column past an empty row")
    check(press("moveToEndOfDocument") == all.length && press("moveDown") == all.length, "the end stays the end")
    text.setSelectedRange(NSRange(location: 6, length: 0)); _ = press("moveRightAndModifySelection", "moveRightAndModifySelection"); check(selected() == "te", "Shift selects")
    check(press("moveLeft") == 6 && selected().isEmpty, "an arrow key lets go on its side")
    _ = press("moveDownAndModifySelection"); check(selected().hasPrefix("text, 42)\n"), "Shift with the down key")

    // Wrapping
    let sentence = "The quick brown fox jumps over the lazy dog, and then it does the same thing once more. "
    let prose = "# Title\n" + (1...200).map { "\($0). " + String(repeating: sentence, count: 3) + "\n\n" }.joined()
    write("plan.md", prose); write("wide.swift", (1...300).map { "        let value\($0) = compute(" + (1...30).map { "argument\($0)" }.joined(separator: ", ") + ")\n" }.joined()); spin(0.3)
    openAndWait("plan.md"); if code.isPreviewing { reader.togglePreview(); wait(nil) { !reader.isLoading } }
    let page = text.string as NSString, second = page.range(of: "2. The").location, lineEnds = { (r: Int) in Int((text.height(ofRow: r) / text.lineHeight).rounded()) }
    check(text.wraps && text.frame.width == text.visibleRect.width && lineEnds(1) > 1 && lineEnds(2) == 1, "text wraps from the start")
    let pieces = text.rects(for: text.characters(ofRow: 3))
    check(pieces.count == lineEnds(3) && pieces.allSatisfy { $0.maxX <= text.visibleRect.width } && pieces[1].minX > pieces[0].minX + 20, "lines fit the window, and a list item continues below its words")
    var lost = 0
    for i in second..<second + 250 { let p = text.place(of: i), hit = text.index(at: NSPoint(x: p.x + 1, y: p.y + 5)); if hit != i { lost += 1 } }
    check(lost == 0, "clicks land on the right character in wrapped lines too (\(lost) wrong)")
    text.setSelectedRange(NSRange(location: second, length: 0)); let from = text.place(of: second).y
    _ = press("moveDown"); check(text.place(of: text.head).y == from + text.lineHeight && text.row(at: text.head) == 3, "the down key goes to the next line of the same row")
    for _ in 0..<lineEnds(3) { _ = press("moveDown") }; check(text.row(at: text.head) == 4 || text.row(at: text.head) == 5, "and on to the next row")
    shot("32-wrap")
    text.scroll(NSPoint(x: 0, y: text.y(ofRow: 201) + 7)); let kept = text.rowRange(in: text.visibleRect).lowerBound, width = window.frame
    window.setFrame(NSRect(x: width.minX, y: width.minY, width: 700, height: width.height), display: true); window.layoutIfNeeded(); spin(0.1)
    check(text.rowRange(in: text.visibleRect).lowerBound == kept && text.frame.width == text.visibleRect.width, "making the window narrower keeps your place")
    window.setFrame(width, display: true); window.layoutIfNeeded(); spin(0.1); check(text.rowRange(in: text.visibleRect).lowerBound == kept, "and wider again")
    openAndWait("wide.swift"); check(!text.wraps && text.frame.width > text.visibleRect.width, "code doesn’t, unless asked to")
    text.scroll(NSPoint(x: 0, y: text.y(ofRow: 150))); reader.toggleWrapping()
    check(text.wraps && lineEnds(150) > 2 && text.rowRange(in: text.visibleRect).lowerBound == 150, "Wrap Lines wraps code, and keeps your place"); shot("33-wrap-code"); shot("33-wrap-code-dark", dark: true)
    wait("a new file is listed") { reader.changes["wide.swift"] != nil && !reader.isLoading }
    reader.markRead(); wait(nil) { reader.changes["wide.swift"] == nil }; openAndWait("wide.swift") // So the next edit has something to be compared with.
    let topBefore = code.topLine
    Settings.sideBySide.value = true; write("wide.swift", (1...300).map { $0 == 20 ? "        short\n" : "        let value\($0) = compute(" + (1...30).map { "argument\($0)" }.joined(separator: ", ") + ")\n" }.joined())
    wait("side by side while wrapped") { !reader.isLoading && reader.oldCode?.isHidden == false && code.document.added == 1 }
    window.layoutIfNeeded(); guard let left = reader.oldCode?.textView else { return }
    spin(0.1); check(abs(code.topLine - topBefore) <= 1 && reader.oldCode!.topLine == code.topLine, "both sides stay where you were (\(topBefore), then \(code.topLine) and \(reader.oldCode!.topLine))")
    check(text.rows.indices.allSatisfy { text.y(ofRow: $0) == left.y(ofRow: $0) } && text.height(ofRow: 19) > text.lineHeight, "rows stay level, even when one side needs more lines"); shot("34-wrap-sides")
    window.setFrame(NSRect(x: width.minX, y: width.minY, width: 760, height: width.height), display: true); window.layoutIfNeeded(); spin(0.1)
    check(text.rows.indices.allSatisfy { text.y(ofRow: $0) == left.y(ofRow: $0) } && text.frame.width == text.visibleRect.width && left.frame.width == left.visibleRect.width, "also in a narrower window")
    check(abs(code.topLine - topBefore) <= 1 && reader.oldCode!.topLine == code.topLine, "and still in the same place (\(code.topLine) and \(reader.oldCode!.topLine))")
    window.setFrame(width, display: true); window.layoutIfNeeded()
    Settings.sideBySide.value = false; reader.toggleWrapping(); wait(nil) { !reader.isLoading }; check(!text.wraps && text.height(ofRow: 150) == text.lineHeight, "and back")
    write("faces.txt", String(repeating: "👩‍👩‍👧", count: 300) + "\n" + String(repeating: "नेपाली", count: 100)); spin(0.3); openAndWait("faces.txt")
    let whole = { (i: Int) in i == text.text.units.count || (text.string as NSString).rangeOfComposedCharacterSequence(at: i).location == i }
    check(lineEnds(0) > 5 && lineEnds(1) > 2 && (0..<lineEnds(0) + lineEnds(1)).allSatisfy { k in stride(from: 0, to: text.bounds.width, by: 37).allSatisfy { whole(text.index(at: NSPoint(x: $0, y: text.y(ofRow: 0) + (CGFloat(k) + 0.5) * text.lineHeight))) } }, "no click lands inside an emoji")

    // Finding
    let find = { (tag: NSTextFinder.Action) in let i = NSMenuItem(); i.tag = tag.rawValue; reader.findInFile(i) }
    openAndWait("short.swift"); write("many.txt", (1...3000).map { "line \($0) Needle needle\n" }.joined()); spin(0.3); openAndWait("many.txt")
    let bar = code.findBar
    func look(for s: String) { bar.field.stringValue = s; bar.search(jump: true); wait(nil) { bar.count.stringValue != "…" && (s.isEmpty || !text.sheet.matches.isEmpty || bar.count.stringValue == "No matches") }; spin(0.05) }
    find(.showFindInterface); check(code.isFinding, "the find bar opens")
    look(for: "needle"); check(text.sheet.matches.count == 6000 && bar.count.stringValue == "1 of 6,000" && selected() == "Needle", "all matches are found, whatever the case (\(bar.count.stringValue))")
    shot("30-find"); shot("30-find-dark", dark: true)
    look(for: "Needle"); check(text.sheet.matches.count == 3000, "a capital letter makes case matter")
    find(.nextMatch); check(bar.count.stringValue == "2 of 3,000", "next match"); find(.previousMatch); find(.previousMatch)
    check(bar.count.stringValue == "3,000 of 3,000" && text.visibleRect.maxY > text.y(ofRow: 2999), "going back from the first reaches the last, and shows it")
    look(for: "nothing like this"); check(bar.count.stringValue == "No matches" && text.sheet.matches.isEmpty, "no matches")
    look(for: "line 2999"); write("many.txt", "new top\n" + (1...3000).map { "line \($0) Needle needle\n" }.joined())
    wait("a live edit keeps the search") { text.rows.count == 3001 && text.sheet.matches.first.map { text.row(at: $0.lowerBound) } == 2999 }
    bar.close(); check(!code.isFinding && text.sheet.matches.isEmpty, "the find bar closes")

    // VoiceOver
    openAndWait("odd.txt"); text.setSelectedRange(all.range(of: "ASCII"))
    check(text.accessibilityRole() == .textArea && text.accessibilitySelectedText() == "ASCII" && text.accessibilityInsertionPointLineNumber() == 6, "VoiceOver hears the selection")
    check(text.accessibilityString(for: text.accessibilityRange(forLine: 1)) == odd[1] + "\n" && text.accessibilityRange(for: at("👩")).length == 8 && text.accessibilityString(for: NSRange(location: 1_000_000, length: 5)) == "", "and rows, whole characters and places that don’t exist")
    check(text.accessibilityFrame(for: all.range(of: "plain")).width > 30, "and knows where text is on screen")

    // Colours
    openAndWait("short.swift"); window.appearance = NSAppearance(named: .aqua); spin(0.1)
    func has(_ kind: TokenKind, in words: String) -> Bool {
        let r = text.rects(for: (text.string as NSString).range(of: words))[0], image = draw(text).image, scale = CGFloat(image.pixelsWide) / text.visibleRect.width
        var c = NSColor.black; window.appearance!.performAsCurrentDrawingAppearance { c = Theme.color(kind).usingColorSpace(.sRGB)! }
        var nearest = 3.0
        for x in stride(from: r.minX, to: r.maxX, by: 0.5) { for y in stride(from: r.minY, to: r.maxY, by: 0.5) {
            guard let p = image.colorAt(x: Int((x - text.visibleRect.minX) * scale), y: Int((y - text.visibleRect.minY) * scale))?.usingColorSpace(.sRGB) else { continue }
            nearest = min(nearest, abs(p.redComponent - c.redComponent) + abs(p.greenComponent - c.greenComponent) + abs(p.blueComponent - c.blueComponent))
        } }
        return nearest < 0.3 // Thin letters never quite reach their colour.
    }
    let seen = [has(.keyword, in: "import"), has(.comment, in: "// why"), !has(.keyword, in: "answer")]
    check(!seen.contains(false), "colours are where they belong \(seen)")
    window.appearance = NSAppearance(named: .darkAqua); spin(0.1); check(has(.keyword, in: "import"), "and change with dark mode"); window.appearance = nil

    // Speed
    for (lines, name) in [(1_000, "small"), (60_000, "long"), (490_000, "huge")] {
        write("\(name).ts", String(repeating: lines < 100_000 ? "  const total = rows.reduce((a, b) => a + b, 0) // sum\n" : "const total = 0 // sum\n", count: lines)); spin(0.3)
        let start = Date(); var stall = 0.0, last = Date()
        reader.open("\(name).ts"); while reader.isLoading { spin(0.001); stall = max(stall, Date().timeIntervalSince(last)); last = Date() }
        let first = draw().ms, total = Date().timeIntervalSince(start) * 1000
        text.scroll(NSPoint(x: 0, y: text.bounds.maxY - text.visibleRect.height)); let end = draw().ms
        print(String(format: "      %d lines: open %.0f ms, window busy for %.0f ms, draw %.0f ms, at the end %.0f ms", lines, total, stall * 1000, first, end))
        check(stall < 0.1 && text.rows.count == lines && text.rowRange(in: text.visibleRect).upperBound == lines, "\(lines.formatted()) lines don’t block the window")
        try! fm.removeItem(atPath: dir + "/\(name).ts")
    }
    write("rows.txt", String(repeating: "\n", count: 700_000)); spin(0.3); openAndWait("rows.txt")
    check(text.rows.count == 500_001 && text.string.hasSuffix("\n… \(200_000.formatted()) more lines aren’t shown") && code.document.message == nil, "too many lines are cut, and it says so")
    closeProject()
}
