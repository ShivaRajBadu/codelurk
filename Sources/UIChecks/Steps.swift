import AppKit
import ReaderCore
@testable import ReaderUI

/// Reading everything an agent changed: from change to change and file to file, with marks beside the scroll bar.
func checkSteps() {
    let clip = code.scroll.contentView
    func loaded() { wait(nil) { !reader.isLoading } }
    func said(_ s: String) -> Bool { reader.status.stringValue == s }
    func lines(_ n: Int, _ change: [Int: String] = [:]) -> String { (1...n).map { (change[$0] ?? "line \($0)") + "\n" }.joined() }
    func onScreen(_ row: Int) -> Bool { text.rowRange(in: clip.bounds).contains(row) }
    write("one.txt", lines(400)); write("two.txt", lines(400)); write("gone.txt", "bye\n"); write("same.txt", "same\n"); writePicture("pic.png", 300, 200)
    write("space.py", "def f(x):\n    if x:\n        return 1\n    return 2\n"); openTestFolder()
    reader.nextChange(); check(said("No changes"), "with nothing changed, it says so")

    // In the order of the list, which has the newest first
    func edit(_ p: String, _ body: () -> Void) { body(); wait(nil) { reader.changes[p] != nil } }
    edit("one.txt") { write("one.txt", lines(400, [50: "one a", 300: "one b"])) }; spin(1.05) // The list goes by file dates.
    edit("pic.png") { writePicture("pic.png", 200, 300) }; spin(0.1)
    edit("gone.txt") { unlink(dir + "/gone.txt") }; spin(0.1)
    edit("two.txt") { write("two.txt", lines(400, [200: "two a"])) }
    check(reader.sidebar.ordered == ["two.txt", "gone.txt", "pic.png", "one.txt"], "newest first \(reader.sidebar.ordered)")
    openAndWait("same.txt"); reader.nextChange(); loaded(); check(reader.current == "two.txt" && onScreen(code.hunks[0]) && reader.status.stringValue.hasSuffix("1 of 4"), "Next Change starts with the first file (\(reader.status.stringValue))")
    reader.nextChange(); loaded(); check(reader.current == "gone.txt", "after the last change of a file comes the next file")
    reader.nextChange(); loaded(); check(reader.current == "pic.png", "a deleted file doesn’t hold it up")
    reader.nextChange(); loaded(); check(reader.current == "one.txt" && onScreen(code.hunks[0]), "nor does a picture")
    reader.nextChange(); check(reader.current == "one.txt" && onScreen(code.hunks[1]), "then through the changes of the file")
    reader.nextChange(); check(reader.current == "one.txt" && said("That was the last change"), "until the very last")
    reader.previousChangedFile(); reader.previousChangedFile(); reader.previousChangedFile(); loaded(); check(reader.current == "two.txt", "files can be skipped, also quickly")
    reader.previousChange(); check(said("That was the first change"), "the first one is announced too")
    reader.nextChangedFile(); reader.nextChangedFile(); reader.nextChangedFile(); loaded(); reader.previousChangedFile(); loaded(); reader.nextChangedFile(); loaded(); reader.previousChange(); loaded()
    check(reader.current == "pic.png", "back goes to the file before"); reader.previousChange(); reader.previousChange(); loaded(); reader.previousChange(); loaded()
    check(reader.current == "two.txt" && onScreen(code.hunks.last!), "and lands on its last change (\(reader.current ?? ""))")

    // Marks
    openAndWait("one.txt"); window.layoutIfNeeded(); let strip = code.marks
    func share(_ row: Int) -> Int { Int(text.y(ofRow: row) * strip.bounds.height / text.textHeight) }
    check(!strip.isHidden && strip.bounds.width == MarkStrip.width && strip.points()[share(code.hunks[0]) + 2] == 3 && strip.points()[share(code.hunks[1]) + 2] == 3, "every change has a mark beside the scroll bar")
    check(strip.points().filter { $0 != 0 }.count < 12 && strip.frame.minX >= code.scroll.frame.maxX, "and nothing else does, clear of the scroll bar")
    strip.click(at: CGFloat(share(code.hunks[1]) + 1)); check(onScreen(code.hunks[1]), "clicking a mark goes there")
    strip.click(at: 1); check(clip.bounds.minY == 0, "clicking elsewhere goes to that place")
    shot("40-marks"); shot("40-marks-dark", dark: true)
    openAndWait("same.txt"); window.layoutIfNeeded(); check(strip.isHidden && strip.bounds.width == 0, "without changes there is no strip")
    write("many.txt", lines(60_000)); wait(nil) { reader.changes["many.txt"] != nil }; reader.workspace!.markReadFromDisk("many.txt"); wait(nil) { reader.changes["many.txt"] == nil }
    write("many.txt", lines(60_000, Dictionary(uniqueKeysWithValues: (0..<30_000).map { ($0 * 2 + 1, "edit \($0)") }))); wait(nil) { reader.changes["many.txt"] != nil }
    openAndWait("many.txt"); let slow = draw(strip).ms, again = draw(strip).ms
    print(String(format: "      marks for 30,000 changes: %.0f ms, then %.1f ms", slow, again)); check(slow < 150 && strip.points().allSatisfy { $0 == 3 }, "30,000 changes are merged")

    // Only spaces
    write("space.py", "def f(x):\n    if x:\n            return 1\n\treturn 2\n\n    print(x)\n"); wait(nil) { reader.changes["space.py"] != nil }; openAndWait("space.py")
    check(code.document.added == 4, "usually every changed line shows"); reader.toggleSpaces(); loaded()
    check(code.document.added == 2 && code.document.removed == 0 && reader.status.stringValue.contains("2 whitespace changes hidden"), "ignored spaces are counted, not forgotten (\(reader.status.stringValue))")
    check(text.string.contains("            return 1\n\treturn 2"), "and the current version is shown"); shot("41-spaces")
    Settings.sideBySide.value = true; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == false }
    check(reader.oldCode!.textView.string.contains("\n        return 1\n    return 2") && reader.oldCode!.marks.isHidden && !strip.isHidden, "side by side shows both versions as they are")
    Settings.sideBySide.value = false; reader.toggleSpaces(); loaded()

    // One key for everything
    func listed(_ a: [String]) { wait(nil) { Set(reader.sidebar.ordered) == Set(a) && !reader.isLoading } }
    openAndWait("one.txt"); reader.markRead(); check(reader.current == reader.sidebar.ordered.first, "after the last file, Mark as Read goes on with the first")
    listed(["many.txt", "space.py", "two.txt", "gone.txt", "pic.png"])
    for _ in 0..<5 { let was = reader.current!; reader.markRead(); wait(nil) { reader.changes[was] == nil && !reader.isLoading } }
    check(reader.changes.isEmpty && said("Everything is read"), "and one key reads everything, pictures and deleted files too (\(reader.status.stringValue))")
    closeProject()
}
