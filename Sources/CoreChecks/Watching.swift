import Foundation
@testable import ReaderCore

/// Changes that are easy to miss: other capitals, files made while a folder opens, and files that are never copied.
func checkWatching() {
    let fm = FileManager.default, dir = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/codelurk-watching-\(getpid())"
    func put(_ rel: String, _ text: String) {
        try! fm.createDirectory(atPath: ((dir + "/" + rel) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! text.write(toFile: dir + "/" + rel, atomically: false, encoding: .utf8)
    }
    func move(_ a: String, _ b: String) { _ = rename(dir + "/" + a, dir + "/" + b) }
    func date(_ rel: String, _ seconds: Int) { var t = [timeval(tv_sec: seconds, tv_usec: 0), timeval(tv_sec: seconds, tv_usec: 0)]; utimes(dir + "/" + rel, &t) }
    func open(_ body: (Workspace, _ changes: () -> [String: Change.Kind], _ files: () -> [String]) -> Void, whileOpening: () -> Void = {}) {
        let w = Workspace(root: dir)
        var changes: [String: Change.Kind] = [:], isReady = false
        w.onChange = { c, _ in changes = c.mapValues(\.kind) }
        w.start { isReady = true }; whileOpening()
        while !isReady { settle(0.01) }
        body(w, { changes }) { var list: [String]?; w.files { f, _ in list = f }; while list == nil { settle(0.005) }; return list! }
        w.stop(wait: true)
    }
    func until(_ name: String, _ c: () -> Bool) { let end = awake + 10; while !c(), awake < end { settle(0.02) }; check(c(), name) }

    put("Foo.ts", "1\n"); put("Comp/A.ts", "a\n"); put("Comp/B.ts", "b\n"); put(".env", "KEY=new\n"); put(".env.production", "KEY=old\n"); put(".env.local", "KEY=1\n"); date(".env.production", 1_600_000_000); date(".env.local", 4_000_000_000)
    open { w, changes, files in
        #if os(macOS)
        move("Foo.ts", "foo.ts"); move("Comp", "comp"); settle(0.6)
        check(changes().isEmpty && files().filter { !$0.hasPrefix(".") } == ["comp/A.ts", "comp/B.ts", "foo.ts"], "other capitals are a new name, not a change \(changes()) \(files())")
        move("foo.ts", "FOO.ts"); settle(0.4); move("FOO.ts", "Foo.ts"); settle(0.4)
        check(changes().isEmpty && files().contains("Foo.ts"), "also when the name is changed back \(files())")
        put("comp/A.ts", "edited\n"); until("an edit after such a rename is noticed") { changes() == ["comp/A.ts": .modified] }
        unlink(dir + "/Foo.ts"); unlink(dir + "/comp/A.ts"); until("and so are deletions \(changes())") { changes() == ["Foo.ts": .deleted, "comp/A.ts": .deleted] }
        #else
        // Capitals count here, so this moves the files.
        move("Foo.ts", "foo.ts"); move("Comp", "comp"); until("other capitals are another place") { changes() == ["comp/A.ts": .modified, "comp/B.ts": .modified, "foo.ts": .modified] }
        check(files().filter { !$0.hasPrefix(".") } == ["comp/A.ts", "comp/B.ts", "foo.ts"], "and only the new one is there")
        move("foo.ts", "Foo.ts"); until("moving it back undoes that") { changes() == ["comp/A.ts": .modified, "comp/B.ts": .modified] }
        unlink(dir + "/Foo.ts"); unlink(dir + "/comp/A.ts"); until("deletions are noticed, also after a move") { changes() == ["Foo.ts": .deleted, "Comp/A.ts": .deleted, "comp/B.ts": .modified] }
        #endif
        w.markAllRead(); until("which can be marked as read") { changes().isEmpty }

        check(changes()[".env.local"] == nil, "a secret file dated in the future is unchanged")
        put(".env.local", "KEY=2\n"); date(".env.local", 4_100_000_000); until("until it changes") { changes()[".env.local"] == .modified }
        w.markRead(".env.local", shown: Data("KEY=2\n".utf8)); until("and can be marked as read") { changes()[".env.local"] == nil }
        put(".env.local", "KEY=3\n"); until("then a new edit is noticed again") { changes()[".env.local"] == .modified }
        w.markRead(".env.local", shown: Data("KEY=2\n".utf8)); settle(0.3); check(changes()[".env.local"] == .modified, "an edit nobody saw isn’t marked as read")
        w.markAllRead(); until("mark all as read") { changes().isEmpty }
        unlink(dir + "/.env"); try! fm.copyItem(atPath: dir + "/.env.production", toPath: dir + "/.env"); until("a secret file replaced by an older one is noticed") { changes() == [".env": .modified] }
    }

    // Files made while the folder is being copied
    for i in 0..<12_000 { put("many/\(i / 200)/\(i).txt", "\(i)\n") }
    var made: [String] = []
    open({ _, changes, files in
        until("files made while a folder opens are listed") { let all = Set(files()); return made.allSatisfy(all.contains) }
        settle(0.3)
        let unread = changes().filter { $0.value != .added }
        check(unread.isEmpty, "and count as new, not as edited \(unread.prefix(3))")
    }) { for i in 0..<600 { let rel = "many/\(i % 60)/late\(i).txt"; put(rel, "late\n"); made.append(rel) } }

    // A huge old version
    try? fm.removeItem(atPath: dir + "/many"); put("big.log", String(repeating: "a line of the log\n", count: 1_300_000))
    open { w, changes, _ in
        put("big.log", "short\n"); until("a huge file that shrank is noticed") { changes()["big.log"] == .modified }
        var isRead: Bool?
        w.baseline("big.log") { if case .content = $0 { isRead = true } else { isRead = false } }
        until("its old version isn’t read into memory") { isRead == false }
    }
    put("q", "1\n"); put("r/s", "1\n")
    open { _, changes, _ in put("q", "2\n"); put("r/s", "2\n"); until("names with a single letter work as well") { changes() == ["q": .modified, "r/s": .modified] } }

    // Letting go of a folder without stopping it is a mistake. It may not end the program.
    weak var left: Workspace?; weak var watcher: AnyObject?
    do {
        let w = Workspace(root: dir); var isReady = false; w.start { isReady = true }; while !isReady { settle(0.01) }
        left = w; watcher = Mirror(reflecting: w).descendant("watcher", "some") as AnyObject?; check(watcher != nil, "an open folder is watched")
    }
    until("until somebody lets go of it") { left == nil && watcher == nil }
    for i in 0..<20 { put("q", "\(i)\n"); settle(0.03) }
    #if os(macOS)
    let queue = DispatchQueue(label: "codelurk.checks"); var seen = 0
    let make = { FolderWatcher([dir], on: queue) { _ in seen += 1 } }; weak var alone: FolderWatcher?; alone = make()
    put("q", "again\n"); until("one that nobody holds goes on until it is stopped") { queue.sync { seen > 0 } }
    queue.sync { alone?.stop() }; until("and is gone then") { alone == nil }
    #endif

    // When too much happens at once, the system only says where to look
    try? fm.removeItem(atPath: dir); put("repo/sub/a.txt", "0\n"); sh(dir + "/repo", "git init -q")
    for (root, git) in [(dir + "/repo", dir + "/repo/.git"), (dir + "/repo/sub", dir + "/repo/.git")] {
        let w = Workspace(root: root, watchesFolder: false), file = root.hasSuffix("sub") ? "a.txt" : "sub/a.txt"
        var changes: [String: Change.Kind] = [:], told = 0, isReady = false
        w.onChange = { c, _ in changes = c.mapValues(\.kind) }; w.onGitChange = { told += 1 }; w.start { isReady = true }; while !isReady { settle(0.01) }
        for place in [root, (dir as NSString).deletingLastPathComponent, "/"] {
            put("repo/sub/a.txt", "\(place) \(root)\n"); let was = told; w.queue.async { w.handle([(place, .lookInside)]) }
            until("lost events \(place == root ? "in the folder" : place == "/" ? "anywhere" : "around it"): the change is found, and git is asked again") { changes == [file: .modified] && told > was }
            w.markAllRead(); until("read") { changes.isEmpty }
        }
        for place in [git, git + "/refs"] { let was = told; w.queue.async { w.handle([(place, [.lookInside, .isFolder])]) }; until("lost events in git’s own folder: git is asked again") { told > was } }
        let was = told; w.queue.async { w.handle([(dir + "/other", .lookInside), (root + "/none", .lookInside)]) }; settle(0.2); check(told == was && changes.isEmpty, "lost events elsewhere change nothing")
        w.stop(wait: true)
    }
    check("x".parentFolder == "" && "x/y".parentFolder == "x" && "é/日/z.txt".parentFolder == "é/日" && "".parentFolder == "", "the folder of a path")
    try? fm.removeItem(atPath: dir)

    // Text
    func shown(_ bytes: [UInt8]) -> String { SourceText(data: Data(bytes)).map { String(decoding: $0.units, as: UTF16.self) } ?? "binary" }
    check(shown(Array("Grüße नेपाल 日本語 ".utf8) + [0xE9]) == "Grüße नेपाल 日本語 \u{FFFD}", "one damaged byte leaves the rest readable")
    check(shown(Array("日本語".utf8.dropLast())) == "日本\u{FFFD}", "a file cut inside a character")
    check(shown([0x47, 0x72, 0xFC, 0xDF, 0x65]) == "Grüße" && shown([0x61, 0xE9]) == "aé", "old Latin files still open")
    try! fm.createDirectory(atPath: sdir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: sdir) }
    for (query, text) in [("привет", "ПРИВЕТ"), ("über", "Über"), ("école", "ÉCOLE"), ("λόγος", "ΛΌΓΟΣ".replacingOccurrences(of: "Σ", with: "ς")), ("łódź", "ŁÓDŹ")] {
        check(find(query, ["a.txt": Data("x \(text) y\n".utf8)]).map(marked) == [text], "“\(query)” finds “\(text)”")
    }
    check(find("Über", ["a.txt": Data("über\nÜber\n".utf8)]).map(\.line) == [1], "a capital in the search still means that capital")
    let names = FuzzyIndex(["docs/re\u{301}sume\u{301}.md", "src/Übersicht.ts", "ПРИВЕТ.txt"])
    check(names.search("résumé").first == "docs/re\u{301}sume\u{301}.md" && names.search("resume").count == 1 && names.search("übers") == ["src/Übersicht.ts"] && names.search("привет").count == 1, "file names are found with any capitals and accents")

    // Many changed lines
    let old = (0..<3000).map { "line \($0)" }
    func rows(_ new: [String]) -> (added: Int, removed: Int, seconds: Double) {
        let start = Date(), r = LineDiff.rows(old: SourceText(old.joined(separator: "\n")), new: SourceText(new.joined(separator: "\n")))
        return (r.filter { $0.kind == .added }.count, r.filter { $0.kind == .removed }.count, Date().timeIntervalSince(start))
    }
    var new = old; new[10] = "edited"; new += (0..<1010).map { "more \($0)" }
    let one = rows(new), many = rows(old.enumerated().map { $0 % 5 == 0 && $0 < 2505 ? $1 + " renamed" : $1 })
    check(one.added == 1011 && one.removed == 1, "over 1,000 added lines don’t hide the edited one \(one)")
    check(many.added == 501 && many.removed == 501, "501 changed lines are only those lines \(many)")
}
