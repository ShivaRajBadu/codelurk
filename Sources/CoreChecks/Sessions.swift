import Foundation
@testable import ReaderCore

// Whole sessions at a window without a screen: what every window does, on every system.

/// Keys have other names on other systems.
#if canImport(Darwin)
private let copyKey = "⇧⌘E", nameKey = "⌘P"
#else
private let copyKey = "Ctrl+Shift+E", nameKey = "Ctrl+P"
#endif
private let code = (1...60).map { "// line \($0)" }.joined(separator: "\n") + "\n"
private func edited(_ lines: [Int: String]) -> String { (1...60).map { lines[$0] ?? "// line \($0)" }.joined(separator: "\n") + "\n" }

/// Reading, following an agent, commenting, and marking as read.
func checkSession() {
    inFolder("session") { dir in
        sh(dir, "mkdir -p src/deep")
        put(dir + "/src/one.js", code); put(dir + "/src/two.js", code); put(dir + "/src/deep/three.js", "export function three() {\n  return 3\n}\n"); put(dir + "/notes.md", "# Notes\n")
        var kept: [String: Data] = [:]
        let usual = FolderMemory.place
        SavedReviews.store = ({ kept }, { kept = $0 })
        FolderMemory.place = dir + "-kept"
        defer { SavedReviews.store = ({ [:] }, { _ in }); FolderMemory.place = usual; try? FileManager.default.removeItem(atPath: dir + "-kept") }
        let bare = PlainWindow()
        for c in Command.allCases { bare.desk.perform(c) }
        check(bare.desk.current == nil && bare.isClosed && bare.copied.isEmpty, "without a folder, no command does any harm, and closing a tab closes the window")
        let w = PlainWindow(), d = w.desk
        w.open(folder: dir, remembers: true)
        check(w.message == "Choose a file on the left, or press \(nameKey) to find one by name." && d.changes.isEmpty && w.revealed == nil, "a folder opens without a file, and says what to do")

        // Reading
        w.open("src/one.js")
        check(w.text == code.dropLast() && d.crumbs == ["src", "one.js"] && w.revealed == "src/one.js" && w.about.isEmpty, "a file shows, and where it is")
        check(d.whereabouts == ("60 lines", "", "LF", "JavaScript"), "what kind of text it is \(d.whereabouts)")
        check(d.tabs.map(\.path) == ["src/one.js"] && d.can(.keepTab) && !d.can(.nextTab) && !d.can(.markRead) && !d.can(.nextChange) && d.can(.writeNote), "what can be done with it")
        w.open("src/deep/three.js"); check(d.tabs.map(\.path) == ["src/deep/three.js"], "the next file takes the same tab")
        d.sheet.select(from: 30, to: 30); check(d.crumbs == ["src", "deep", "three.js", "three"] && d.whereabouts.line == "Ln 2, Col 5", "with the cursor in a function, that is named too \(d.crumbs) \(d.whereabouts.line)")
        w.perform(.keepTab); w.open("src/one.js"); w.open("src/two.js"); check(d.tabs.map(\.path) == ["src/deep/three.js", "src/two.js"] && d.tabTitles == ["three.js", "two.js"], "a tab that is kept stays")
        w.scroll(to: 30); w.perform(.goBack); check(d.current == "src/one.js", "back"); w.perform(.goForward); check(d.current == "src/two.js" && d.topLine == 30, "forward, to the same line (\(d.topLine))")
        w.perform(.nextTab); check(d.current == "src/deep/three.js", "the next tab, which is the first again"); w.perform(.previousTab); check(d.current == "src/two.js" && d.topLine == 30, "each tab keeps its place")

        // An agent edits
        put(dir + "/src/two.js", edited([40: "// new 40"])); until { d.changes["src/two.js"] != nil && !d.isLoading }
        check(w.about == "Modified  +1 −1" && d.topLine == 30 && w.text.contains("// new 40"), "an edit shows at once, and the text stays where it was (\(w.about), \(d.topLine))")
        put(dir + "/src/one.js", edited([30: "// new 30", 58: "// new 58"])); until { d.changes.count == 2 }
        put(dir + "/src/fresh.js", "let fresh = 1\n"); until { d.changes.count == 3 }
        check(d.list.files == ["src/fresh.js", "src/one.js", "src/two.js"] && d.list.folders == ["src"], "all changed files are listed, the newest first \(d.list.files)")
        put(dir + "/package-lock.json", "{}\n"); until { d.changes.count == 4 }; check(d.list.files.last == "package-lock.json" && d.list.plainCount == 3, "but files that nobody reads come last \(d.list.files)"); sh(dir, "rm package-lock.json"); until { d.changes.count == 3 }
        d.open("src/one.js"); check(w.about.hasPrefix("Modified  1 of") || w.about.hasPrefix("Modified  2 of") || w.about.hasPrefix("Modified  3 of"), "nothing is said about lines that aren’t here yet (\(w.about))"); w.loaded()
        w.open("notes.md"); let first = d.list.files
        w.perform(.nextChange); check(d.current == first[0], "the next change is in the first file of the list")
        w.open("src/one.js"); let marks = d.sheet.hunks; check(marks.count == 2 && w.sees(marks[0]) && !w.sees(marks[1]), "a changed file opens at its first change")
        w.perform(.nextChange); check(d.current == "src/one.js" && w.sees(marks[1]), "then the next change in the file"); w.perform(.previousChange); check(w.sees(marks[0]), "and back")
        w.open(first[2]); w.perform(.nextChangedFile); check(w.about == "That was the last change" && w.said.last == w.about, "after the last one it says so, also aloud")
        w.perform(.toggleFollow); settle(0.05); put(dir + "/src/deep/three.js", "export function three() {\n  return 33\n}\n"); until { d.current == "src/deep/three.js" && !d.isLoading }
        check(d.current == "src/deep/three.js" && d.isOn(.toggleFollow), "following opens what is edited"); w.perform(.toggleFollow)

        // A comment
        let at = d.sheet.text.units.count - 5; d.sheet.select(from: at, to: at); w.perform(.writeNote)
        check(w.note.map { $0.place == "src/deep/three.js:2" && $0.code == "  return 33" && $0.comment.isEmpty } ?? false, "a comment is about the line with the cursor (\(w.note?.place ?? "none"))")
        d.add(w.note!.saying("Why 33?")); check(w.about == "1 in review. Press \(copyKey) to hand over" && d.can(.copyReview) && kept.count == 1, "it is collected, and kept in case the app ends")
        d.add(w.note!.saying("Really?")); w.perform(.copyReview)
        check(w.copied.last?.hasPrefix("Please address these 2 review comments:\n\n1. Why 33?\nsrc/deep/three.js:2\n```\n  return 33\n```\n") == true && d.review.isEmpty && kept.isEmpty, "all of them are copied together, and then they are gone")

        let note = w.note!.saying("x"), old = Date() - 31 * 86_400; SavedReviews.set([note], for: dir, now: old); check(SavedReviews.notes(for: dir, now: old).count == 1 && SavedReviews.notes(for: dir).isEmpty, "a comment from last month is only in the way"); kept = [:]
        SavedReviews.set([AgentNote(path: ".env", first: 1, last: 1, code: "KEY=1", comment: "x", removed: false, commit: nil), note], for: dir); check(SavedReviews.notes(for: dir) == [note], "lines from a file with secrets are never kept"); kept = [:]

        // Read
        w.open("src/one.js"); d.sheet.select(from: 0, to: 0); w.perform(.nextChange); w.perform(.markChangeRead); until { d.sheet.hunks.count == 1 }
        check(d.changes["src/one.js"] != nil && d.sheet.hunks.count == 1, "one change is marked as read, the other stays")
        var order: [String] = []; while let c = d.current, d.changes[c] != nil, order.count < 9 { order.append(c); w.perform(.markRead); until { d.changes[c] == nil } }
        check(Set(order) == Set(first + ["src/deep/three.js"]) && order.count == 4 && d.changes.isEmpty && w.said.last == "Everything is read", "marking goes from file to file until everything is read \(order)")
        check(!d.can(.markRead) && !d.can(.markAllRead) && d.noChanges.hasPrefix("No unread changes."), "then there is nothing left to do")

        while !d.tabs.isEmpty { w.perform(.closeTab) }; check(d.current == nil && w.message.hasPrefix("Choose a file"), "without tabs, no file is open")

        // Away and back
        w.open("src/one.js"); w.perform(.writeNote); d.add(w.note!.saying("Later")); check(kept.count == 1, "a comment waits")
        d.workspace!.stop(wait: true); d.close(); put(dir + "/src/one.js", code); put(dir + "/src/new.js", "let n = 1\n")
        let again = PlainWindow(); again.open(folder: dir, remembers: true)
        check(again.desk.review.map(\.comment) == ["Later"] && again.about == "Welcome back. 2 changed files and 1 comment are waiting for you" && short(again.desk.changes) == ["src/one.js": "modified", "src/new.js": "added"], "next time, what changed in between is waiting, and so is the comment (\(again.about))")
        again.perform(.markAllRead); until { again.desk.changes.isEmpty }; check(again.desk.changes.isEmpty && !again.desk.can(.markAllRead), "everything can be marked as read at once")
        again.desk.workspace!.stop(wait: true); again.desk.close()
    }
}

