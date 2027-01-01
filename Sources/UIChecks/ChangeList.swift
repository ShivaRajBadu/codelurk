import AppKit
import ReaderCore
@testable import ReaderUI

/// The list of changes: how much changed, files nobody reads, and marking one change at a time.
func checkChangeList() {
    let table = reader.sidebar.table
    func names() -> [String] { (0..<table.numberOfRows).map { reader.sidebar.file(atRow: $0) ?? "group" } }
    func count(_ p: String) -> String { reader.sidebar.counts[p].map { "\($0.added.map(String.init) ?? "?") \($0.removed.map(String.init) ?? "?")" } ?? "none" }
    func lines(_ change: [Int: String] = [:]) -> String { (1...300).map { (change[$0] ?? "line \($0)") + "\r\n" }.joined() }
    write("a.txt", lines()); write("b.txt", "b\n"); write("gone.txt", "bye\nnow\n"); writePicture("pic.png", 30, 20); write("package-lock.json", "{}\n"); write("deep/folder/yarn.lock", "x\n"); openTestFolder()
    reader.showChanged(); window.layoutIfNeeded()
    write("a.txt", lines([10: "ten", 150: "x\r\ny", 290: ""])); write("new.txt", "1\n2\n3\n"); unlink(dir + "/gone.txt"); writePicture("pic.png", 20, 30); write("package-lock.json", "{ }\n"); write("deep/folder/yarn.lock", "y\n")
    wait(nil) { reader.changes.count == 6 }; window.layoutIfNeeded()
    wait("each file says how much changed") { window.layoutIfNeeded(); return count("a.txt") == "4 3" && count("new.txt") == "3 0" && count("gone.txt") == "0 2" }
    wait("except pictures") { count("pic.png") == "? ?" }
    check(names().last == "group" && names().count == 5 && reader.sidebar.ordered.suffix(2).allSatisfy { $0.hasSuffix("lock") || $0.hasSuffix("lock.json") }, "files nobody reads are last, in a closed group \(names())"); shot("42-list"); shot("42-list-dark", dark: true)
    check(count("package-lock.json") == "none", "and aren’t counted while it is closed")
    check(!reader.sidebar.tableView(table, shouldSelectRow: 4), "the title of the group isn’t a file")
    openAndWait(reader.sidebar.ordered[3]); reader.nextChangedFile(); wait(nil) { !reader.isLoading }
    check(reader.current == reader.sidebar.ordered[4] && names().count == 7 && reader.sidebar.file(atRow: table.selectedRow) == reader.current, "stepping on opens the group"); shot("43-group")
    reader.sidebar.toggleGenerated(); check(names().count == 5 && table.selectedRow == -1, "which can be closed again")
    write("b.txt", "B\nC\n"); wait("a new edit is counted") { window.layoutIfNeeded(); return count("b.txt") == "2 1" }
    write("b.txt", "B\nC\nD\n"); wait("and counted again") { window.layoutIfNeeded(); return count("b.txt") == "3 1" }

    // One change at a time
    openAndWait("a.txt"); let whole = fm.contents(atPath: dir + "/a.txt")!
    func marked(_ left: Int, _ name: String) { wait(name) { !reader.isLoading && code.hunks.count == left } }
    check(code.hunks.count == 3, "three changes"); reader.markChangeRead(); marked(2, "the change on screen is marked as read")
    wait("and the list counts the rest") { window.layoutIfNeeded(); return count("a.txt") == "3 2" }
    text.setSelectedRange(NSRange(location: 0, length: 0)); text.showsCursorLine = true; reader.markChangeRead()
    check(reader.status.stringValue == "Click the change first" && code.hunks.count == 2, "without a change at the cursor, nothing is marked")
    Settings.sideBySide.value = true; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == false }
    reader.nextChange(); reader.markChangeRead(); marked(1, "side by side too"); Settings.sideBySide.value = false; wait(nil) { !reader.isLoading }
    check(reader.changes["a.txt"] != nil, "until the last one, the file stays in the list")
    write("a.txt", lines([10: "ten", 150: "x\r\ny", 290: "", 200: "later"])); wait(nil) { !reader.isLoading && code.hunks.count == 2 }; check(true, "a later edit is still noticed")
    try! whole.write(to: URL(fileURLWithPath: dir + "/a.txt")); marked(1, "and forgotten when undone")
    _ = code.jumpToChange(forward: false); _ = code.jumpToChange(forward: true); if code.sheet.changeAtCursor == nil { text.setSelectedRange(text.characters(ofRow: code.hunks[0])); text.showsCursorLine = true }
    reader.markChangeRead(); wait("the last change takes the file off the list") { reader.changes["a.txt"] == nil }
    check(fm.contents(atPath: dir + "/a.txt") == whole, "and the file itself was never touched")
    wait(nil) { !reader.isLoading }; check(reader.current == reader.sidebar.ordered.first, "then the next file opens (\(reader.current ?? ""))")
    openAndWait("new.txt"); reader.markChangeRead(); wait("a new file is one change") { reader.changes["new.txt"] == nil }
    reader.showFiles(); closeProject()
}
