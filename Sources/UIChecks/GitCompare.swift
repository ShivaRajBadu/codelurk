import AppKit
import ReaderCore
@testable import ReaderUI

/// Comparing with the last commit.
func checkGitCompare() {
    openProject()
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
    reader.toggleCompare(); check(reader.comparison == .lastRead && reader.changes.keys.sorted() == ["src/util.ts"], "switching back keeps unread changes")
    let plain = dir + "-plain"
    try! fm.createDirectory(atPath: plain, withIntermediateDirectories: true); fm.createFile(atPath: plain + "/x.txt", contents: Data("x\n".utf8))
    reader.openFolder(plain)
    check(reader.comparison == .lastRead && reader.sidebar.compare.titleOfSelectedItem == "Since you last read" && !reader.validateMenuItem(NSMenuItem(title: "", action: #selector(ReaderWindow.goBack), keyEquivalent: "")), "new folder starts fresh")
    check(window.subtitle == "", "without a repository there is no branch to show")
    reader.toggleCompare(); wait("folder without git explained") { !reader.isCheckingGit && reader.sidebar.empty.stringValue.contains("isn’t in a git repository") }
    closeProject()
    try? fm.removeItem(atPath: plain)
}
