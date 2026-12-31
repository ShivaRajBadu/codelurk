import AppKit
import ReaderCore
@testable import ReaderUI

private let list = reader.sidebar
private var titles: [String] { list.compare.itemTitles }
private func hash(_ rev: String) -> String {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    p.arguments = ["-C", dir, "rev-parse", rev]
    p.standardOutput = out
    let waitForEnd = try! p.begin()
    let d = out.fileHandleForReading.readDataToEndOfFile()
    waitForEnd()
    return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .newlines)
}
private func commit(_ message: String) { git("add", "-A"); git("commit", "-q", "-m", message) }
/// Chooses in the pop-up, as a click would.
private func pick(_ start: String) { list.compare.selectItem(at: titles.firstIndex { $0.hasPrefix(start) } ?? 0); _ = list.compare.target?.perform(list.compare.action) }
/// Types in the quick-open box, and opens the first match.
private func choose(_ typed: String) { wait(nil) { !reader.quickOpen.results.isEmpty }; reader.quickOpen.field.stringValue = typed; reader.quickOpen.search(); reader.quickOpen.openSelected() }
private func settled() -> Bool { !reader.isCheckingGit && !reader.isLoading }
private func shown() -> [String: String] { reader.changes.mapValues { "\($0.kind)" + ($0.movedFrom.map { " < " + $0 } ?? "") } }
private func index() -> [AnyHashable] { [fm.contents(atPath: dir + "/.git/index"), (try? fm.attributesOfItem(atPath: dir + "/.git/index"))?[.modificationDate] as? Date] }