/// Finding things: files, lines, symbols, definitions, uses, words in all files, and characters that can't be seen.
func checkFindingThings() {
    inFolder("finding") { dir in
        sh(dir, "mkdir -p lib")
        put(dir + "/lib/store.ts", (1...40).map { "// filler \($0)\n" }.joined() + "export class Store {\n  save(item: string) {\n    return format(item)\n  }\n}\n")
        put(dir + "/lib/format.ts", "export function format(x: string) {\n  return x\n}\n"); put(dir + "/a.ts", "function same() {}\n"); put(dir + "/b.ts", "function same() {}\nsame()\nformat('b')\nreformat()\n")
        put(dir + "/odd.js", "let a\u{200B} = 1\nlet b = 2\nlet c\u{202E} = 3\n"); put(dir + "/readme.md", "# One\n\ntext\n\n## Two words\n"); put(dir + "/big.txt", String(repeating: "words\n", count: 30))
        let w = PlainWindow(), d = w.desk, s = d.search
        w.open(folder: dir)
        w.perform(.showQuickOpen); until { d.quick.list.names.count == 7 }; d.quick.find("sto"); check(w.choices == ["store.ts"] && d.quick.row(0).detail == "lib", "files are found by a few letters \(w.choices)"); d.quick.find("")
        w.choose("lib/form"); check(d.current == "lib/format.ts" && !d.quick.isOpen, "and open")
        w.open("lib/store.ts"); w.perform(.showSymbols); until { !d.quick.shown.isEmpty }; check(w.choices == ["Store", "  save"], "symbols are listed as they lie in each other \(w.choices)"); w.choose("save"); check(w.line == 42, "and lead to their line (\(w.line))")
        w.perform(.showGoToLine); check(!d.quick.choose(0, typed: "no number") && d.quick.isOpen, "what isn’t a number is no line"); w.choose(" 3 "); check(w.line == 3 && !d.quick.isOpen, "a line is found by its number"); w.perform(.showGoToLine); w.choose("999"); check(w.line == 45, "and the last one if there is no such line (\(w.line))")
        let old = d.quick.show(QuickList(placeholder: "old")); w.perform(.showGoToLine); d.quick.update(old, QuickList(placeholder: "late")); check(d.quick.list.placeholder == "Go to line number", "what comes too late doesn’t show"); d.quick.close()

        // Names
        func click(_ name: String) { let r = (d.sheet.string(0..<d.sheet.text.units.count) as NSString).range(of: name); d.sheet.select(from: r.location + 1, to: r.location + 1) }
        click("format(item)"); w.perform(.goToDefinitionAtCursor); until { d.current == "lib/format.ts" && !d.isLoading }; check(d.current == "lib/format.ts" && w.selected == "format" && w.line == 1, "a name leads to its definition")
        w.open("b.ts"); click("format('b')"); w.perform(.findUsesAtCursor); until { !s.isSearching }
        check(s.matches.map { "\($0.path) \($0.line)" } == ["b.ts 2", "lib/format.ts 0", "lib/store.ts 42"] && s.typed == "format" && w.list == .search, "and to its uses, but not to longer names \(s.matches.map { "\($0.path) \($0.line)" })")
        s.search(); until { !s.isSearching }; check(s.matches.count == 3, "searching again still means the whole name"); s.type("format"); until { !s.isSearching && s.matches.count == 4 }; check(s.matches.count == 4 && s.summary == "4 lines in 3 files.", "typing means any words (\(s.summary))")
        d.openOnDisk("lib/store.ts", line: 42, text: "format"); w.loaded(); check(w.line == 43 && w.selected == "format", "a result opens where the words are")
        w.open("readme.md"); d.goToDefinition(of: "same"); until { s.matches.count != 4 || w.about.hasPrefix("No definition") }; check(w.about == "No definition of “same” found", "in another language there is no such name (\(w.about))")
        w.open("b.ts"); d.goToDefinition(of: "same"); until { w.about.isEmpty }; check(d.current == "b.ts" && w.selected == "same" && w.line == 1, "a definition in the same file wins"); w.open("lib/store.ts"); d.goToDefinition(of: "same"); until { s.words == "same" }
        check(s.summary == "2 definitions of “same”." && s.items.count == 4 && w.list == .search, "several definitions are listed (\(s.summary))"); d.sheet.select(from: 0, to: 0); w.perform(.goToDefinitionAtCursor); check(w.about == "Click a name first", "without a name it says what to do")

        // Words in all files
        var starts = 0; s.onChange = { _ in if s.summary == "Searching…" { starts += 1 } }
        for q in ["f", "fi", "fil", "fill"] { s.type(q) }; until { s.words == "fill" && !s.isSearching }; check(s.matches.count == 40 && s.summary == "40 lines in 1 file." && starts == 1, "typing searches once, for the last words (\(s.summary), \(starts) times)")
        s.search("x"); check(s.matches.isEmpty && s.summary == "Type at least 2 characters." && !s.isSearching, "one letter isn’t searched"); s.search("nowhere"); until { !s.isSearching }; check(s.summary == "No matches.", "nothing found")
        w.open("b.ts"); d.sheet.select(from: 9, to: 13); w.perform(.showSearch); check(w.typed == .some("same") && s.typed == "same", "a selected word is searched at once"); d.sheet.select(from: 0, to: 0); w.perform(.showSearch); check(w.typed == .some(nil), "otherwise the field waits")
        if case .file(let name, let n)? = s.items.first { until { !s.isSearching }; check(name == "a.ts" && n == 1, "results are listed by file") } else { until { !s.isSearching }; if case .file(let name, let n)? = s.items.first { check(name == "a.ts" && n == 1, "results are listed by file") } else { check(false, "results are listed by file") } }

        // Hidden characters
        w.open("odd.js"); check(d.hiddenWords == "2 hidden characters" && d.can(.goToHidden), "hidden characters are counted"); w.perform(.goToHidden); check(w.line == 1 && w.selected == "\u{200B}", "and found"); w.perform(.goToHidden); check(w.line == 3, "one after the other"); w.perform(.goToHidden); check(w.line == 1, "and from the start again")
        w.open("big.txt"); check(d.hiddenWords == nil, "without any, nothing is said")

        // There and back
        w.open("a.ts"); w.open("b.ts"); for _ in 0..<2 { d.rememberPlace() }; w.perform(.goBack); w.perform(.goBack); check(d.current == "a.ts" && d.can(.goForward), "a place is remembered once"); w.open("odd.js"); check(!d.can(.goForward), "another way ends the one that was ahead")
        put(dir + "/huge.txt", (1...150_000).map { "line \($0)\n" }.joined()); d.open("huge.txt"); d.open("a.ts"); w.loaded(); settle(0.5); check(d.current == "a.ts" && w.text == "function same() {}", "a file that takes longer doesn’t show instead of the one that was opened after it")

        w.open(folder: dir + "/lib"); check(s.matches.isEmpty && s.typed.isEmpty && d.back.isEmpty && d.tabs.isEmpty, "another folder begins with nothing of this one")
        d.close()
    }
}

