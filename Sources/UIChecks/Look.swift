import AppKit
import ReaderCore
@testable import ReaderUI

/// The bars around the code, icons, brackets, indentation lines and the code map.
func checkLook() {
    write("src/app.ts", "import { a } from './a'\n\nexport function run(list: number[]) {\n  for (const n of list) {\n\n    console.log(\"(\", [n])\n  }\n}\n\nexport function stop() {\n  return 1\n}\n")
    write("a.txt", "one\ntwo\n"); write("tabs.go", "package a\n\nfunc a() {\n\tif b {\n\t\tc()\n\t}\n}\n"); write("crlf.js", "let a\r\nlet b\r\n"); write("README.md", "# Hello\n\nText\n")
    write("long.ts", (0..<4000).map { "export const value\($0) = [\($0)]\n" }.joined())
    window.setContentSize(NSSize(width: 1100, height: 700)); openTestFolder(); window.layoutIfNeeded()
    let title = reader.titleBar, status = reader.statusBar, bar = reader.activity, frame = window.contentView!.superview!

    // Every button can be clicked, also those in the area of the window's own title bar.
    func hits(_ v: NSView) -> Bool { let p = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: frame.superview); return frame.hitTest(p)?.isDescendant(of: v) == true }
    let blocked = [title.back, title.forward, title.search, title.side, title.split, title.map, status.changes, status.live].filter { !hits($0) } + (bar.buttons + [bar.gear]).filter { !hits($0) }
    check(blocked.isEmpty, "all buttons in the bars can be clicked \(blocked.map { $0.accessibilityLabel() ?? "" })")
    let close = window.standardWindowButton(.closeButton)!, closeMiddle = close.convert(NSPoint(x: 0, y: close.bounds.midY), to: nil).y, middle = title.convert(NSPoint(x: 0, y: title.bounds.midY), to: nil).y
    check(abs(closeMiddle - middle) <= 1.5, "the window's buttons are in line with the bar (\(closeMiddle) and \(middle))")
    check(title.search.title == (dir as NSString).lastPathComponent && !title.back.isEnabled, "the search box shows the folder")

    // Icons at the left
    bar.buttons[2].performClick(nil); check(reader.sidebar.tab == .search && bar.buttons.map(\.isChosen) == [false, false, true], "an icon shows its list")
    bar.buttons[0].performClick(nil); check(reader.sidebar.tab == .files && !reader.isSidebarHidden, "back to the files")
    bar.buttons[0].performClick(nil); check(reader.isSidebarHidden && !bar.buttons.contains(where: \.isChosen), "a second click hides the sidebar")
    bar.buttons[1].performClick(nil); check(!reader.isSidebarHidden && reader.sidebar.tab == .changes, "and another icon brings it back"); reader.showFiles()
    write("a.txt", "one\nthree\n"); wait("the number of changes is on the icon") { bar.buttons[1].count == 1 && status.changes.title == "1 changed file" }

    // Where you are
    openAndWait("src/app.ts"); check(reader.crumbs == ["src", "app.ts"] && status.place.title == "12 lines", "above the code: folder and file (\(reader.crumbs), \(status.place.title))")
    check([status.indent, status.ending, status.language].map(\.stringValue) == ["Spaces: 2", "LF", "TypeScript"], "at the bottom: how the file is written \([status.indent, status.ending, status.language].map(\.stringValue))")
    text.setSelectedRange(NSRange(location: text.characters(ofRow: 5).location + 4, length: 0)); check(reader.crumbs == ["src", "app.ts", "run"] && status.place.title == "Ln 6, Col 5", "the function and the line at the cursor (\(reader.crumbs), \(status.place.title))")
    openAndWait("tabs.go"); check(status.indent.stringValue == "Tabs", "tabs"); openAndWait("crlf.js"); check(status.ending.stringValue == "CRLF", "Windows line ends")
    openAndWait("README.md"); check(status.place.isHidden && status.language.stringValue == "Markdown", "a page has no line numbers")
    check(title.back.isEnabled, "Back can be used"); title.back.performClick(nil); wait("and goes back") { !reader.isLoading && reader.current == "crlf.js" && title.forward.isEnabled }

    // Brackets
    openAndWait("src/app.ts")
    func pairs(_ row: Int) -> [Int] { let r = text.characters(ofRow: row); return text.sheet.brackets(from: r.location, to: NSMaxRange(r)).map(\.depth) }
    check(pairs(2) == [0, 1, 1, 0, 0] && pairs(3) == [1, 1, 1], "pairs of brackets know how deep they are \(pairs(2)) \(pairs(3))")
    check(pairs(5) == [2, 3, 3, 2] && pairs(6) == [1] && pairs(7) == [0], "brackets in text don't count \(pairs(5))")
    write("src/app.ts", "import { a } from './a'\n\nexport function run(list: number[]) {\n  if (list) {\n\n    console.log(\"(\", [n])\n  }\n}\n\nexport function stop() {\n  return 1\n}\n"); wait(nil) { !reader.isLoading && text.rows.contains { $0.kind == .removed } }
    let old = text.rows.firstIndex { $0.kind == .removed }!; check(pairs(old) == [1, 1, 1] && pairs(old + 1) == [1, 1, 1] && pairs(text.rows.count - 1) == [0], "removed lines count for themselves")

    // Indentation
    let empty = text.rows.firstIndex { $0.isCurrent && $0.line == 4 }!; check(text.sheet.guideColumns(ofRow: empty) == [0] && text.sheet.guideColumns(ofRow: empty + 1) == [0, 2] && text.sheet.guideColumns(ofRow: 0).isEmpty, "lines show the indentation, also through empty rows \(text.sheet.guideColumns(ofRow: empty))")
    openAndWait("a.txt"); check(text.sheet.guides == 0, "but not in ordinary text")

    // The map
    openAndWait("long.ts"); let map = code.map
    check(!map.isHidden && map.bounds.width == CodeMap.width && map.offset == 0 && map.visibleRows.lowerBound == 0 && map.visibleRows.count < 500, "the map shows what fits (\(map.visibleRows))")
    print(String(format: "      map drawn in %.1f ms", draw(map).ms))
    map.press(at: 300); let there = text.rowRange(in: code.scroll.contentView.bounds); check(there.contains(148), "a click goes to that line (\(there))")
    map.press(at: 0); let start = code.scroll.contentView.bounds.minY; map.press(at: 10); map.drag(to: 60); check(code.scroll.contentView.bounds.minY > start + 1000, "dragging moves on"); map.drag(to: 5000); check(text.rowRange(in: code.scroll.contentView.bounds).upperBound == 4000 && map.visibleRows.upperBound == 4000, "to the very end")
    title.map.performClick(nil); check(map.isHidden, "it can be hidden"); title.map.performClick(nil); check(!map.isHidden, "and shown")
    window.setContentSize(NSSize(width: 760, height: 500)); window.layoutIfNeeded(); check(map.isHidden, "a narrow window leaves the room to the code"); window.setContentSize(NSSize(width: 1100, height: 700))

    // Icons and the menu
    var same: [String] = []; let plain = FileIcon.file("x.unknown")
    for n in ["a.ts", "a.tsx", "a.js", "a.css", "a.json", "a.md", "a.py", "a.go", "a.rs", "a.swift", "a.html", "a.png", "a.sh", "Dockerfile", ".gitignore", ".env.local", "README.md"] where FileIcon.file(n) === plain { same.append(n) }
    check(same.isEmpty && FileIcon.file("b/a.ts") === FileIcon.file("c.ts") && FileIcon.folder("src") !== FileIcon.folder("src", isOpen: true), "common files have icons of their own \(same)")
    let delegate = AppDelegate(), item = NSMenuItem(title: "", action: #selector(AppDelegate.chooseLook(_:)), keyEquivalent: ""); item.tag = 2
    delegate.chooseLook(item); check(NSApp.appearance?.name == .darkAqua && delegate.validateMenuItem(item) && item.state == .on, "always dark"); item.tag = 0; delegate.chooseLook(item); check(NSApp.appearance == nil, "or like the Mac")
    closeProject()
}