/// Comparing with branches and commits, and the history of a file.
func checkCommits() {
    write("app.ts", "one\ntwo\nthree\nfour\n"); write("lib/old.ts", "a\nb\nc\nd\ne\n"); write("gone.ts", "g\n"); write("page.html", "<p>first</p>\n")
    git("init", "-q", "-b", "main"); commit("Start the project")
    git("checkout", "-q", "-b", "work")
    write("app.ts", "one\n2\nthree\nfour\n"); git("mv", "lib/old.ts", "lib/new.ts"); write("lib/new.ts", "a\nb\nc\nd\nE\n"); git("rm", "-q", "gone.ts"); write("page.html", "<p>second</p>\n"); commit("Fix login\n\nCo-Authored-By: Claude <noreply@anthropic.com>")
    write("app.ts", "zero\none\n2\nthree\nfour\n"); commit("Add a zero")
    openTestFolder()
    wait("the window shows the branch") { window.subtitle == "work" }
    check(titles == ["Since you last read", "Since last commit", "Since branch started (main)", "Since a commit…", "One commit…"], "what can be compared with \(titles)")
    write("app.ts", "zero\none\n2\nthree\nfive\n"); write("fresh.ts", "new\n"); wait(nil) { reader.changes.count == 2 }
    let unread = reader.changes, before = index()
    openAndWait("app.ts")

    pick("Since branch"); wait("everything since the branch started") { settled() && shown() == ["app.ts": "modified", "lib/new.ts": "modified < lib/old.ts", "gone.ts": "deleted", "page.html": "modified", "fresh.ts": "added"] }
    check(reader.status.stringValue.hasPrefix("Modified  +3 −2") && reader.status.stringValue.hasSuffix("since main") && reader.markButton.isHidden, "the header says so: \(reader.status.stringValue)")
    openAndWait("lib/new.ts"); check(reader.status.stringValue.hasPrefix("Moved from lib/old.ts  +1 −1") && text.rows.map(\.kind).filter { $0 != .same } == [.removed, .added], "a moved file is compared with the old one")
    list.showTab(1); shot("g1-branch"); shot("g1-branch-dark", dark: true)

    // One commit
    reader.showComparisons(); check(reader.quickOpen.results == titles, "the same choices by keyboard"); shotBox("g2-choices"); choose("one commit")
    wait(nil) { reader.quickOpen.results.count == 3 }
    check(reader.quickOpen.results.map { String($0.prefix(9)) } == ["Add a zer", "Fix login", "Start the"], "commits are listed, the newest first")
    shotBox("g3-commits"); shotBox("g3-commits-dark", dark: true)
    for typed in ["claude", String(hash("HEAD~1").prefix(9)), "LOGIN fix"] { reader.quickOpen.field.stringValue = typed; reader.quickOpen.search(); check(reader.quickOpen.results.map { String($0.prefix(9)) } == ["Fix login"], "found by “\(typed)”") }
    choose("fix login")
    wait("what one commit changed") { settled() && shown() == ["app.ts": "modified", "lib/new.ts": "modified < lib/old.ts", "gone.ts": "deleted", "page.html": "modified"] }
    let fix = reader.comparison
    openAndWait("app.ts")
    check(text.string == "one\ntwo\n2\nthree\nfour" && reader.status.stringValue.hasSuffix("in \(hash("HEAD~1").prefix(7)) Fix login"), "its version is shown, not the one on disk: \(reader.status.stringValue)")
    shot("g4-commit"); shot("g4-commit-dark", dark: true)
    reader.writeNote(); _ = reader.note!.view; reader.note!.copyNote(); check(copied().hasPrefix("app.ts:1 in commit \(hash("HEAD~1").prefix(7))"), "a comment says which version it is about")
    write("app.ts", "zero\none\n2\nthree\nsix\n"); wait(nil) { reader.unread["app.ts"]?.date != unread["app.ts"]?.date }; spin(0.3)
    check(text.string == "one\ntwo\n2\nthree\nfour" && settled(), "edits on disk don’t touch it")
    openAndWait("fresh.ts"); check(reader.status.stringValue.hasPrefix("Not changed in") && text.string == "new", "a file that isn’t in the commit is shown as it is now")
    reader.openOnDisk("app.ts", line: 4, text: "six"); wait("a search result shows the file it was found in") { !reader.isLoading && reader.comparison == .lastRead && text.substring(text.selectedRange()) == "six" }
    reader.compare(with: fix); wait(nil) { settled() }
    openAndWait("gone.ts"); check(text.rows.map(\.kind) == [.removed] && reader.status.stringValue.hasPrefix("Deleted"), "a file that the commit deleted")
    openAndWait("page.html"); reader.togglePreview(); wait(nil) { !reader.isLoading }
    let web = code.preview as! WebPreview; var page = ""
    wait("a preview shows the version of the commit") { if let w = web.webView, !w.isLoading { w.evaluateJavaScript("document.body.innerText") { r, _ in page = r as? String ?? "" } }; spin(0.05); return page.contains("second") }
    reader.togglePreview(); wait(nil) { !reader.isLoading }

    // Since a commit, and back
    pick("Since a commit"); check(list.compare.titleOfSelectedItem!.hasPrefix("In "), "until a commit is chosen, nothing changes")
    choose("start"); wait("since a commit, with what isn’t committed") { settled() && shown().count == 5 && shown()["fresh.ts"] == "added" }
    openAndWait("app.ts"); check(reader.status.stringValue.contains("since \(hash("main").prefix(7)) Start the project") && text.string.contains("six"), "with the file on disk")
    write("app.ts", "zero\n"); wait("live edits still arrive") { !text.string.contains("six\n") && code.document.added == 1 && settled() }
    pick("Since you last read")
    check(reader.changes.keys.sorted() == ["app.ts", "fresh.ts"] && !reader.markButton.isHidden, "unread changes come back untouched")

    // Switching quickly, with answers still on their way
    openAndWait("app.ts")
    for _ in 0..<6 { pick("Since last"); spin(0.01); pick("Since branch"); spin(Double.random(in: 0...0.05)) }
    pick("Since last"); wait("the last choice wins") { settled() && reader.comparison == .lastCommit && shown() == ["app.ts": "modified", "fresh.ts": "added"] }
    spin(0.3); check(reader.comparison == .lastCommit && reader.status.stringValue.contains("since last commit") && list.compare.titleOfSelectedItem == "Since last commit", "and nothing old arrives later")
    check(index() == before, "the index was never touched")

    // A file that keeps changing must not keep the list from showing
    pick("Since you last"); var n = 0
    let writer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in n += 1; write("log.txt", "\(n)\n") }
    wait(nil) { reader.unread["log.txt"] != nil }
    pick("Since last"); let ms = wait("the list shows while a file keeps changing", timeout: 5) { reader.comparison == .lastCommit && reader.changes["log.txt"] != nil }
    write("late.txt", "late\n"); wait("and keeps up", timeout: 5) { reader.changes["late.txt"] != nil }
    print("      shown after \(Int(ms)) ms, next to a file that is written 20 times a second")
    writer.invalidate(); spin(0.3); let last = n
    wait("the last edit isn’t missed") { settled() && reader.changes["log.txt"].map { abs($0.date.timeIntervalSince((try! fm.attributesOfItem(atPath: dir + "/log.txt"))[.modificationDate] as! Date)) < 0.01 } == true && last == n }

    // The history of a file, also under its old name
    openAndWait("lib/new.ts"); reader.showHistory(); wait("the history of a file goes on under its old name") { reader.quickOpen.results.map { String($0.prefix(9)) } == ["Fix login", "Start the"] }
    choose("start"); wait("choosing a commit shows the file there") { settled() && reader.current == "lib/old.ts" && text.string == "a\nb\nc\nd\ne" && shown().count == 4 }
    check(shown().values.allSatisfy { $0 == "added" }, "in the first commit everything is new")

    git("-c", "user.name=x", "commit", "-q", "--allow-empty", "-m", "old", "--date", "2020-01-01T00:00:00Z")
    check(Git.commits(root: reader.workspace!.root)![0].age.hasSuffix("years ago"), "how long ago a commit was made")
    git("reset", "-q", "--soft", "HEAD~1")

    // Rebased away while it is shown
    pick("One commit"); choose("add a zero"); wait(nil) { settled() && reader.isOneCommit && shown().count == 1 }
    git("commit", "-q", "--amend", "-m", "Say it better")
    wait("a commit that is gone is explained") { reader.comparison == .lastRead && list.remark.stringValue.hasPrefix("“Add a zero”") && list.remark.stringValue.contains("no longer part") }
    check(!list.remark.isHidden && reader.changes == reader.unread, "and unread changes are shown instead")
    openAndWait("app.ts"); shot("g5-gone"); shot("g5-gone-dark", dark: true)

    // Other branches
    commit("Everything"); git("checkout", "-q", "main"); wait("a checkout updates the branch and the choices") { window.subtitle == "main" && !titles.contains { $0.contains("branch") } }
    git("checkout", "-q", "--detach"); wait("without a branch, the commit is shown") { window.subtitle == hash("HEAD").prefix(7) }
    closeProject()
}