/// How code shows: collapsed, only changes, without spaces, side by side, as a page, and larger.
func checkWaysToShow() {
    inFolder("ways") { dir in
        sh(dir, "mkdir -p other")
        let parts = "function a() {\n  one()\n  two()\n}\n\nfunction b() {\n  if (x) {\n    three()\n  }\n}\n"
        put(dir + "/parts.js", parts); put(dir + "/other/parts.js", parts); put(dir + "/long.js", code); put(dir + "/page.md", "# Title\n\ntext\n"); put(dir + "/spaces.js", "let a = 1\nlet b = 2\n")
        let w = PlainWindow(), d = w.desk, other = PlainWindow()
        func rows() -> Int { d.sheet.rows.count }
        w.open(folder: dir); w.open("parts.js"); let all = rows()
        check(d.can(.collapse) && d.can(.collapseAll) && !d.can(.expand) && !d.can(.expandAll), "code with functions can be collapsed")
        w.perform(.collapse); check(rows() == all - 1 && d.sheet.rows[1].kind == .gap && d.can(.expand), "the function at the top collapses (\(all) to \(rows()))")
        w.perform(.expand); check(rows() == all, "and expands"); w.perform(.collapseAll); let least = rows(); check(least == 7 && d.sheet.rows.filter { $0.kind == .gap }.count == 2, "all of them collapse (\(least))")
        w.open("long.js"); w.open("parts.js"); check(rows() == least, "what is collapsed stays so while other files are read"); w.open(folder: dir + "/other"); w.open("parts.js"); check(rows() == all, "but a file of the same name in another folder is another file")
        w.open(folder: dir); w.open("parts.js"); w.perform(.keepTab); w.open("other/parts.js"); check(d.tabTitles == ["./parts.js", "other/parts.js"], "tabs of the same name say where their files are \(d.tabTitles)"); w.perform(.closeTab); check(d.tabTitles == ["parts.js"], "but only then")
        w.perform(.collapseAll); let gap = d.sheet.rows.firstIndex { $0.kind == .gap }!; d.showGap(gap); w.loaded(); check(rows() > least && d.can(.expandAll), "a click on the row in between shows what is there"); w.perform(.expandAll); check(rows() == all && !d.can(.expandAll), "everything is there again")
        w.perform(.collapseAll); d.showWholeFile(); w.loaded(); check(rows() == all, "finding looks through the whole file"); w.perform(.collapseAll); w.isFinding = true; d.reload(); w.loaded(); check(rows() == all, "also in what comes while it goes on"); w.isFinding = false

        // Where things are on screen
        put(dir + "/many.js", (0..<40).map { "function f\($0)() {\n  a()\n  b()\n  c()\n}\n" }.joined()); w.open("many.js")
        func height(_ line: Int32) -> Double { Double(d.sheet.line(ofRow: d.sheet.row(ofLine: line)!)) - w.top }
        w.scroll(to: 97); let cursor = d.sheet.characters(ofRow: 107).lowerBound; d.sheet.select(from: cursor, to: cursor); w.perform(.collapse)
        check(rows() == 198 && height(105) == 8 && d.sheet.rows[106].kind == .gap, "a function collapses where it is on screen (\(height(105)))"); w.perform(.collapseAll); check(rows() == 120 && height(105) == 8, "all others do, too (\(height(105)))")
        let row = d.sheet.row(ofLine: 105)! + 1; d.showGap(row); w.loaded(); check(rows() == 122 && height(106) == 9 && d.sheet.rows[row].line == 106, "lines come back where the row in between was (\(height(106)))"); w.perform(.expandAll)
        for row in [107, 26] { w.scroll(to: Double(row) - 9); let at = d.sheet.characters(ofRow: row).lowerBound; d.sheet.select(from: at, to: at); w.perform(.collapse) }; check(rows() == 196, "one collapses after the other (\(rows()))")
        w.perform(.expand); check(rows() == 198 && d.sheet.rows.filter { $0.kind == .gap }.map(\.line) == [106], "and opens alone (\(rows()))")
        let first = d.sheet.rows.firstIndex { $0.kind == .gap }!; w.scroll(to: Double(first)); d.showGap(first); w.loaded(); check(rows() == 200 && height(106) == 0, "lines behind the first row on screen open below it, not above (\(height(106)))")

        put(dir + "/long.js", edited([30: "// new"])); put(dir + "/spaces.js", "let a  =  1\nlet b = 3\n"); until { d.changes.count == 2 }
        w.open("long.js"); check(rows() == 61, "a changed line shows beside the old one (\(rows()))"); w.perform(.toggleChanges); check(rows() == 60 && !d.isOn(.toggleChanges), "or only the new one (\(rows()))"); w.perform(.toggleChanges)
        w.perform(.toggleOnlyChanges); check(rows() < 15 && d.isOn(.toggleOnlyChanges) && other.desk.isOn(.toggleOnlyChanges), "only what changed shows, in every window (\(rows()))"); check(d.whereabouts.line == "60 lines" && d.sheet.rows.last!.kind == .gap, "and the file still has as many lines (\(d.whereabouts.line))"); let few = rows(); d.showGap(0); w.loaded(); check(rows() > few, "the rest is a click away"); w.perform(.toggleOnlyChanges); check(rows() == 61, "and back")
        w.open("spaces.js"); check(d.sheet.hunks.count == 1 && w.about.hasPrefix("Modified  +2 −2") && w.count("spaces.js") == "+2 −2", "a change of spaces is a change, also in the list (\(d.counts["spaces.js"]?.added ?? -1))"); d.countLines("spaces.js"); w.perform(.toggleSpaces); settle(0.2); check(d.counts.isEmpty && w.counted.isEmpty, "then old numbers go, and none comes late"); check(w.about.hasPrefix("Modified  +1 −1  1 whitespace change hidden") && w.count("spaces.js") == "+1 −1", "unless they don’t count (\(w.about), \(w.count("spaces.js")))"); w.perform(.toggleSpaces)
        w.perform(.toggleSideBySide); check(!d.sheet.document.oldRows.isEmpty && d.sheet.document.oldRows.count == rows(), "both versions side by side, line by line"); w.perform(.toggleSideBySide)
        w.open("page.md"); check(d.isPreviewed("page.md") && d.can(.togglePreview) && !d.isPreviewed("long.js"), "a page opens as one"); w.perform(.togglePreview); check(!d.isPreviewed("page.md"), "until its source is wanted"); put(dir + "/page.md", "# Title\n\nmore\n"); until { d.changes["page.md"] != nil }; w.perform(.togglePreview); check(d.isPreviewed("page.md"), "the choice counts"); w.open("long.js"); d.previewChoice = [:]; check(!d.isPreviewed("page.md"), "with changes to check, the source comes first")

        check(!d.isOn(.toggleWrapping), "code doesn’t wrap by itself"); w.perform(.toggleWrapping); check(d.options.wrapsCode && d.options.wrapsText && d.isOn(.toggleWrapping), "unless it is asked to"); w.open("page.md"); w.perform(.toggleWrapping); check(d.options.wrapsCode && !d.options.wrapsText, "text has a choice of its own")
        for _ in 0..<40 { w.perform(.biggerText) }; check(d.options.textSize == 32, "text grows up to a size"); for _ in 0..<40 { w.perform(.smallerText) }; check(d.options.textSize == 9, "and shrinks down to one"); w.perform(.defaultText); check(d.options.textSize == 13 && other.desk.options == d.options, "in all windows")
        d.close()
    }
}

