import AppKit
import ReaderCore
@testable import ReaderUI

/// Showing only the changed parts of a file.
func checkParts() {
    let clip = code.scroll.contentView
    func lines(_ change: [Int: String] = [:]) -> String { (1...2000).map { change[$0] ?? ($0 % 100 == 1 ? "func part\($0)() {" : $0 % 100 == 99 ? "}" : "  line \($0)") }.joined(separator: "\n") + "\n" }
    func loaded(_ name: String? = nil, _ ok: @escaping () -> Bool = { true }) { wait(name) { !reader.isLoading && ok() } }
    func gaps() -> [Int] { text.rows.indices.filter { text.rows[$0].kind == .gap } }
    func title(_ i: Int) -> String { text.substring(text.characters(ofRow: gaps()[i])) }
    func shows(_ line: Int32) -> Bool { text.rows.contains { $0.isCurrent && $0.line == line - 1 } }
    write("a.swift", lines()); write("b.swift", lines()); write("same.swift", lines()); write("page.md", (1...60).map { "Text \($0)\n" }.joined(separator: "\n")); openTestFolder()
    let edited = lines([500: "  ONE", 1500: "  TWO\n  THREE"])
    write("a.swift", edited); write("b.swift", lines([1000: "  B"])); write("page.md", (1...60).map { "Text \($0 == 30 ? "new" : String($0))\n" }.joined(separator: "\n"))
    wait(nil) { reader.changes.count == 3 }
    openAndWait("a.swift"); check(gaps().isEmpty && text.rows.count > 2000, "everything shows at first")
    reader.toggleOnlyChanges(); loaded("only the changed parts show") { gaps().count == 3 }
    check(text.rows.count < 30 && shows(497) && shows(503) && !shows(496) && !shows(504), "with three lines around each change")
    check(title(0).contains("496 unchanged lines") || title(0).contains((496).formatted() + " unchanged lines"), "a row says how many are left out: \(title(0))")
    check(title(0).contains("part401") && title(1).contains("part1401"), "and which function the next lines are in: \(title(1))")
    check(code.hunks.count == 2, "there are still two changes")
    let numbers = CGFloat(("2001" as NSString).size(withAttributes: [.font: code.gutter.font]).width)
    check(code.gutter.frame.width >= numbers + 16, "the numbers have room")
    shot("50-parts"); shot("50-parts-dark", dark: true)
    check(code.jumpToChange(forward: true) || code.jumpToChange(forward: false), "stepping works")

    // Opening what is left out
    clip.scroll(to: .zero); reader.showGap(gaps()[0]); loaded("a click shows the lines") { gaps().count == 2 && shows(1) && shows(400) }
    check(clip.bounds.minY == 0, "where the row was")
    write("a.swift", "new first line\n" + edited); loaded("an edit above") { shows(1) && text.rows.contains { $0.kind == .added && $0.line == 0 } }
    check(gaps().count == 2 && shows(300), "leaves them open")
    let top = gaps()[0]; clip.scroll(to: NSPoint(x: 0, y: text.y(ofRow: top))); code.scroll.reflectScrolledClipView(clip)
    let at = text.y(ofRow: top) - clip.bounds.minY, first = code.document.gaps[0].lowerBound
    reader.showGap(top); loaded(nil) { gaps().count == 1 }
    check(text.row(ofLine: first).map { abs(text.y(ofRow: $0) - clip.bounds.minY - at) < 1 } == true, "lines opened at the top of the screen stay on screen")
    openAndWait("b.swift"); check(gaps().count == 2, "another file starts with its own parts")
    openAndWait("a.swift"); check(gaps().count >= 2, "and so does coming back")

    // Lines that aren’t shown
    write("a.swift", edited); wait(nil) { !reader.isLoading && !text.rows.contains { $0.kind == .added && $0.line == 0 } }
    openAndWait("same.swift"); openAndWait("a.swift"); reader.goTo(line: 999); loaded("going to a hidden line shows it") { shows(1000) }
    check(!shows(990) && text.row(at: text.selectedRange().location) == text.row(ofLine: 999), "with a few around it, and goes there")
    let row = gaps()[0]; text.setSelectedRange(NSRange(location: text.characters(ofRow: row).location, length: 0)); text.showsCursorLine = true
    check(code.selectedLines() == nil && code.sheet.changeAtCursor == nil, "the row itself is neither a line nor a change")
    text.setSelectedRange(NSUnionRange(text.characters(ofRow: row - 1 < 0 ? row : row - 1), text.characters(ofRow: row + 1)))
    if let s = code.selectedLines() { check(!s.removed && s.code.contains("unchanged lines") && s.last == Int(text.rows[row + 1].line) + 1, "a comment across it says that lines are left out") } else { check(false, "a comment across it") }
    let find = NSMenuItem(); find.tag = NSTextFinder.Action.showFindInterface.rawValue
    reader.findInFile(find); loaded("searching looks at the whole file") { gaps().isEmpty && shows(1) }
    openAndWait("b.swift"); check(gaps().isEmpty, "also in the next file, while the search is open")
    code.findBar.onClose?(); openAndWait("a.swift"); check(!gaps().isEmpty, "and no longer than that")

    // Side by side
    reader.goTo(line: 499); loaded()
    Settings.sideBySide.value = true; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == false }
    let old = reader.oldCode!.textView
    check(!gaps().isEmpty && old.rows.count == text.rows.count && old.rows.indices.allSatisfy { (old.rows[$0].kind == .gap) == (text.rows[$0].kind == .gap) }, "side by side, both leave out the same lines"); shot("51-parts-sides")
    let before = gaps().count; old.onGap?(gaps()[0]); loaded("a click on the left opens both") { gaps().count == before - 1 && old.rows.count == text.rows.count }
    Settings.sideBySide.value = false; loaded()

    // Keys, pages and files without changes
    openAndWait("b.swift"); text.setSelectedRange(NSRange(location: text.characters(ofRow: gaps()[0]).location, length: 0)); text.showsCursorLine = true
    text.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!)
    loaded("Return opens the lines too") { gaps().count == 1 }
    openAndWait("same.swift"); check(gaps().isEmpty && text.rows.count > 1999, "a file without changes shows everything")
    openAndWait("page.md"); if code.isPreviewing { reader.togglePreview(); loaded() }
    check(!gaps().isEmpty, "the source of a page leaves lines out"); reader.togglePreview(); loaded(nil) { code.isPreviewing }
    check(code.document.gaps.isEmpty, "the formatted page doesn’t"); reader.togglePreview(); loaded()
    let sneaky = lines([100: "  x", 1600: "  let ad\u{200B}min = 1"]); write("same.swift", sneaky); wait(nil) { reader.changes["same.swift"] != nil }
    openAndWait("same.swift"); reader.markRead(); wait(nil) { reader.changes["same.swift"] == nil && !reader.isLoading }
    write("same.swift", sneaky.replacingOccurrences(of: "line 50\n", with: "changed\n")); wait(nil) { reader.changes["same.swift"] != nil }
    openAndWait("same.swift"); check(shows(1600) && !shows(1590) && !reader.hiddenButton.isHidden, "a line with a hidden character is never left out")
    write("ends.swift", "func early() {\n  one()\n}\n" + (0..<20).map { "let a\($0) = 1\n" }.joined()); wait(nil) { reader.changes["ends.swift"] != nil }
    openAndWait("ends.swift"); reader.markRead(); wait(nil) { reader.changes["ends.swift"] == nil && !reader.isLoading }
    write("ends.swift", "func early() {\n  one()\n}\n" + (0..<20).map { "let a\($0) = \($0 == 15 ? 2 : 1)\n" }.joined()); wait(nil) { reader.changes["ends.swift"] != nil }
    openAndWait("ends.swift"); check(!gaps().isEmpty && !title(0).contains("early"), "a function that has ended isn’t named: \(title(0))")
    openAndWait("b.swift"); reader.toggleOnlyChanges(); loaded("turning it off shows everything") { gaps().isEmpty && text.rows.count > 2000 }
    closeProject()
}