/// Moved files, who changed a line, links, worktrees and submodules.
func checkLines() {
    let body = (1...6).map { "line \($0)\n" }.joined()
    write("a.ts", body); write("b.ts", "b\n"); write("old.ts", "1\n2\n3\n4\n")
    git("init", "-q", "-b", "main"); commit("Write it down, and say at some length why that was needed, for whoever reads this later\n\nCo-Authored-By: Claude Opus <noreply@anthropic.com>")
    openTestFolder()

    // Moved
    openAndWait("old.ts"); reader.keep("old.ts")
    write("sub/new.ts", "1\n2\n3\nfour\n"); unlink(dir + "/old.ts")
    wait("an open file that moves stays open") { reader.current == "sub/new.ts" && !reader.isLoading && reader.tabs.map(\.path) == ["sub/new.ts"] && reader.status.stringValue == "Moved from old.ts  +1 −1" }
    check(list.ordered == ["sub/new.ts"], "it is one change"); list.showTab(1); shot("g6-moved"); shot("g6-moved-dark", dark: true)
    reader.markRead(); wait("and is read as one") { reader.changes.isEmpty }
    reader.toggleCompare(); wait("the same since the last commit") { settled() && shown() == ["sub/new.ts": "modified < old.ts"] }; reader.toggleCompare()

    // Who changed a line
    func click(_ row: Int) { text.setSelectedRange(NSRange(location: text.characters(ofRow: row).location, length: 0)) }
    func words() -> String { _ = reader.blame?.view; return reader.blame?.labels.map(\.stringValue).joined(separator: " | ") ?? "" }
    let first = hash("HEAD")
    write("a.ts", "new\n" + body); commit("Put something above"); write("a.ts", "new\nline 1\nLINE 2\nline 3\nline 4\nline 5\nline 6\n")
    wait(nil) { reader.changes["a.ts"] != nil }; reader.toggleCompare(); wait(nil) { settled() && reader.comparison == .lastCommit }; openAndWait("a.ts")
    let rows = text.rows
    click(rows.firstIndex { $0.kind == .same && $0.line == 3 }!); reader.showBlame(); wait("who changed a line, and with which agent") { words().contains("Write it down") && words().contains("t with Claude, just now, \(first.prefix(7))") }
    shotView("g7-blame", reader.blame!.view)
    reader.blame!.copyHash(); check(copied() == first, "copy the hash")
    click(rows.firstIndex { $0.line == 0 }!); reader.showBlame(); wait("the line above has another commit") { words().contains("Put something above") }
    click(rows.firstIndex { $0.kind == .added }!); reader.showBlame(); wait("a line that isn’t committed says so") { words().contains("isn’t committed yet") }
    shotView("g8-blame-new", reader.blame!.view)
    click(rows.firstIndex { $0.kind == .removed }!); reader.showBlame(); check(reader.lineJob == nil && reader.status.stringValue.contains("was removed"), "a removed line can’t be mistaken for another")
    click(rows.firstIndex { $0.kind == .same && $0.line == 5 }!); reader.showBlame(); wait(nil) { words().contains("Write") }; reader.blame!.showCommit()
    wait("Show Commit opens the file there, at the line") { settled() && reader.isOneCommit && reader.current == "a.ts" && code.selectedLines()?.first == 5 && text.string == body.dropLast() }
    click(0); reader.showBlame(); openAndWait("b.ts"); spin(0.3); check(reader.blame == nil, "an answer for another file is dropped")

    // Links
    pick("Since last commit"); wait(nil) { settled() }; openAndWait("a.ts")
    let whole = { (rows: ClosedRange<Int>) in NSRange(location: text.characters(ofRow: rows.lowerBound).location, length: NSMaxRange(text.characters(ofRow: rows.upperBound)) - text.characters(ofRow: rows.lowerBound).location) }
    reader.copyLink(); wait("no address, no link") { reader.status.stringValue.contains("no web address") }
    git("remote", "add", "origin", "https://ann:secret@github.com/ann/app.git"); let head = hash("HEAD")
    let last = text.rows.count - 1
    text.setSelectedRange(whole((last - 1)...last)); reader.copyLink()
    wait("a link to the selected lines, not pushed yet") { copied() == "https://github.com/ann/app/blob/\(head)/a.ts#L6-L7" && reader.status.stringValue.contains("doesn’t look pushed") }
    git("update-ref", "refs/remotes/origin/main", "HEAD"); reader.copyLink(); wait("and pushed") { reader.status.stringValue == "Link copied." }
    let kept = copied(); click(text.rows.firstIndex { $0.kind == .added }!); reader.copyLink(); wait("lines that aren’t committed have none") { reader.status.stringValue.contains("aren’t committed") }
    check(copied() == kept, "and the clipboard is left alone")
    wait("the main branch is compared with its remote copy") { titles.contains("Not yet pushed") }

    // Worktrees
    reader.showWorktrees(); wait("only one worktree") { reader.status.stringValue.contains("only worktree") }
    let other = dir + "-other"
    git("worktree", "add", "-q", "-b", "other", other)
    let delegate = AppDelegate()
    reader.onOpenFolder = { delegate.open($0) }
    reader.showWorktrees(); wait("worktrees are listed") { reader.quickOpen.results.count == 2 }
    shotBox("g9-worktrees"); choose("other")
    wait("one opens in its own window") { delegate.readers.first?.workspace?.root.hasSuffix("-other") == true && delegate.readers.first?.window?.subtitle == "other" }
    shotView("g10-title", delegate.readers[0].window!.contentView!.superview!)
    delegate.readers[0].window!.close(); reader.onOpenFolder = nil

    // Submodules
    git("checkout", "-q", "."); git("clean", "-qfd"); pick("Since last commit"); wait(nil) { settled() && reader.changes.isEmpty }
    check(list.remark.isHidden, "no remark without submodules")
    git("-c", "protocol.file.allow=always", "submodule", "add", "-q", other, "part"); commit("Add a part"); write("part/b.ts", "edited\n")
    wait("a list says when it leaves out submodules") { settled() && reader.changes.isEmpty && list.remark.stringValue == "Edits inside submodules aren’t included." && !list.remark.isHidden && list.empty.stringValue == "Nothing outside submodules has changed since the last commit." }
    shot("g11-modules")
    closeProject()
    try? fm.removeItem(atPath: other)
}

/// Pictures of the quick-open box and other small views.
private func shotView(_ name: String, _ v: NSView, dark: Bool = false) {
    guard let shots else { return }
    v.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    spin(0.3)
    if v.window == nil { v.frame.size = v.fittingSize }
    v.layoutSubtreeIfNeeded()
    if v.bounds.isEmpty { print("      nothing to picture", v.fittingSize, v.frame, v.window as Any); return }
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/" + name + ".png"))
}
private func shotBox(_ name: String, dark: Bool = false) { shotView(name, reader.quickOpen.table.window!.contentView!, dark: dark) }
