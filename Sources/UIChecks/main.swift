import AppKit
import Network
import PDFKit
import ReaderCore
@testable import ReaderUI

// Drives the real window against real files.
// Usage: UIChecks [--reading | --large | --tools | --previews] [folder for screenshots]. Runs both parts by default.
let arguments = CommandLine.arguments.dropFirst()
let only = ["--reading", "--large", "--tools", "--previews"].first(where: arguments.contains)
let runReading = only == nil || only == "--reading", runLarge = only == nil || only == "--large", runTools = only == nil || only == "--tools", runPreviews = only == nil || only == "--previews"
let shots = arguments.first { !$0.hasPrefix("--") }
var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok    \(name)" : "FAIL  \(name)"); if !ok { failures += 1 } }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@discardableResult
func wait(_ name: String?, timeout: Double = 8, _ cond: () -> Bool) -> Double {
    let start = Date()
    while !cond(), Date().timeIntervalSince(start) < timeout { spin(0.005) }
    if let name { check(cond(), name) }
    return Date().timeIntervalSince(start) * 1000
}
let fm = FileManager.default
let dir = NSTemporaryDirectory() + "codelurk-ui-\(getpid())"
func write(_ p: String, _ s: String) {
    let full = dir + "/" + p
    try! fm.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! s.write(toFile: full, atomically: true, encoding: .utf8)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.mainMenu = AppDelegate.menu()
let reader = ReaderWindow()
let window = reader.window!
window.orderBack(nil)
let code = reader.code, text = code.textView

func shot(_ name: String, dark: Bool = false) {
    guard let shots else { return }
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    spin(0.3)
    let v = window.contentView!
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/" + name + ".png"))
}
func openAndWait(_ p: String) { reader.open(p); wait(nil) { !reader.isLoading } }

if runReading {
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
code.setFontSize(originalSize)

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

if runTools {
func git(_ a: String...) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false"] + a; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try! p.run(); p.waitUntilExit() }
let board = NSPasteboard(name: .init("codelurk-tests-\(getpid())"))
reader.pasteboard = board
func copied() -> String { board.string(forType: .string) ?? "" }
write("src/store.ts", (1...80).map { "// filler \($0)\n" }.joined() + "export class Store {\n  save(item: string) {\n    return format(item)\n  }\n}\n")
write("src/util.ts", "export function format(x: string) {\n  return x\n}\nexport const twice = (x: string) => x + x\n")
write("src/a.ts", "function same() {}\n"); write("src/b.ts", "function same() {}\n"); write("src/c.ts", "same()\nformat('a')\nreformat()\n")
write("util.py", "def format(x):\n    return x\n")
write("notes.txt", "plain\n")
git("init", "-q"); git("add", "."); git("commit", "-q", "-m", "one")
let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 1500, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
for x in 0..<3000 { for y in stride(from: 0, to: 1500, by: 3) { png.setColor(.systemTeal, atX: x, y: y) } }
try! png.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/pic.png"))
write("fake.png", "not an image\n")
reader.openFolder(dir)
var listed = false; reader.workspace!.files { _, _ in listed = true }; wait(nil) { listed }; spin(0.4)

// Images
openAndWait("pic.png")
check(code.document.image != nil && !code.imageView.isHidden && code.document.message?.hasPrefix("3000 × 1500") == true && max(code.document.image!.size.width, code.document.image!.size.height) <= 2000, "image shown, decoded at screen size")
window.layoutIfNeeded()
check(window.frame.width <= 1200 && !code.imageView.frame.intersects(code.message.frame), "image fits the window")
shot("8-image")
openAndWait("fake.png"); check(code.document.image == nil && text.string.hasPrefix("not an image") && code.imageView.isHidden, "text named like an image")

// Go to definition, by real ⌘-click
func click(_ needle: String, _ flags: NSEvent.ModifierFlags) {
    let r = (text.string as NSString).range(of: needle)
    let g = text.layoutManager!.boundingRect(forGlyphRange: text.layoutManager!.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: text.textContainer!)
    text.scrollRangeToVisible(r)
    let p = text.convert(NSPoint(x: g.minX + text.textContainerOrigin.x + 10, y: g.midY + text.textContainerOrigin.y), to: nil)
    text.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
}
openAndWait("src/store.ts")
code.scroll.contentView.scroll(to: NSPoint(x: 0, y: text.y(ofRow: 60)))
click("format(item)", .command)
wait("⌘-click opens the definition, in the same language") { reader.current == "src/util.ts" && !reader.isLoading }
check((text.string as NSString).substring(with: text.selectedRange()) == "format", "definition selected")
reader.goBack(); wait(nil) { !reader.isLoading }
check(reader.current == "src/store.ts" && code.topLine > 0, "back returns to the same place (line \(code.topLine + 1))")
reader.goForward(); wait("forward") { reader.current == "src/util.ts" && !reader.isLoading }
openAndWait("src/c.ts")
let pane = reader.sidebar.search
click("same()", .command); wait("several definitions are listed") { pane.matches.map(\.path) == ["src/a.ts", "src/b.ts"] }
check(pane.summary.stringValue.contains("2 definitions"), "list explained")
shot("9-definitions")
click("format('a')", [.command, .shift]); wait("⇧⌘-click finds uses, whole words only") { !pane.isSearching && pane.matches.map(\.path) == ["src/c.ts", "src/store.ts", "src/util.ts", "util.py"] }
reader.goToDefinition(of: "nothingLikeThis"); wait("missing definition explained") { reader.status.stringValue.contains("No definition of") }
let backCount = 5; for _ in 0..<(backCount * 10) { reader.goBack() }; wait(nil) { !reader.isLoading }
check(!reader.validateMenuItem(NSMenuItem(title: "", action: #selector(ReaderWindow.goBack), keyEquivalent: "")), "back stops at the start")

// Symbols and lines
openAndWait("src/store.ts"); reader.showSymbols()
check(reader.quickOpen.results == ["Store", "save"], "symbols listed")
reader.quickOpen.field.stringValue = "sav"; reader.quickOpen.search(); reader.quickOpen.openSelected()
wait("symbol opens its line") { !reader.isLoading && code.selectedLines()?.first == 82 }
reader.showGoToLine(); reader.quickOpen.field.stringValue = "3"; reader.quickOpen.openSelected()
wait("go to line") { !reader.isLoading && code.selectedLines()?.first == 3 }
reader.showGoToLine(); reader.quickOpen.field.stringValue = "99999"; reader.quickOpen.openSelected()
wait("line past the end goes to the last") { !reader.isLoading && code.selectedLines()?.first == 85 }
reader.showQuickOpen(); wait("finder still lists files afterwards") { reader.quickOpen.results.contains("src/util.ts") }; reader.quickOpen.close()

// Comments for an agent
text.setSelectedRange((text.string as NSString).range(of: "  save(item: string) {\n    return format(item)\n"))
let sel = code.selectedLines()!
check(sel.first == 82 && sel.last == 83 && !sel.removed, "selected lines numbered")
reader.writeNote(); _ = reader.note!.view; reader.note!.field.stringValue = "Handle empty items"
if let shots { spin(0.4); let v = reader.note!.view, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/10-note.png")) }
reader.note!.copyNote()
check(copied() == "src/store.ts:82-83\n```\n  save(item: string) {\n    return format(item)\n```\nHandle empty items\n", "comment copied with file and lines")
for c in ["one", "two"] { reader.writeNote(); _ = reader.note!.view; reader.note!.field.stringValue = c; reader.note!.addNote() }
check(reader.review.count == 2, "comments collected"); reader.copyReview()
check(copied().hasPrefix("Please address these 2 review comments") && copied().contains("two") && reader.review.isEmpty, "review copied together")
reader.copyPath(); check(copied() == "src/store.ts", "path copied")

// Since last commit
write("src/util.ts", "export function format(x: string) {\n  return x.trim()\n}\nexport const twice = (x: string) => x + x\n")
wait("edit unread") { reader.changes["src/util.ts"] != nil }
reader.markAllRead(); wait("read") { reader.changes.isEmpty }
reader.toggleCompare(); wait("changes since last commit listed") { reader.changes.mapValues(\.kind) == ["src/util.ts": .modified, "pic.png": .added, "fake.png": .added] }
openAndWait("src/util.ts")
check(code.document.added == 1 && code.document.removed == 1 && reader.status.stringValue.contains("since last commit") && reader.markButton.isHidden, "compared with the commit: \(reader.status.stringValue)")
shot("11-git"); shot("11-git-dark", dark: true)
let removedRow = text.rows.firstIndex { $0.kind == .removed }!
let removedText = (text.string as NSString).range(of: "  return x\n"); text.setSelectedRange(NSRange(location: removedText.location, length: 5))
check(removedRow == 1 && code.selectedLines()?.removed == true, "comment on a deleted line says so")
write("src/util.ts", "export function format(x: string) {\n  return x.trim()\n}\n// more\n")
wait("live edits update the comparison") { code.document.added == 2 && code.document.removed == 2 }
git("add", "."); git("commit", "-q", "-m", "two")
wait("a commit clears the list by itself") { reader.changes.isEmpty && !text.rows.contains { $0.kind != .same } }
check(reader.sidebar.empty.stringValue.contains("since the last commit"), "empty list explained")
reader.toggleCompare(); check(!reader.sinceCommit && reader.changes.keys.sorted() == ["src/util.ts"], "switching back keeps unread changes")
let plain = dir + "-plain"
try! fm.createDirectory(atPath: plain, withIntermediateDirectories: true); fm.createFile(atPath: plain + "/x.txt", contents: Data("x\n".utf8))
reader.openFolder(plain)
check(!reader.sinceCommit && !reader.validateMenuItem(NSMenuItem(title: "", action: #selector(ReaderWindow.goBack), keyEquivalent: "")), "new folder starts fresh")
reader.toggleCompare(); wait("folder without git explained") { !reader.isCheckingGit && reader.sidebar.empty.stringValue.contains("isn’t in a git repository") }

// Tabs
reader.openFolder(dir); listed = false; reader.workspace!.files { _, _ in listed = true }; wait(nil) { listed }; spin(0.4)
openAndWait("src/a.ts"); openAndWait("src/b.ts")
check(reader.tabs.map(\.path) == ["src/b.ts"], "looking around reuses one tab")
reader.keepTab(); openAndWait("src/store.ts"); reader.keep("src/store.ts"); openAndWait("util.py")
check(reader.tabs.map(\.path) == ["src/b.ts", "src/store.ts", "util.py"] && reader.tabs.map(\.kept) == [true, true, false], "kept tabs stay")
openAndWait("src/store.ts"); code.scroll.contentView.scroll(to: NSPoint(x: 0, y: text.y(ofRow: 40))); let placeBefore = code.topLine
reader.nextTab(); wait(nil) { !reader.isLoading }; check(reader.current == "util.py", "next tab")
reader.nextTab(); wait(nil) { !reader.isLoading }; check(reader.current == "src/b.ts", "next tab wraps around")
reader.previousTab(); reader.previousTab(); wait(nil) { !reader.isLoading }
check(reader.current == "src/store.ts" && placeBefore > 0 && code.topLine == placeBefore, "tab returns to the same line")
write("lib/util.py", "x = 1\n"); write("src/b.ts", "function same() { return 1 }\n"); wait(nil) { reader.changes["lib/util.py"] != nil && reader.changes["src/b.ts"] != nil }
reader.keep("util.py"); openAndWait("lib/util.py")
check(reader.tabBar.titles == ["b.ts", "store.ts", "./util.py", "lib/util.py"], "same names told apart \(reader.tabBar.titles)")
shot("12-tabs"); shot("12-tabs-dark", dark: true)
reader.close("src/store.ts"); check(reader.current == "lib/util.py" && reader.tabs.count == 3, "closing another tab stays here")
reader.closeTab(); wait(nil) { !reader.isLoading }; check(reader.current == "util.py", "closing a tab shows its neighbour")
reader.closeTab(); reader.closeTab(); wait(nil) { !reader.isLoading }
check(reader.current == nil && reader.tabs.isEmpty && text.string.isEmpty && reader.tabBar.isHidden, "closing the last tab")
for i in 0..<60 { write("many/f\(i).txt", "\(i)\n") }
for i in 0..<60 { reader.open("many/f\(i).txt"); reader.keep("many/f\(i).txt") }; wait(nil) { !reader.isLoading }
window.layoutIfNeeded(); check(window.frame.width <= 1200 && text.string == "59", "60 tabs do not stretch the window")
while !reader.tabs.isEmpty { reader.closeTab() }

// Side by side
if reader.sideBySide { reader.toggleSideBySide() }
let longFile = (1...300).map { "line \($0)" }
write("long.txt", longFile.joined(separator: "\n") + "\n"); wait(nil) { reader.changes["long.txt"] != nil }; reader.markAllRead(); wait(nil) { reader.changes.isEmpty }
var longEdit = longFile; longEdit.removeSubrange(100..<110); longEdit.insert(contentsOf: ["new a", "new b", "new c"], at: 50); longEdit[200] = "changed"
write("long.txt", longEdit.joined(separator: "\n") + "\n"); wait(nil) { reader.changes["long.txt"] != nil }
openAndWait("long.txt"); let inlineRows = text.rows.count
reader.toggleSideBySide(); wait(nil) { !reader.isLoading }; window.layoutIfNeeded()
let left = reader.oldCode!, leftText = left.textView
check(!left.isHidden && leftText.rows.count == text.rows.count && text.rows.count < inlineRows, "both sides have the same number of rows")
let leftLines = leftText.string.components(separatedBy: "\n"), rightLines = text.string.components(separatedBy: "\n")
check(zip(leftText.rows, zip(leftLines, rightLines)).allSatisfy { $0.kind != .same || $1.0 == $1.1 }, "unchanged lines sit level")
check(leftLines.contains("line 105") && !rightLines.contains("line 105") && rightLines.contains("new b") && !leftLines.contains("new b"), "old on the left, new on the right")
check(abs(left.frame.width - code.frame.width) < 2 && left.frame.maxX <= code.frame.minX, "equal halves")
func level() -> Bool { abs(left.scroll.contentView.bounds.minY - code.scroll.contentView.bounds.minY) < 1 }
code.scroll.contentView.scroll(to: NSPoint(x: 0, y: 2000)); check(level() && left.scroll.contentView.bounds.minY > 1900, "left follows right")
left.scroll.contentView.scroll(to: NSPoint(x: 0, y: 700)); check(level() && code.scroll.contentView.bounds.minY == 700, "right follows left")
reader.nextChange(); check(level() && code.hunks.count == 3, "jumping between changes moves both")
shot("14-side"); shot("14-side-dark", dark: true)
longEdit[0] = "live"; write("long.txt", longEdit.joined(separator: "\n") + "\n")
wait("live edit side by side") { code.hunks.count == 4 && leftText.rows.count == text.rows.count && level() }
reader.biggerText(); wait(nil) { !reader.isLoading }; check(leftText.lineHeight == text.lineHeight, "text size changes on both sides"); reader.smallerText(); wait(nil) { !reader.isLoading }
openAndWait("util.py"); check(left.isHidden && code.frame.minX == 0, "unchanged file uses the full width")
openAndWait("long.txt"); check(!left.isHidden, "and splits again")
reader.closeTab(); wait(nil) { !reader.isLoading }; while !reader.tabs.isEmpty { reader.closeTab() }
check(left.isHidden, "closing the file closes both sides")
openAndWait("long.txt"); reader.toggleSideBySide(); wait(nil) { !reader.isLoading }
check(left.isHidden && text.rows.count == inlineRows + 1, "back to inline")
reader.markAllRead(); wait(nil) { reader.changes.isEmpty && !reader.isLoading }

// Markdown
write("docs/guide.md", "---\ntitle: x\n---\n# Guide\n\nSome **bold**, *slanted*, `code` and ~~old~~ text.\nSame paragraph.\n\n- one\n- two\n  - inner\n\n1. first\n2. second\n\n> quoted\n\n```ts\nconst a = 1 // note\n```\n\n| Name | Size |\n| --- | --- |\n| a | 1 |\n| b |  |\n\n---\n\n[web](https://example.com) [file](../src/a.ts) [bad](file:///etc/passwd) [out](../../../etc/hosts)\n\n![logo](https://example.com/x.png)\n\n<b>html</b>\n")
wait(nil) { reader.changes["docs/guide.md"] != nil }
openAndWait("docs/guide.md"); check(!code.isPreviewing && !reader.formatButton.isHidden, "changed Markdown opens as source, to show the changes")
reader.markAllRead(); wait(nil) { reader.changes.isEmpty && !reader.isLoading }
reader.open("docs/guide.md"); wait("read Markdown opens formatted") { !reader.isLoading && code.isPreviewing }
let page = code.activeText.string
check(page.hasPrefix("Guide\n") && page.contains("bold") && !page.contains("**") && !page.contains("title: x") && !page.contains("```"), "Markdown marks are gone")
check(page.contains("•\tone\n") && page.contains("•\tinner\n") && page.contains("1.\tfirst\n2.\tsecond\n"), "lists")
check(page.contains("const a = 1 // note\n") && page.contains("Name\nSize\na\n1\n"), "code and tables")
check(page.contains("[Image: logo]"), "pictures are named, not downloaded")
let storage = code.activeText.textStorage!
check(storage.attribute(.foregroundColor, at: (page as NSString).range(of: "const a").location, effectiveRange: nil) as? NSColor == Theme.color(.keyword), "code blocks are coloured")
window.layoutIfNeeded()
check(abs(code.activeText.frame.width - code.activeText.enclosingScrollView!.contentSize.width) < 1, "formatted page fits the window")
shot("13-markdown"); shot("13-markdown-dark", dark: true)
var opened: [URL] = []; reader.openExternally = { opened.append($0) }
func followLink(_ word: String) { let i = (page as NSString).range(of: word).location; _ = code.formattedView!.textView(code.activeText, clickedOnLink: storage.attribute(.link, at: i, effectiveRange: nil)!, at: i) }
followLink("web"); followLink("bad"); followLink("out")
check(opened.map(\.absoluteString) == ["https://example.com"] && reader.current == "docs/guide.md", "only web links leave the app")
followLink("file"); wait("link opens a file here") { reader.current == "src/a.ts" && !reader.isLoading && !code.isPreviewing }
openAndWait("docs/guide.md"); reader.writeNote(); check(reader.status.stringValue.contains("Show Source"), "commenting explains itself")
reader.togglePreview(); wait("switch to source") { !reader.isLoading && !code.isPreviewing }
reader.togglePreview(); wait(nil) { !reader.isLoading }; reader.showGoToLine(); reader.quickOpen.field.stringValue = "4"; reader.quickOpen.openSelected()
wait("go to line shows the source") { !reader.isLoading && !code.isPreviewing && code.selectedLines()?.first == 4 }
for bad in ["", "#", "|a|\n|-", "```\n", "- \n  - ", "\0", "---\n", "---\n---\n", "[x](", String(repeating: "> ", count: 300) + "x", String(repeating: "- a\n", count: 3000)] { _ = Markdown.render(bad, size: 14) }
check(true, "broken Markdown does not crash")

// Find works while the sidebar has the keyboard
openAndWait("src/a.ts"); window.makeFirstResponder(reader.sidebar.outline)
let findItem = app.mainMenu!.items.flatMap { $0.submenu!.items }.first { $0.title == "Find in File…" }!
reader.findInFile(findItem); spin(0.1)
check(code.scroll.isFindBarVisible, "⌘F works from the sidebar")
code.scroll.isFindBarVisible = false

// Reopening the same folder
let delegate = AppDelegate()
delegate.open(URL(fileURLWithPath: dir)); listed = false; delegate.reader.workspace!.files { _, _ in listed = true }; wait(nil) { listed }; spin(0.4)
let first = delegate.reader.workspace!
write("src/a.ts", "function same() { return 2 }\n"); wait(nil) { delegate.reader.changes["src/a.ts"] != nil }
delegate.open(URL(fileURLWithPath: dir)); delegate.open(URL(fileURLWithPath: dir + "/src/a.ts"))
check(delegate.reader.workspace === first && delegate.reader.changes["src/a.ts"] != nil && delegate.reader.current == "src/a.ts", "reopening a folder keeps unread changes")
delegate.reader.workspace!.stop(wait: true); delegate.reader.window!.orderOut(nil)

// Terminal command
let fakeApp = dir + "/My Apps/CodeLurk.app"
try! fm.createDirectory(atPath: fakeApp + "/Contents/Resources", withIntermediateDirectories: true)
try! fm.copyItem(atPath: fm.currentDirectoryPath + "/scripts/lurk", toPath: fakeApp + "/Contents/Resources/lurk")
try! fm.createSymbolicLink(atPath: dir + "/lurk-link", withDestinationPath: fakeApp + "/Contents/Resources/lurk")
func lurk(_ a: [String]) -> (String, Int32) {
    let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: dir + "/lurk-link"); p.arguments = a; p.currentDirectoryURL = URL(fileURLWithPath: dir + "/src")
    p.environment = ["LURK_DRY_RUN": "1", "PATH": "/usr/bin:/bin"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; try! p.run()
    let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return (String(decoding: d, as: UTF8.self).trimmingCharacters(in: .newlines).replacingOccurrences(of: "/private", with: ""), p.terminationStatus)
}
let bare = dir.replacingOccurrences(of: "/private", with: ""), appPath = bare + "/My Apps/CodeLurk.app|" + bare
check(lurk([]) == (appPath + "/src", 0) && lurk(["a.ts"]) == (appPath + "/src/a.ts", 0) && lurk([".."]) == (appPath, 0), "lurk opens folders and files \(lurk([]))")
check(lurk(["missing"]).1 == 1, "lurk explains a missing path")

// Every shortcut must be unique
var keys: [String: String] = [:], clash: [String] = []
for top in app.mainMenu!.items { for i in top.submenu!.items where !i.keyEquivalent.isEmpty {
    let k = "\(i.keyEquivalentModifierMask.rawValue)-\(i.keyEquivalent)"
    if let other = keys[k] { clash.append("\(other) / \(i.title)") }; keys[k] = i.title
} }
check(clash.isEmpty, "no shortcut is used twice \(clash)")
reader.workspace!.stop(wait: true); board.releaseGlobally()
try? fm.removeItem(atPath: dir); try? fm.removeItem(atPath: plain)
}

if runLarge {
// Large folder
let big = dir + "-big"
for d in 0..<100 {
    try! fm.createDirectory(atPath: big + "/pkg\(d)", withIntermediateDirectories: true)
    for f in 0..<200 { fm.createFile(atPath: big + "/pkg\(d)/file\(f).ts", contents: Data("export const v\(f) = \(d)\n".utf8)) }
}
spin(1)
let t0 = Date(); reader.openFolder(big, thenFile: "pkg1/file1.ts")
print(String(format: "      20,000 files: window ready %.0f ms", Date().timeIntervalSince(t0) * 1000))
let shown = wait("file opens during indexing") { !reader.isLoading && !text.rows.isEmpty }
var bigIndexed = false
reader.workspace!.files { files, _ in bigIndexed = files.count == 20_000 }
let took = wait("all 20,000 files indexed", timeout: 60) { bigIndexed }
print(String(format: "      20,000 files: first file %.0f ms, index %.0f ms", shown, took))
let bigPane = reader.sidebar.search
reader.showSearch()
bigPane.field.stringValue = "v199 = 99"; bigPane.search()
let searchTime = wait("search 20,000 files") { !bigPane.isSearching }
print(String(format: "      search 20,000 files: %.0f ms", searchTime))
check(bigPane.matches.map(\.path) == ["pkg99/file199.ts"], "one exact match in 20,000 files")
bigPane.field.stringValue = "export"; bigPane.search(); wait(nil) { !bigPane.isSearching }
check(bigPane.matches.count == FileSearch.maxMatches && bigPane.summary.stringValue.hasPrefix("First 5,000"), "limit explained: \(bigPane.summary.stringValue)")
reader.showFiles()
let burst = Date()
for f in 0..<200 { try! "changed\n".write(toFile: big + "/pkg5/file\(f).ts", atomically: true, encoding: .utf8) }
wait("200 files edited at once") { reader.changes.count == 200 }
let burstTime = Date().timeIntervalSince(burst) * 1000
print(String(format: "      200 edits listed: %.0f ms", burstTime))
check(burstTime < 1500, "many edits at once stay fast")

// Switching folders and losing one
write("README.md", "# Small\n")
reader.openFolder(dir); reader.openFolder(big); reader.openFolder(dir); spin(1)
check(bigPane.matches.isEmpty && bigPane.field.stringValue.isEmpty, "search cleared for a new folder")
check(reader.changes.isEmpty && reader.window!.title.hasPrefix("codelurk-ui"), "switching folders leaves nothing behind")
openAndWait("README.md")
try! fm.removeItem(atPath: dir)
wait("folder deleted while open is handled") { reader.sidebar.rootNode!.children!.isEmpty && reader.changes["README.md"]?.kind == .deleted }
reader.workspace!.stop(wait: true)
try? fm.removeItem(atPath: big)
}
if runPreviews {
// Servers on this Mac that count connections, to prove that previews make none. Each route has its own, so a leak names itself.
var hits: [String: Int] = [:], servers: [NWListener] = []
func trap(_ name: String) -> UInt16 {
    var port: UInt16 = 0
    let s = try! NWListener(using: .tcp)
    s.newConnectionHandler = { c in hits[name, default: 0] += 1; c.cancel() }
    s.stateUpdateHandler = { if case .ready = $0 { port = s.port!.rawValue } }
    s.start(queue: .main)
    servers.append(s)
    while port == 0 { spin(0.01) }
    return port
}
func at(_ name: String) -> String { "http://127.0.0.1:\(trap(name))/x" }
let probe = NWConnection(host: "127.0.0.1", port: .init(rawValue: trap("probe"))!, using: .tcp); probe.start(queue: .main)
wait("test server counts connections") { hits["probe"] != nil }
probe.cancel(); hits = [:]
WebPreview.nowhere = .init(rawValue: trap("proxy"))!

let outside = dir + "-outside.js"
try! "window.escaped = 1".write(toFile: outside, atomically: true, encoding: .utf8)
write("site/style.css", "h1 { color: rgb(1, 2, 3) }")
write("site/app.js", "document.getElementById('js').textContent = 'script ran'")
write("site/dot.svg", "<svg xmlns='http://www.w3.org/2000/svg' width='40' height='20'><rect width='40' height='20' fill='red'/></svg>")
write("site/.env", "SECRET=1")
write("site/next.html", "<p>next</p>")
write("site/a b#c.html", "<p id=x>odd name</p>")
try! fm.createSymbolicLink(atPath: dir + "/site/link.js", withDestinationPath: outside)
write("site/index.html", """
<!doctype html><meta charset=utf-8><link rel=stylesheet href=style.css><link rel=stylesheet href="\(at("x"))">
<h1>Hello é</h1><p id=js>no script</p><img id=dot src=dot.svg><img src="\(at("x"))"><a id=next href=next.html>next</a> <a id=web href="\(at("click"))">web</a> <a id=here href="#spot" onclick="log.here = 1">here</a>
<iframe src="\(at("frame"))"></iframe><script src=app.js></script><script src=link.js></script><script src="\(at("x"))"></script>
<form id=f action="\(at("form"))" method=post><input name=a></form>
<script>
window.log = {}
fetch('\(at("fetch"))').then(() => log.net = 'reached', () => log.net = 'blocked')
fetch('.env').then(r => r.text()).then(t => log.env = t, () => log.env = 'blocked')
fetch('../../../../../../etc/hosts').then(r => r.text()).then(t => log.up = t, () => log.up = 'blocked')
fetch('file:///etc/hosts').then(r => r.text()).then(t => log.file = t, () => log.file = 'blocked')
try { new WebSocket('\(at("websocket").replacingOccurrences(of: "http", with: "ws"))') } catch (e) {}
try { navigator.sendBeacon('\(at("beacon"))', 'x') } catch (e) {}
try { new EventSource('\(at("events"))') } catch (e) {}
log.rtc = typeof RTCPeerConnection
document.getElementById('web').click()
document.getElementById('web').dispatchEvent(new MouseEvent('click', {bubbles: true}))
const loose = document.createElement('a'); loose.href = '\(at("loose link"))'; loose.click()
document.getElementById('here').click()
document.getElementById('f').submit()
setTimeout(() => { location.href = '\(at("redirect"))' }, 50)
window.open('\(at("popup"))')
</script>
""")
write("data.csv", "name,qty,note\nPen,10,\"red, blue\"\nInk,9,\"say \"\"hi\"\"\"\nCap,,\"two\nlines\"\n")
write("data.tsv", "a\tb\n1,5\t2\n")
write("icon.svg", "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 10 10'><script>fetch('\(at("svg"))')</script><image href='\(at("svg"))'/><circle cx='5' cy='5' r='4' fill='green'/></svg>")
write("empty.html", ""); write("empty.csv", ""); write("fake.pdf", "not a pdf"); write("broken.svg", "<svg")
write("doc.md", "# Doc\n\n![dot](site/dot.svg)\n\n![out](../../x.png)\n\n![remote](\(at("md")))\n")
let sheet = NSMutableData(); var box = CGRect(x: 0, y: 0, width: 300, height: 200)
let pen = CGContext(consumer: CGDataConsumer(data: sheet)!, mediaBox: &box, nil)!
for _ in 0..<3 { pen.beginPDFPage(nil); pen.fill([CGRect(x: 20, y: 20, width: 50, height: 50)]); pen.endPDFPage() }; pen.closePDF()
sheet.write(toFile: dir + "/paper.pdf", atomically: true)
var wide = "id,value\n"; for i in 0..<60_000 { wide += "\(i),item \(i % 977)\n" }; write("wide.csv", wide)
reader.openFolder(dir)
var listed = false; reader.workspace!.files { _, _ in listed = true }; wait(nil) { listed }; spin(0.4)
var opened: [URL] = []; reader.openExternally = { opened.append($0) }

// HTML
var web: WebPreview? { code.otherPreview as? WebPreview }
func js(_ s: String) -> String {
    var out: String?
    web?.webView?.evaluateJavaScript("String(" + s + ")") { v, e in out = (v as? String) ?? "error: \(e?.localizedDescription ?? "")" }
    wait(nil, timeout: 3) { out != nil }
    return out ?? "nothing"
}
openAndWait("site/index.html")
check(web == nil && !reader.formatButton.isHidden && reader.formatButton.title == "Show Preview", "HTML opens as source, with a preview button")
reader.togglePreview()
let pageTime = wait("HTML preview loads") { web?.webView?.isLoading == false && web?.webView?.url != nil && js("document.getElementById('js')?.textContent") == "script ran" }
print(String(format: "      HTML preview: %.0f ms", pageTime))
check(js("getComputedStyle(document.querySelector('h1')).color") == "rgb(1, 2, 3)", "style sheet from the folder is used")
check(js("document.getElementById('dot').naturalWidth") == "40", "picture from the folder is shown")
check(js("document.querySelector('h1').textContent") == "Hello é", "accents are right")
wait("page finished trying the network") { js("log.net && log.env && log.up && log.file") != "undefined" }
spin(1.5)
check(js("log.net") == "blocked", "page can't fetch from the network")
check(js("log.env") == "blocked", "page can't read .env")
check(js("log.up") == "blocked", "page can't read above the folder: \(js("log.up").prefix(40))")
check(js("log.file") == "blocked", "page can't read other files on the Mac")
check(js("window.escaped") == "undefined", "page can't follow a link file out of the folder")
check(js("log.rtc") == "undefined", "peer connections are off")
check(hits.isEmpty, "nothing reached the network \(hits)")
check(js("log.here") == "1", "links within the page still work for scripts")
check(opened.isEmpty && reader.current == "site/index.html", "a script can't open the browser or another file")
check(js("document.querySelector('h1').textContent") == "Hello é", "page stays in place")
shot("16-html")
write("site/style.css", "h1 { color: rgb(9, 8, 7) }")
wait("editing the style sheet updates the page") { js("getComputedStyle(document.querySelector('h1')).color") == "rgb(9, 8, 7)" }
func realClick(_ id: String) {
    let p = js("(() => { const r = document.getElementById('\(id)').getBoundingClientRect(); return (r.x + r.width / 2) + ' ' + (r.y + r.height / 2) })()").split(separator: " ").compactMap { Double($0) }
    guard p.count == 2, let v = web?.webView else { return }
    let spot = v.convert(NSPoint(x: p[0], y: v.isFlipped ? p[1] : v.bounds.height - p[1]), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let e = NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
        if type == .leftMouseDown { v.mouseDown(with: e) } else { v.mouseUp(with: e) }
        spin(0.05)
    }
}
write("site/index.html", "<p style='margin-top:40px'><a id=web href='https://example.invalid/page'>web link</a></p><p><a id=next href=next.html>next</a></p>")
wait("editing the page updates the preview") { js("document.querySelector('h1') === null && document.getElementById('web') !== null") == "true" }
realClick("web"); wait("a real click on a web link opens the browser") { opened.map(\.absoluteString) == ["https://example.invalid/page"] }
spin(0.5); check(hits.keys.allSatisfy { $0 == "proxy" }, "early connection for a clicked link ends at the missing proxy \(hits)"); hits = [:]
realClick("next"); wait("a real click on a file link opens that file here") { reader.current == "site/next.html" }
openAndWait("site/index.html"); if !code.isPreviewing { reader.togglePreview(); wait(nil) { !reader.isLoading } }
reader.togglePreview(); wait("back to HTML source") { !reader.isLoading && code.otherPreview == nil && text.string.contains("web link") }
openAndWait("site/a b#c.html"); reader.togglePreview()
wait("file name with spaces and # previews") { js("document.getElementById('x')?.textContent") == "odd name" }
openAndWait("empty.html"); reader.togglePreview(); wait(nil) { !reader.isLoading }; check(true, "empty HTML does not crash")

// SVG
openAndWait("icon.svg")
wait("SVG opens as a picture") { js("document.images[0]?.naturalWidth > 0") == "true" }
shot("17-svg")
openAndWait("broken.svg"); spin(0.3); check(web != nil, "broken SVG does not crash")
check(hits.isEmpty, "SVG contacts nothing \(hits)")

// PDF
openAndWait("paper.pdf")
check((code.otherPreview as? PDFView)?.document?.pageCount == 3 && reader.formatButton.isHidden, "PDF opens with its pages")
let pdf = code.otherPreview as! PDFView
spin(0.3)
check(pdf.currentPage.map { pdf.document!.index(for: $0) } == 0 && pdf.convert(pdf.document!.page(at: 0)!.bounds(for: pdf.displayBox), from: pdf.document!.page(at: 0)!).maxY <= pdf.bounds.maxY + 1, "PDF starts at the top of page one")
// PDF pages are drawn by the graphics chip, so they are only visible in a capture of the real window.
if let shots {
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let image = unsafeBitCast(f, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue() {
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/18-pdf.png"))
    }
}
openAndWait("fake.pdf"); check(code.otherPreview == nil && text.string == "not a pdf", "a file that only claims to be a PDF opens as text")

// Tables
openAndWait("data.csv")
let grid = code.otherPreview as! TablePreview
check(grid.table.tableColumns.map(\.title) == ["name", "qty", "note"] && grid.table.numberOfRows == 3, "CSV opens as a table")
check(grid.cell(0, 2) == "red, blue" && grid.cell(1, 2) == "say \"hi\"" && grid.cell(2, 2) == "two\nlines", "quoted cells are read correctly")
check(grid.note.stringValue == "3 rows, 3 columns", "table size shown: \(grid.note.stringValue)")
grid.table.sortDescriptors = [NSSortDescriptor(key: "1", ascending: true)]
check((0..<3).map { grid.cell($0, 0) } == ["Ink", "Pen", "Cap"], "numbers sort as numbers")
grid.board = NSPasteboard(name: .init("codelurk-tests-\(getpid())"))
grid.table.selectRowIndexes([0], byExtendingSelection: false); grid.copyRows()
check(grid.board.string(forType: .string) == "Ink\t9\tsay \"hi\"", "rows can be copied"); grid.board.releaseGlobally()
shot("19-table"); shot("19-table-dark", dark: true)
openAndWait("data.tsv"); check((code.otherPreview as? TablePreview)?.cell(0, 0) == "1,5", "TSV uses tabs")
openAndWait("empty.csv"); check(true, "empty CSV does not crash")
let wideStart = Date(); openAndWait("wide.csv")
let wideTime = Date().timeIntervalSince(wideStart) * 1000
print(String(format: "      60,000-row CSV: %.0f ms", wideTime))
check((code.otherPreview as? TablePreview)?.table.numberOfRows == 60_000, "large CSV opens whole")
write("data.csv", "name,qty\nNew,1\n"); wait(nil) { reader.changes["data.csv"] != nil }
openAndWait("data.csv"); check(code.otherPreview == nil && code.document.added > 0, "changed CSV opens as source, to show the changes")

// Pictures in Markdown
openAndWait("doc.md")
var pictures = 0
code.activeText.textStorage!.enumerateAttribute(.attachment, in: NSRange(location: 0, length: code.activeText.textStorage!.length)) { v, _, _ in if v is NSTextAttachment { pictures += 1 } }
check(pictures == 1 && code.activeText.string.contains("remote"), "Markdown shows pictures from the folder and only names the others")
shot("20-markdown-picture")
spin(0.5); check(hits.isEmpty, "no preview made a connection \(hits)")
openAndWait("site/app.js"); check(code.otherPreview == nil && !code.isPreviewing, "preview is removed for plain code")
servers.forEach { $0.cancel() }
reader.workspace!.stop(wait: true)
try? fm.removeItem(atPath: outside); try? fm.removeItem(atPath: dir)
}
let sessions = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("CodeLurk/sessions").path
wait("temporary copies cleaned up") { !((try? fm.contentsOfDirectory(atPath: sessions)) ?? []).contains { $0.hasPrefix("\(getpid())-") } }

print(failures == 0 ? "\nAll checks passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)