/// What the window says, in what order, and how long.
func checkMessages() {
    let usual = Desk.noticeTime
    Desk.noticeTime = 0.1
    defer { Desk.noticeTime = usual }
    let w = PlainWindow(), d = w.desk
    d.notify("one"); d.notify("two"); d.notify("three", canWait: true); check(d.notice == "two", "a message takes the place of the one before, unless it can wait")
    until { d.notice == "three" }; check(d.notice == "three", "then the other one comes"); until { d.notice == nil }; check(d.notice == nil && w.said == ["one", "two", "three"], "each is read out once \(w.said)")
    d.notify("stays", stays: true); settle(0.3); check(d.notice == "stays", "some stay"); d.endNotice("another"); check(d.notice == "stays", "until they are over"); d.endNotice("stays"); check(d.notice == nil, "and no longer")
    d.notify("odd \u{202E}name"); check(d.notice == HiddenCharacters.safe("odd \u{202E}name") && d.notice != "odd \u{202E}name", "signs that turn text around can be seen in messages"); d.typed(); check(d.notice?.isEmpty == false, "who types is told")

    // Git is asked one thing at a time.
    let q = GitQuestion(); var answers: [Int] = []
    func ask(_ n: Int, slowly: Bool = false) { q.ask(after: 0.01) { _ in if slowly { usleep(100_000) }; return { answers.append(n) } } }
    ask(1); ask(2); until { !answers.isEmpty }; settle(0.1); check(answers == [2], "of two questions to git at once, the newer one counts \(answers)")
    ask(3, slowly: true); settle(0.05); ask(4); ask(5); until { answers.count == 3 }; settle(0.3); check(answers == [2, 3, 5], "what is asked in the middle leads to one more afterwards \(answers)")
    ask(6, slowly: true); settle(0.05); q.cancel(); settle(0.2); check(answers.count == 3 && !q.isWaiting, "and nothing comes once it isn’t wanted")
}

