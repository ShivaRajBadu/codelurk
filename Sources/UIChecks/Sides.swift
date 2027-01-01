import AppKit
import ReaderCore
@testable import ReaderUI

/// The earlier and current version side by side.
func checkSides() {
    openProject()
    // Side by side
    if reader.desk.options.sideBySide { reader.toggleSideBySide() }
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
    closeProject()
}
