import AppKit
import ReaderCore
@testable import ReaderUI

/// Collapsing one function or all of them.
func checkFolding() {
    let clip = code.scroll.contentView
    func body(_ n: Int, _ extra: String = "") -> String { "  one\(n)() {\n" + (1...8).map { "    step(\($0), \(n))\n" }.joined() + extra + "    done\(n)()\n  }\n" }
    func source(_ change: [Int: String] = [:]) -> String { "import { step } from './step'\n\nexport class Flow {\n" + (1...30).map { body($0, change[$0] ?? "") }.joined(separator: "\n") + "}\n\nexport function last() {\n  finish()\n  end()\n}\n" }
    func loaded(_ name: String? = nil, _ ok: @escaping () -> Bool = { true }) { wait(name) { !reader.isLoading && ok() } }
    func gaps() -> [Int] { text.rows.indices.filter { text.rows[$0].kind == .gap } }
    func title(_ row: Int) -> String { text.substring(text.characters(ofRow: row)) }
    func put(_ line: Int32) { text.setSelectedRange(NSRange(location: text.characters(ofRow: text.row(ofLine: line)!).location, length: 0)); text.showsCursorLine = true }
    /// Sends a real key event through a copy of the menu, whose commands go to the test window.
    let menu = NSMenu(); menu.autoenablesItems = false
    for i in app.mainMenu!.items.flatMap({ $0.submenu?.items ?? [] }) where i.title.hasPrefix("Collapse") || i.title.hasPrefix("Expand") { let c = i.copy() as! NSMenuItem; c.target = reader; menu.addItem(c) }
    func key(_ c: String, _ code: CGKeyCode, shift: Bool) {
        // Made by the system from the key itself, and only handed to the menu, not sent to the Mac.
        let press = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
        press.flags = shift ? [.maskCommand, .maskAlternate, .maskShift] : [.maskCommand, .maskAlternate]
        let e = NSEvent(cgEvent: press)!
        check(menu.performKeyEquivalent(with: e), "the menu knows \(shift ? "⇧" : "")⌥⌘\(c)")
    }
    write("flow.ts", source()); write("other.ts", "const a = 1\n"); write("notes.md", "# One\n\ntext\n\n## Two\n\nmore\nand more\n"); openTestFolder(); openAndWait("flow.ts")
    let all = text.rows.count

    // One function
    put(6); key("[", 33, shift: false); loaded("⌥⌘[ collapses the function at the cursor") { gaps().count == 1 }
    check(title(gaps()[0]).hasSuffix("9 lines") && title(gaps()[0] - 1) == "  one1() {" && title(gaps()[0] + 1) == "  }", "its first line and its end stay \(title(gaps()[0]))")
    check(text.rows.count == all - 8, "and nothing else moves"); shot("60-fold"); shot("60-fold-dark", dark: true)
    key("]", 30, shift: false); loaded("⌥⌘] expands it again") { gaps().isEmpty && text.rows.count == all }
    put(6); reader.collapse(); loaded(nil) { gaps().count == 1 }; reader.showGap(gaps()[0]); loaded("so does a click on the row") { gaps().isEmpty }
    put(6); reader.collapse(); loaded(nil) { gaps().count == 1 }; put(3); reader.collapse(); loaded("again takes the class around it") { gaps().count == 1 && text.rows.count < 12 }
    reader.expand(); loaded("expanding the class leaves the function collapsed") { gaps().count == 1 && text.rows.count == all - 8 }
    reader.expandAll(); loaded(nil) { gaps().isEmpty }

    // The arrows
    let gutter = code.gutter, y = gutter.convert(NSPoint(x: 0, y: text.y(ofRow: text.row(ofLine: 3)!) + 5), from: text).y
    func click(_ x: CGFloat, _ y: CGFloat) { gutter.mouseDown(with: event(.leftMouseDown, at: NSPoint(x: x, y: y), in: gutter)); gutter.mouseUp(with: event(.leftMouseUp, at: NSPoint(x: x, y: y), in: gutter)) }
    click(6, y); loaded("a click on the arrow collapses it") { gaps().count == 1 }
    click(6, y); loaded("and expands it") { gaps().isEmpty }
    click(22, y); spin(0.1); check(!reader.isLoading && gaps().isEmpty && code.selectedLines()?.first == 4, "a click on the number chooses the line instead")
    click(6, y + text.lineHeight * 2); spin(0.1); check(!reader.isLoading && gaps().isEmpty && code.selectedLines()?.first == 6, "so does one where there is no arrow"); reader.asking.close()

    // All of them
    put(0); key("[", 33, shift: true); loaded("⇧⌥⌘[ collapses every function") { gaps().count == 31 }
    check(title(2) == "export class Flow {" && text.rows.count == 2 + 1 + 30 * 3 + 29 + 1 + 1 + 3 + (all - source().split(separator: "\n", omittingEmptySubsequences: false).count + 1), "the class stays open, so its functions are listed (\(text.rows.count) rows)"); shot("61-fold-all"); shot("61-fold-all-dark", dark: true)
    openAndWait("other.ts"); openAndWait("flow.ts"); check(gaps().count == 31, "they stay collapsed while another file is open")
    let target = Int32(3 + 12 * 20 + 4); reader.goTo(line: target); loaded("going to a line inside expands only that function") { gaps().count == 30 && text.row(at: text.selectedRange().location) == text.row(ofLine: target) }
    key("]", 30, shift: true); loaded("⇧⌥⌘] expands everything") { gaps().isEmpty && text.rows.count == all }
    clip.scroll(to: NSPoint(x: 0, y: text.y(ofRow: 200))); code.scroll.reflectScrolledClipView(clip); text.showsCursorLine = false
    let top = text.rows[text.rowRange(in: clip.bounds).lowerBound].line; reader.collapseAll(); loaded(nil) { gaps().count == 31 }
    let shown = text.rowRange(in: clip.bounds).filter { text.rows[$0].isCurrent }.map { text.rows[$0].line }
    check(shown.contains { abs($0 - top) <= 12 }, "you stay where you were reading (\(top), now \(shown.first ?? -1)–\(shown.last ?? -1))")

    // Changes are never lost from sight
    write("flow.ts", source([2: "    added()\n", 20: "    x()\n    y()\n"])); loaded("an edit leaves them collapsed") { gaps().count == 31 && code.document.added == 3 }
    let changed = gaps().filter { title($0).contains("changed") }
    check(changed.count == 2 && title(changed[0]).hasSuffix(", 1 changed") && title(changed[1]).hasSuffix(", 2 changed"), "the rows say what changed behind them \(changed.map(title))")
    check(code.hunks == changed && code.marks.marks.count == 2, "stepping stops there, and the marks show them"); clip.scroll(to: .zero); shot("62-fold-changes"); shot("62-fold-changes-dark", dark: true)
    reader.showGap(changed[0]); loaded("one click shows the change") { gaps().count == 30 && text.rows.contains { $0.kind == .added } }
    Settings.sideBySide.value = true; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == false }
    let old = reader.oldCode!.textView
    check(gaps().count == 30 && old.rows.count == text.rows.count && old.rows.indices.allSatisfy { (old.rows[$0].kind == .gap) == (text.rows[$0].kind == .gap) }, "both sides collapse together"); shot("63-fold-sides")
    Settings.sideBySide.value = false; loaded()
    reader.toggleOnlyChanges(); loaded("works along with only the changed parts") { !gaps().isEmpty && text.rows.count < 60 && gaps().contains { title($0).contains("2 changed") } }
    reader.toggleOnlyChanges(); loaded(nil) { gaps().count == 30 }

    // Searching, hidden characters, other files
    let find = NSMenuItem(); find.tag = NSTextFinder.Action.showFindInterface.rawValue
    reader.findInFile(find); loaded("searching looks inside them") { gaps().isEmpty }
    reader.collapseAll(); loaded("collapsing ends the search") { !code.isFinding && !gaps().isEmpty }
    reader.expandAll(); loaded()
    write("flow.ts", source([5: "    is\u{200B}Admin()\n"])); loaded(nil) { code.document.text.hiddenCount == 1 }
    reader.collapseAll(); loaded("a line with a hidden character stays on screen") { !gaps().isEmpty && !reader.hiddenButton.isHidden && text.string.contains("Admin()") }
    openAndWait("other.ts"); reader.collapseAll(); check(reader.status.stringValue == "Nothing to collapse in this file", "a file without functions says so")
    openAndWait("notes.md"); if code.isPreviewing { reader.togglePreview(); loaded() }
    reader.collapseAll(); loaded("sections of a text collapse too") { gaps().count == 1 }
    reader.togglePreview(); loaded(nil) { code.isPreviewing }; check(code.document.gaps.isEmpty && code.preview?.textView?.string.contains("more") == true, "the formatted page shows everything")
    closeProject()
}
