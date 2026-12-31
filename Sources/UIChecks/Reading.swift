import AppKit
import ReaderCore
@testable import ReaderUI

/// Opening files, live edits, the change list, finding and searching.
func checkReading() {
    window.layoutIfNeeded()
    check(!code.message.convert(code.message.bounds, to: nil).intersects(reader.openButton.convert(reader.openButton.bounds, to: nil)), "open button does not cover its message")
    shot("0-empty")
    let source = (1...400).map { "export function step\($0)(name: string) { // step \($0)\n  return `hi ${name}` + \($0);\n}" }.joined(separator: "\n") + "\n"
    write("src/main.ts", source)
    write("src/deep/er/util.py", "def f(x):\n    \"\"\"doc\n    string\"\"\"\n    return x\n")
    write("README.md", "# Title\n\nSome `code`.\n")
    write("emoji.js", (1...60).map { "const a\($0) = '👩‍👩‍👧 日本語 नेपाली'\n" }.joined())
    write("crlf.txt", "a\r\nb\r\nc\r\n")
    write("empty.txt", "")
    write("min.js", "var a=" + String(repeating: "1+", count: 1_000_000) + "1;\n")
    write("नेपाली फाइल & 'x'.txt", "namaste\n")
    write("gone.txt", "bye\nbye\n")
    write("locked.txt", "x"); chmod(dir + "/locked.txt", 0)
    fm.createFile(atPath: dir + "/image.png", contents: Data([0x89, 0x50, 0, 1, 2, 3]))
    mkfifo(dir + "/pipe", 0o644)
    try! fm.createSymbolicLink(atPath: dir + "/loop", withDestinationPath: dir)
    try! fm.createSymbolicLink(atPath: dir + "/broken", withDestinationPath: dir + "/nope")

    reader.openFolder(dir)
    var indexed: [String] = []
    reader.workspace!.files { files, _ in indexed = files }
    wait("folder indexed") { !indexed.isEmpty }
    check(indexed.contains("src/deep/er/util.py") && !indexed.contains { $0.hasPrefix("loop/") }, "symlink loop not followed")
    spin(0.5)
    check(reader.changes.isEmpty, "no false changes on open")

    // Opening
    openAndWait("src/main.ts")
    check(text.rows.count == 1200 && text.string.hasPrefix("export function step1("), "file shown")
    check(!text.isEditable, "read only")
    check(text.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == Theme.color(.keyword), "keyword coloured")
    check((reader.sidebar.outline.item(atRow: reader.sidebar.outline.selectedRow) as? Node)?.rel == "src/main.ts", "file selected in tree")
    shot("1-file"); shot("1-file-dark", dark: true)

    // Line numbers must match text exactly, including fallback fonts and larger text
    func aligned() -> Bool {
        let lm = text.layoutManager!, s = text.string as NSString
        lm.ensureLayout(for: text.textContainer!)
        var at = 0
        for i in 0..<text.rows.count where at < s.length {
            let r = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: at), effectiveRange: nil)
            if abs(r.minY - CGFloat(i) * text.lineHeight) > 0.01 { print("row", i, r.minY, CGFloat(i) * text.lineHeight); return false }
            at = NSMaxRange(s.lineRange(for: NSRange(location: at, length: 0)))
        }
        return true
    }
    check(aligned(), "line numbers aligned")
    openAndWait("emoji.js"); check(aligned(), "aligned with emoji and other scripts"); shot("2-emoji")
    let originalSize = code.fontSize
    for _ in 0..<5 { reader.biggerText() }
    wait(nil) { !reader.isLoading }
    check(aligned() && code.fontSize == originalSize + 5, "aligned at bigger size")
    Settings.fontSize.value = originalSize
    wait(nil) { !reader.isLoading }

    // Unusual files
    openAndWait("crlf.txt"); check(text.rows.count == 3, "Windows line endings")
    openAndWait("empty.txt"); check(code.document.message == nil && text.rows.isEmpty, "empty file")
    openAndWait("image.png"); check(code.document.message?.contains("binary") == true, "binary file explained")
    openAndWait("pipe"); check(code.document.message?.contains("regular") == true, "pipe does not hang")
    openAndWait("loop"); check(code.document.message != nil, "link to a folder explained")
    openAndWait("broken"); check(code.document.message?.contains("can’t be found") == true, "broken link explained")
    openAndWait("locked.txt"); check(code.document.message?.contains("permission") == true, "unreadable file explained")
    openAndWait("नेपाली फाइल & 'x'.txt"); check(text.string.hasPrefix("namaste"), "unusual file name")
    let minified = Date(); openAndWait("min.js")
    text.layoutManager!.ensureLayout(for: text.textContainer!)
    print(String(format: "      minified 2 MB line: %.0f ms", Date().timeIntervalSince(minified) * 1000))
    check(text.string.contains("more characters") && Date().timeIntervalSince(minified) < 1.5, "minified file stays fast")

    // Live edits while reading
    openAndWait("src/main.ts")
    let clip = code.scroll.contentView
    text.layoutManager!.ensureLayout(for: text.textContainer!); text.sizeToFit()
    clip.scroll(to: NSPoint(x: 0, y: text.y(ofRow: 600))); code.scroll.reflectScrolledClipView(clip)
    let before = text.rows[text.rowRange(in: clip.bounds).lowerBound].line
    var lines = source.components(separatedBy: "\n")
    lines.insert(contentsOf: ["// added one", "// added two"], at: 0)
    lines[620] = "  return 'changed by agent';"
    lines.remove(at: 900)
    let edited = lines.joined(separator: "\n")
    let latency: Double = { write("src/main.ts", edited); return wait("live edit appears") { code.document.added == 3 } }()
    print(String(format: "      edit to screen: %.0f ms", latency))
    check(code.document.removed == 2, "added and removed lines counted")
    let after = text.rows[text.rowRange(in: clip.bounds).lowerBound].line
    check(abs(after - before) <= 2, "reading position kept (\(before) → \(after))")
    check(aligned(), "aligned with inline changes")
    check(reader.status.stringValue == "Modified  +3 −2", "status: \(reader.status.stringValue)")
    check(code.hunks.count == 3, "three change blocks")
    func landed(_ hunk: Int) -> Bool {
        let y = text.y(ofRow: code.hunks[hunk])
        return abs(y - clip.bounds.minY - clip.bounds.height / 4) < 2 || (clip.bounds.minY == 0 && y < clip.bounds.height / 4)
    }
    clip.scroll(to: .zero)
    reader.previousChange(); check(landed(0), "previous change from the top")
    reader.previousChange(); check(landed(2), "previous change wraps to the last")
    reader.nextChange(); check(landed(0), "next change wraps to the first")
    reader.nextChange(); check(landed(1), "next change")
    reader.nextChange(); check(landed(2), "next change again")
    reader.previousChange(); check(landed(1), "previous change")
    clip.scroll(to: NSPoint(x: 0, y: text.y(ofRow: 750))); reader.nextChange(); check(landed(2), "next change continues from where you scrolled")
    clip.scroll(to: NSPoint(x: 0, y: text.y(ofRow: 612))); code.scroll.reflectScrolledClipView(clip)
    write("brand/new.ts", "const fresh = 1\n")
    try! fm.removeItem(atPath: dir + "/gone.txt")
    wait("new and deleted files listed") { reader.changes["brand/new.ts"]?.kind == .added && reader.changes["gone.txt"]?.kind == .deleted }
    check(reader.sidebar.rootNode!.children!.contains { $0.name == "brand" } && !reader.sidebar.rootNode!.children!.contains { $0.name == "gone.txt" }, "tree updates itself")
    check((reader.sidebar.outline.item(atRow: reader.sidebar.outline.selectedRow) as? Node)?.rel == "src/main.ts" && reader.current == "src/main.ts", "open file stays selected when the tree updates")
    shot("3-changes"); shot("3-changes-dark", dark: true)
    reader.showChanged(); shot("4-change-list")
    check(!reader.sidebar.compare.isHidden, "comparison choice shown with the changes")
    reader.showFiles()
    reader.toggleChanges(); wait(nil) { !reader.isLoading }
    check(!text.rows.contains { $0.kind != .same } && text.string.hasPrefix("// added one"), "changes can be hidden")
    reader.toggleChanges(); wait(nil) { !reader.isLoading }

    openAndWait("gone.txt"); check(text.rows.map(\.kind) == [.removed, .removed], "deleted file still readable"); shot("5-deleted")
    reader.markRead(); wait("deleted file marked read") { reader.changes["gone.txt"] == nil }
    openAndWait("src/main.ts"); reader.markRead()
    wait("mark as read clears highlights") { reader.changes["src/main.ts"] == nil && !text.rows.contains { $0.kind != .same } }
    write("src/main.ts", edited + "// later\n")
    wait("only newer edits shown afterwards") { code.document.added == 1 && code.document.removed == 0 }
    write("src/main.ts", edited); wait("undone edit disappears") { reader.changes["src/main.ts"] == nil && !text.rows.contains { $0.kind != .same } }

    // Large file changed: "mark as read" must not treat it as deleted
    fm.createFile(atPath: dir + "/big.log", contents: Data(repeating: 65, count: 21_000_000))
    wait("large new file listed") { reader.changes["big.log"] != nil }
    openAndWait("big.log"); check(code.document.message?.contains("too large") == true, "too large explained")
    reader.markRead(); wait("large file marked read") { reader.changes["big.log"] == nil }

    // Fast clicking
    for i in 0..<200 { reader.open(["src/main.ts", "README.md", "emoji.js", "crlf.txt"][i % 4]) }
    reader.open("README.md"); wait(nil) { !reader.isLoading }; spin(0.2)
    check(text.string.hasPrefix("# Title"), "fast clicking ends on the right file")

    // Agent writing quickly
    for i in 0..<300 { write("README.md", "# Title \(i)\n"); if i % 50 == 0 { spin(0.02) } }
    wait("300 rapid writes settle on the last") { text.string.contains("# Title 299") }

    // Follow mode
    reader.toggleFollow(); spin(0.05)
    write("src/deep/er/util.py", "def f(x):\n    return x + 1\n")
    wait("follow opens the edited file") { reader.current == "src/deep/er/util.py" && !reader.isLoading }
    reader.toggleFollow()

    // Find by name, through the real key handling
    reader.showQuickOpen()
    wait("file finder lists files") { !reader.quickOpen.results.isEmpty }
    reader.quickOpen.field.stringValue = "maints"; reader.quickOpen.search()
    check(reader.quickOpen.results.first == "src/main.ts", "finder ranks best match first")
    check(isOneLine(reader.quickOpen.table, 0), "finder rows stay on one line")
    if let shots {
        spin(0.3)
        let v = reader.quickOpen.field.window!.contentView!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/7-finder.png"))
    }
    let editor = NSTextView()
    _ = reader.quickOpen.control(reader.quickOpen.field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:)))
    _ = reader.quickOpen.control(reader.quickOpen.field, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:)))
    _ = reader.quickOpen.control(reader.quickOpen.field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
    wait("return opens the match") { reader.current == "src/main.ts" && !reader.quickOpen.isVisible }

    // Search across all files
    let pane = reader.sidebar.search
    func search(_ q: String) { pane.field.stringValue = q; pane.search(); wait(nil) { !pane.isSearching } }
    reader.showSearch()
    check(!pane.isHidden && pane.window != nil, "search opens in the sidebar")
    search("step399(")
    check(pane.matches.count == 1 && pane.matches[0].path == "src/main.ts", "text found across files")
    pane.table.selectRowIndexes([1], byExtendingSelection: false)
    wait("result opens its file") { reader.current == "src/main.ts" && !reader.isLoading }
    let hit = text.selectedRange()
    check((text.string as NSString).substring(with: hit) == "step399(", "match selected in the code")
    check(text.rows[text.rowRange(in: clip.bounds).lowerBound].line <= pane.matches[0].line && text.rows[text.rowRange(in: clip.bounds).upperBound - 1].line >= pane.matches[0].line, "match is on screen")
    func isOneLine(_ t: NSTableView, _ row: Int) -> Bool {
        guard let v = t.view(atColumn: 0, row: row, makeIfNecessary: true), let l = v as? NSTextField ?? (v as? NSTableCellView)?.textField else { return false }
        return l.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: 120, height: 1000)).height <= t.rowHeight
    }
    check(isOneLine(pane.table, 0) && isOneLine(pane.table, 1), "long results stay on one line")
    shot("6-search"); shot("6-search-dark", dark: true)
    pane.table.deselectAll(nil)
    search("step39"); check(pane.summary.stringValue == "11 lines in 1 file.", "summary: \(pane.summary.stringValue)")
    search("no such text"); check(pane.summary.stringValue == "No matches.", "no matches explained")
    search("a"); check(pane.matches.isEmpty && pane.summary.stringValue.contains("2 characters"), "one letter is not searched")
    for q in ["st", "ste", "step", "step3", "step39", "step399("] { pane.field.stringValue = q; pane.search() }
    wait(nil) { !pane.isSearching }; spin(0.2)
    check(pane.matches.count == 1, "fast typing ends on the last query")
    text.setSelectedRange((text.string as NSString).range(of: "step12(")); reader.showSearch(); wait(nil) { !pane.isSearching }
    check(pane.field.stringValue == "step12(" && pane.matches.count == 1, "starts from the selected word")
    reader.showFiles()

    reader.markAllRead(); wait("mark all as read") { reader.changes.isEmpty }

    reader.workspace!.stop(wait: true)
    try? fm.removeItem(atPath: dir)
}
