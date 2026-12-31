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
        for i in text.characters(ofRow: row).location...NSMaxRange(text.characters(ofRow: row)) { let x = text.x(of: i); if x < last { backwards += 1 }; last = x }
    }
    check(backwards == 0, "places never run backwards in text that reads left to right")
    let tab = text.rects(for: all.range(of: "tab"))[0], column = text.rects(for: all.range(of: "plain"))[0].width / 5
    check(abs(tab.minX - CodeTextView.margin.width - 4 * column) < 0.01, "a tab is 4 columns wide")
    let hebrew = all.range(of: "\"שלום עולם\""), covered = text.rects(for: hebrew).reduce(0) { $0 + $1.width }
    check(abs(covered - (text.x(of: NSMaxRange(hebrew)) - text.x(of: hebrew.location))) < 1, "text in two directions is covered completely")
    check(text.index(at: NSPoint(x: 5000, y: text.y(ofRow: 0) + 3)) == odd[0].count && text.index(at: NSPoint(x: 20, y: -50)) == 0 && text.index(at: NSPoint(x: 20, y: 9000)) == all.length, "places outside the text")

    // The mouse
    func mouse(_ type: NSEvent.EventType, at i: Int, clicks: Int = 1, _ flags: NSEvent.ModifierFlags = []) {
        let p = text.convert(NSPoint(x: text.x(of: i) + 1, y: text.y(ofRow: text.row(at: i)) + 5), to: nil)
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
    check(text.name(at: at("answer") == NSNotFound ? at("indented") + 13 : 0) == "indented_name" && text.name(at: at(", 42") + 3) == nil, "names, but not numbers")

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

    // Finding
    let find = { (tag: NSTextFinder.Action) in let i = NSMenuItem(); i.tag = tag.rawValue; reader.findInFile(i) }
    openAndWait("short.swift"); write("many.txt", (1...3000).map { "line \($0) Needle needle\n" }.joined()); spin(0.3); openAndWait("many.txt")
    let bar = code.findBar
    func look(for s: String) { bar.field.stringValue = s; bar.search(jump: true); wait(nil) { bar.count.stringValue != "…" && (s.isEmpty || !text.matches.isEmpty || bar.count.stringValue == "No matches") }; spin(0.05) }
    find(.showFindInterface); check(code.isFinding, "the find bar opens")
    look(for: "needle"); check(text.matches.count == 6000 && bar.count.stringValue == "1 of 6,000" && selected() == "Needle", "all matches are found, whatever the case (\(bar.count.stringValue))")
    shot("30-find"); shot("30-find-dark", dark: true)
    look(for: "Needle"); check(text.matches.count == 3000, "a capital letter makes case matter")
    find(.nextMatch); check(bar.count.stringValue == "2 of 3,000", "next match"); find(.previousMatch); find(.previousMatch)
    check(bar.count.stringValue == "3,000 of 3,000" && text.visibleRect.maxY > text.y(ofRow: 2999), "going back from the first reaches the last, and shows it")
    look(for: "nothing like this"); check(bar.count.stringValue == "No matches" && text.matches.isEmpty, "no matches")
    look(for: "line 2999"); write("many.txt", "new top\n" + (1...3000).map { "line \($0) Needle needle\n" }.joined())
    wait("a live edit keeps the search") { text.rows.count == 3001 && text.matches.first.map { text.row(at: $0.location) } == 2999 }
    bar.close(); check(!code.isFinding && text.matches.isEmpty, "the find bar closes")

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