/// Comparing with commits, the history, who changed a line, links and worktrees.
func checkSessionWithGit() {
    inFolder("session-git") { dir in
        script(dir, "g init -q; printf 'one\\ntwo\\nthree\\n' > a.txt; printf 'old\\n' > gone.txt; g add -A; g commit -qm 'Start'; printf 'one\\n2\\nthree\\n' > a.txt; g commit -qam 'Change two'; g checkout -qb work; printf 'new\\n' > b.txt; g rm -q gone.txt; g add -A; g commit -qm 'Work'; g remote add origin https://github.com/ann/project.git")
        let w = PlainWindow(), d = w.desk
        w.open(folder: dir); until { d.place != nil }
        check(d.comparisons == ["Since you last read", "Since last commit", "Since branch started (main)", "Since a commit…", "One commit…"] && d.chosenComparison == 0, "what can be compared with \(d.comparisons)")
        w.perform(.toggleCompare); until { d.comparison == .lastCommit && !d.isLoading }; check(d.changes.isEmpty && d.noChanges == "Nothing has changed since the last commit." && w.list == .changes && d.isOn(.toggleCompare), "nothing since the last commit")
        put(dir + "/a.txt", "one\n2\nthree\nfour\n"); until { d.changes["a.txt"] != nil }; w.open("a.txt"); check(w.about == "Modified  +1 −0  since last commit" && !d.can(.markRead), "an edit since then, which can’t be marked as read (\(w.about))")
        w.open("b.txt"); check(w.about.isEmpty, "nothing about a file that didn’t change"); d.chooseComparison(2); until { d.comparison == .branchStart(name: "main") && !d.isLoading }; expect(d.changes, ["a.txt": "modified", "b.txt": "added", "gone.txt": "deleted"], "the whole branch"); check(w.about == "New file  2 of 3  since main" && d.shownChange?.kind == .added, "also in the open file (\(w.about))")
        w.open("gone.txt"); check(w.about == "Deleted  +0 −1  3 of 3  since main" || w.about.hasPrefix("Deleted  +0 −1"), "a deleted file shows what was in it (\(w.about))")

        // One commit
        w.perform(.showComparisons); check(w.choices == d.comparisons && d.comparisons.indices.map { d.quick.row($0).detail } == ["", "", "In use", "", ""], "the same choices in the box, and which one is in use"); w.perform(.showFiles); w.choose("last commit"); check(d.comparison == .lastCommit || d.isCheckingGit, "one of them is taken"); check(w.list == .changes, "and the list of changes comes up"); w.perform(.showComparisons); w.choose("one commit"); until { d.quick.shown.count == 3 }; check(w.choices == ["Work", "Change two", "Start"] && d.quick.row(0).detail.hasPrefix("Ann, "), "then the commits \(w.choices)"); d.quick.find("ann work"); check(w.choices == ["Work"], "they are found by any of their words"); d.quick.find("")
        w.choose("two"); until { d.isOneCommit && !d.isLoading }; expect(d.changes, ["a.txt": "modified"], "one commit"); w.open("a.txt"); check(w.text == "one\n2\nthree" && w.about.hasPrefix("Modified  +1 −1  in ") && w.about.hasSuffix(" Change two"), "the file is the one of that commit (\(w.about))")
        w.open("b.txt"); check(w.about.hasPrefix("Not changed in ") && w.text == "new", "another file is the one on disk, and that is said (\(w.about))"); w.open("a.txt")
        d.sheet.select(from: 0, to: 0); w.perform(.writeNote); check(w.note?.place.hasPrefix("a.txt:1 in commit ") == true, "a comment says from which commit its line is (\(w.note?.place ?? ""))"); d.openOnDisk("a.txt", line: 3, text: "four"); w.loaded(); check(d.comparison == .lastRead && w.selected == "four", "what was found on disk opens from there")

        // History of a file and a line
        w.perform(.showHistory); until { d.quick.shown.count == 2 }; check(w.choices == ["Change two", "Start"], "commits that changed a file \(w.choices)"); d.quick.close()
        d.sheet.select(from: 4, to: 4); w.perform(.showBlame); check(w.about == "Looking up line 2…", "a line is looked up"); until { w.blame != nil }; check(w.blame?.commit?.subject == "Change two" && d.notice == nil, "who changed it"); d.copyHash(of: w.blame!); check(w.copied.last?.count == 40 && w.about == "Hash copied", "its name can be copied")
        d.showCommit(of: w.blame!); until { d.isOneCommit && !d.isLoading }; check(d.current == "a.txt" && w.line == 2 && w.blame == nil, "and the commit opens at that line"); d.compare(with: .lastRead); w.loaded()
        d.sheet.select(from: 0, to: 0); w.perform(.showBlame); d.open("b.txt"); w.loaded(); settle(0.5); check(w.blame == nil, "an answer about a line that is no longer here doesn’t show"); d.notice = nil
        w.open("a.txt"); w.perform(.showBlame); usleep(600_000); d.open("b.txt"); w.loaded(); settle(0.2); check(w.blame == nil && d.notice == nil, "not even if it was ready just before"); w.open("a.txt"); w.perform(.showBlame); usleep(600_000); settle(0.05); check(w.blame != nil, "otherwise it is there by then"); d.endLineJob()
        w.open("a.txt"); sh(dir, "mv a.txt moved.txt"); until { d.changes["moved.txt"]?.movedFrom == "a.txt" && !d.isLoading }; check(d.current == "moved.txt" && d.tabs.map(\.path) == ["moved.txt"] && w.about.hasPrefix("Moved from a.txt"), "an open file that is moved stays open (\(d.current ?? ""))"); w.perform(.showHistory); until { d.quick.shown.count == 2 }; check(w.choices == ["Change two", "Start"], "a file that was just moved has the history of its old name \(w.choices)"); d.quick.close(); sh(dir, "mv moved.txt a.txt"); until { d.changes["moved.txt"] == nil }
        w.open("b.txt"); w.perform(.copyLink); until { w.copied.last?.hasPrefix("https") == true }; check(w.copied.last?.hasPrefix("https://github.com/ann/project/blob/") == true && w.copied.last?.hasSuffix("/b.txt#L1") == true && w.about.hasPrefix("Link copied."), "a link to a line (\(w.copied.last ?? ""))")
        w.perform(.copyPath); check(w.copied.last == "b.txt", "the path"); w.perform(.showWorktrees); until { d.notice != nil && !w.about.hasPrefix("Path") }; check(w.about == "This is the only worktree of this repository", "no other worktree")
        script(dir, "g worktree add -q ../\((dir as NSString).lastPathComponent)-two -b second"); w.perform(.showWorktrees); until { d.quick.shown.count == 2 }; w.choose("second"); check(w.folders.last == dir + "-two", "another worktree opens in its own window (\(w.folders.last ?? ""))"); try? FileManager.default.removeItem(atPath: dir + "-two")

        // Gone
        let lost = d.comparisons.count; d.compare(with: .only(Git.commits(root: dir, job: nil)!.first!)); until { d.isOneCommit && !d.isLoading }; script(dir, "g checkout -qf main; g branch -qD work second 2>/dev/null; g worktree prune; g branch -qD work second; g reflog expire --expire=now --all; g gc -q --prune=now"); d.gitChanged()
        until { d.comparison == .lastRead && !d.compareRemark.isEmpty }; check(d.comparison == .lastRead && d.compareRemark.hasPrefix("“Work” (") && d.compareRemark.hasSuffix("so this shows changes since you last read each file."), "a commit that is gone is said to be (\(d.compareRemark))"); until { d.comparisons.count < lost }; check(!d.comparisons.contains { $0.contains("branch") }, "and the choices follow the branch \(d.comparisons)")
        d.close()
    }
    inFolder("session-plain") { dir in
        put(dir + "/a.txt", "a\n"); let w = PlainWindow(), d = w.desk; w.open(folder: dir, file: "a.txt"); d.compare(with: .lastCommit); until { d.comparison == .lastCommit && !d.isLoading }
        check(d.noChanges == "This folder isn’t in a git repository, so there is no commit to compare with." && d.comparisons == ["Since you last read", "Since last commit"], "without a repository it says so (\(d.noChanges))")
        w.perform(.copyLink); until { d.notice != nil }; check(w.about == "This folder isn’t in a git repository, so there is nothing to link to", "also about links"); w.perform(.showHistory); until { d.quick.list.placeholder != "Looking for commits…" }; check(d.quick.list.placeholder == "No commits have changed this file", "and about the history"); d.close()
    }
}
