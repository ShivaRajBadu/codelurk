import AppKit
import ReaderCore
@testable import ReaderUI

/// Tabs.
func checkTabs() {
    openProject()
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
    closeProject()
}
