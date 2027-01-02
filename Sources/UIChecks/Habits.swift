import AppKit
import ReaderCore
@testable import ReaderUI

/// What people count on while an agent works: the place, the selection and the comment stay with the code they belong to.
func checkHabits() {
    func lines(_ r: ClosedRange<Int>) -> String { r.map { "line \($0) of the file\n" }.joined() }
    func top() -> String { text.substring(text.characters(ofRow: text.row(ofLine: code.topLine)!)) }
    func scrollTo(_ words: String) { text.scroll(NSPoint(x: 0, y: text.y(ofRow: text.row(at: (text.string as NSString).range(of: words).location)))) }
    func select(_ words: String, in t: CodeTextView = text) { t.setSelectedRange((t.string as NSString).range(of: words)) }
    func selected() -> String { text.substring(text.selectedRange()) }
    write("long.txt", lines(1...1200)); write("other.txt", "other\n"); write("folder/in.txt", "in\n"); write("page.md", "# One\n\n" + lines(1...300)); openTestFolder()

    // Live edits
    openAndWait("long.txt"); scrollTo("line 601 of"); select("line 610 of")
    let more = (1...100).map { "new \($0)\n" }.joined()
    write("long.txt", more + lines(1...1200)); wait(nil) { !reader.isLoading && code.document.added == 100 }
    check(top() == "line 601 of the file" && selected() == "line 610 of", "lines added above don’t move what you read or selected (\(top()), \(selected()))")
    write("long.txt", more + lines(1...50) + lines(100...1000) + "the end\n"); wait(nil) { !reader.isLoading && code.document.removed > 200 }
    check(top() == "line 601 of the file" && selected() == "line 610 of", "nor do lines removed above and below (\(top()), \(selected()))")
    check(code.selectedLines()?.code == "line 610 of the file" && code.selectedLines()?.first == 661, "a comment means the same line after an edit")

    // Comments
    openAndWait("other.txt"); reader.goBack(); wait(nil) { !reader.isLoading }
    check(reader.current == "long.txt" && top() == "line 601 of the file", "Back returns to the place in a changed file (\(top()))")
    reader.keep("long.txt"); openAndWait("other.txt"); openAndWait("long.txt")
    check(top() == "line 601 of the file", "and so does its tab, if nothing new has changed (\(top()))")
    let before = reader.changes["long.txt"]
    write("long.txt", more + lines(1...50) + lines(100...1000) + "a new end\n"); openAndWait("other.txt"); wait(nil) { reader.changes["long.txt"] != before }
    openAndWait("long.txt"); text.show(code.document); scrollTo("line 700 of")
    check(code.selectedLines()?.code == "line 700 of the file", "without a cursor, a comment is about the first line on screen")
    Settings.sideBySide.value = true; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == false }
    let left = reader.oldCode!; select("line 60 of", in: left.textView); let gone = left.selectedLines(beside: text.rows)
    check(gone?.code == "line 60 of the file" && gone?.removed == true, "a comment on the earlier version is about the line chosen there")
    select("line 300 of", in: left.textView); let same = left.selectedLines(beside: text.rows)
    check(same?.removed == false && same.map { (SourceText(data: fm.contents(atPath: dir + "/long.txt")!)!).lineRange($0.first - 1) }.map { r in String(decoding: SourceText(data: fm.contents(atPath: dir + "/long.txt")!)!.units[r], as: UTF16.self) } == "line 300 of the file", "and has the line number of the current version where the line still exists")
    Settings.sideBySide.value = false; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == true }
    window.makeFirstResponder(text); select("line 700 of"); reader.writeNote()
    let box = reader.asking.box; check(reader.asking.isOpen, "the comment box opens")
    box.words = "half a thought"; reader.writeNote(); check(reader.asking.isOpen && box.words == "half a thought", "⌘E again keeps what was written")
    write("long.txt", "one more\n" + more + lines(1...50) + lines(100...1000) + "a new end\n"); wait(nil) { !reader.isLoading && code.document.added == 102 }
    check(reader.asking.isOpen && box.words == "half a thought", "so does an edit by the agent"); let number = reader.asking.note!.first; box.sends()
    check(copied() == "half a thought\nlong.txt:\(number) (“line 700 of” at column 1)\n```\nline 700 of the file\n```\n", "and the comment has the line number of now (\(copied()), not \(number))"); reader.asking.close()

    // Text size
    scrollTo("line 500 of"); for _ in 0..<4 { reader.biggerText() }; wait(nil) { !reader.isLoading }
    check(top() == "line 500 of the file", "a bigger text size keeps the place (\(top()))"); reader.defaultText(); wait(nil) { !reader.isLoading }

    // Lists
    let outline = reader.sidebar.outline
    func isOpen() -> Bool { (0..<outline.numberOfRows).contains { (outline.item(atRow: $0) as? Node)?.rel == "folder/in.txt" } }
    openAndWait("folder/in.txt"); check(isOpen(), "the open file is shown in the tree")
    outline.collapseItem(outline.item(atRow: 0)); write("folder/in.txt", "in\nedited\n"); wait(nil) { reader.changes["folder/in.txt"] != nil && !reader.isLoading }; spin(0.2)
    check(!isOpen(), "an edit doesn’t open a folder you closed")
    let twins = Node(name: "folder", rel: "folder", isDirectory: true); twins.children = ["in.txt", "in.txt"].map { Node(name: $0, rel: "folder/" + $0, isDirectory: false) }
    check(twins.reload(root: dir) && twins.children!.map(\.name) == ["in.txt"], "two names that look the same don’t stop the tree")
    while !reader.tabs.isEmpty { reader.closeTab() }
    check(outline.selectedRow == -1 && reader.sidebar.table.selectedRow == -1, "with no file open, no file is selected, so any can be clicked")
    reader.sidebar.search.focus(with: "line 42 of"); wait(nil) { !reader.sidebar.search.isSearching && !reader.sidebar.search.matches.isEmpty }
    let result = (0..<reader.sidebar.search.table.numberOfRows).first { reader.sidebar.search.tableView(reader.sidebar.search.table, shouldSelectRow: $0) }!
    reader.sidebar.search.open(row: result); wait(nil) { !reader.isLoading }; openAndWait("other.txt"); reader.sidebar.search.open(row: result); wait(nil) { !reader.isLoading }
    check(selected() == "line 42 of", "a search result opens as often as it is clicked (\(selected()))")

    // Messages and previews
    reader.notify("Copied"); write("other.txt", "edited\n"); wait(nil) { reader.changes["other.txt"] != nil }
    check(reader.status.stringValue == "Copied", "a message isn’t wiped by an edit elsewhere")
    check(!PreviewFiles.isPagePart("notes.txt") && !PreviewFiles.isPagePart("server.log") && PreviewFiles.isPagePart("a/Style.CSS"), "only files a page can use reload it")
    openAndWait("page.md"); window.makeFirstResponder(text)
    if code.isPreviewing { reader.togglePreview(); wait(nil) { !reader.isLoading } }
    window.makeFirstResponder(text); reader.togglePreview(); wait(nil) { !reader.isLoading && code.isPreviewing }
    check(window.firstResponder === code.preview!.textView && code.scroll.isHidden, "the keyboard goes to the page, and the source under it is out of reach")
    reader.togglePreview(); wait(nil) { !reader.isLoading && !code.isPreviewing }
    check(window.firstResponder === text && !code.scroll.isHidden, "and comes back to the source")

    // Sidebar
    let side = reader.split.splitViewItems[0]
    side.isCollapsed = true; reader.showChanged()
    check(!side.isCollapsed && reader.sidebar.tab == .changes, "⌘2 brings a hidden sidebar back"); reader.showFiles()

    // Text fields
    let edit = app.mainMenu!.item(withTitle: "Edit")!.submenu!
    check(["Undo", "Redo", "Cut", "Copy", "Paste"].allSatisfy { edit.item(withTitle: $0)?.keyEquivalent.isEmpty == false }, "text fields can be edited with the usual shortcuts")
    closeProject()

    // A file edited while its folder is still being copied
    write("early.txt", "as it was read\n"); for i in 0..<3000 { write("many/\(i / 100)/\(i).txt", "\(i)\n") }
    reader.openFolder(dir, thenFile: "early.txt"); wait(nil) { !reader.isLoading }; write("early.txt", "edited at once\n")
    wait("an edit made while a big folder is being opened is noticed") { reader.changes["early.txt"]?.kind == .modified && text.string.contains("edited at once") && text.string.contains("as it was read") }
    closeProject()
}
