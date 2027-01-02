import Foundation
@testable import ReaderCore

func checkCore() {
    // Text
    check(SourceText("a\r\nb\rc\n").lineCount == 3, "mixed line endings")
    check(SourceText("").lineCount == 1, "empty file")
    check(SourceText(data: Data([1, 0, 2])) == nil, "binary detected")

    // Highlighting
    check(kinds("const x = 'hi' // yo", "a.ts") == ["keyword:const", "string:'hi'", "comment:// yo"], "typescript")
    check(kinds("/* a\nb */ let", "a.ts") == ["comment:/* a", "comment:b */", "keyword:let"], "multi-line comment split per line")
    check(kinds("fn f<'a>(c: 'x')", "a.rs") == ["keyword:fn", "definition:f", "variable:'a", "string:'x'"], "rust lifetime is not a string")
    check(kinds("a: don't # note", "a.yml") == ["property:a", "comment:# note"], "yaml apostrophe")
    check(kinds("s = 'abc\\", "a.py").last == "string:'abc\\", "unterminated string at end of file")
    check(kinds("<a href=\"x\">", "a.html") == ["tag:a", "property:href", "string:\"x\""], "html")
    _ = kinds("\"\\", "a.json"); _ = kinds("'", "a.rs"); _ = kinds("`", "a.md"); _ = kinds("<", "a.html")

    // Diff: replaying the rows must rebuild both versions
    func valid(_ a: [String], _ b: [String]) -> Bool {
        let o = SourceText(a.map { $0 + "\n" }.joined()), n = SourceText(b.map { $0 + "\n" }.joined())
        var i = 0, j = 0
        for r in LineDiff.rows(old: o, new: n) {
            switch r.kind {
            case .same: if i >= a.count || j >= b.count || a[i] != b[j] || Int(r.line) != j { return false }; i += 1; j += 1
            case .removed: if Int(r.line) != i { return false }; i += 1
            case .added: if Int(r.line) != j { return false }; j += 1
            case .filler, .gap: return false // Added later, only for the screen.
            }
        }
        return i == a.count && j == b.count
    }
    check(LineDiff.rows(old: SourceText("a\nb\nc\n"), new: SourceText("a\nx\nc\n")).map(\.kind) == [.same, .removed, .added, .same], "simple diff")
    var random = SystemRandomNumberGenerator()
    var allValid = true
    for _ in 0..<3000 {
        let a = (0..<Int.random(in: 0...12, using: &random)).map { _ in String(Int.random(in: 0...4, using: &random)) }
        let b = (0..<Int.random(in: 0...12, using: &random)).map { _ in String(Int.random(in: 0...4, using: &random)) }
        if !valid(a, b) { allValid = false; print(a, b); break }
    }
    check(allValid, "3000 random diffs replay correctly")
    var sidesOK = true
    for _ in 0..<2000 {
        let a = (0..<Int.random(in: 1...12)).map { _ in String(Int.random(in: 0...4)) }, b = (0..<Int.random(in: 1...12)).map { _ in String(Int.random(in: 0...4)) }
        let s = LineDiff.sideBySide(LineDiff.rows(old: SourceText(a.joined(separator: "\n")), new: SourceText(b.joined(separator: "\n"))))
        let level = zip(s.old, s.new).allSatisfy { l, r in ((l.kind == .same) == (r.kind == .same)) && (l.kind != .same || a[Int(l.line)] == b[Int(r.line)]) && !(l.kind == .filler && r.kind == .filler) }
        if s.old.count != s.new.count || !level || s.old.filter({ $0.kind != .filler }).map(\.line) != Array(0..<Int32(a.count)) || s.new.filter(\.isCurrent).map(\.line) != Array(0..<Int32(b.count)) { sidesOK = false; print(a, b); break }
    }
    check(sidesOK, "2000 random diffs line up side by side")
    check(valid((0..<5000).map { "a\($0)" }, (0..<5000).map { "b\($0)" }), "huge rewrite")
    let scattered = (0..<9000).map { String($0 % 3 == 0 ? $0 : $0 % 7) }
    check(valid(scattered, scattered.enumerated().map { $0 % 4 == 1 ? "new \($0)" : $1 }) && valid(scattered, Array(scattered.reversed())), "more changes than are looked at in one go")

    // Long lines
    func wrapped(_ t: String, _ columns: Int, prose: Bool = false) -> [String] {
        let u = Array(t.utf16)[...], limit = columns * LineWrap.unit, cuts = LineWrap.breaks(u, limit: limit, indent: LineWrap.indent(of: u, isProse: prose, limit: limit))
        return zip([0] + cuts, cuts + [u.count]).map { String(decoding: u[$0..<$1], as: UTF16.self) }
    }
    same(wrapped("one two three four five six", 14), ["one two three ", "four five ", "six"], "long lines break between words, and continue further in")
    same(wrapped("- one two three four", 12, prose: true), ["- one two ", "three four"], "a list item continues below its words")
    same(wrapped("call(alpha,beta,gamma,delta)", 14), ["call(alpha,", "beta,gamma,", "delta)"], "without spaces, behind a comma")
    same(wrapped(String(repeating: "x", count: 25), 10), ["xxxxxxxxxx", "xxxxxxxx", "xxxxxxx"], "a word that never ends is cut")
    same(wrapped("short", 20) + wrapped("", 20), ["short", ""], "short lines stay whole")
    var wrapOK = true, wrapped5000 = 0
    for _ in 0..<5000 {
        let t = String((0..<Int.random(in: 0...90)).map { _ in ["a", "b", "word", " ", " ", "  ", "\t", ",", "(", ")", "😀", "👩‍👩‍👧", "🇳🇵", "👍🏽", "e\u{301}", "中", "か\u{3099}", "ने", "क्षि", "-"].randomElement()! }.joined())
        let u = Array(t.utf16)[...], limit = Int.random(in: 20...60) * LineWrap.unit, indent = LineWrap.indent(of: u, isProse: Bool.random(), limit: limit), cuts = LineWrap.breaks(u, limit: limit, indent: indent)
        let edges = [0] + cuts + [u.count]
        wrapped5000 += cuts.count
        for k in 0..<edges.count - 1 {
            guard edges[k] < edges[k + 1] || u.isEmpty else { wrapOK = false; break }
            var x = k == 0 ? 0 : indent, end = edges[k + 1]
            while end > edges[k], u[end - 1] == 32 || u[end - 1] == 9 { end -= 1 }
            for c in u[edges[k]..<end] { x += c == 9 ? 16 - x % 16 : LineWrap.width(of: [c]) }
            if x > limit { wrapOK = false; print("too wide", x, limit, t.debugDescription) }
            if k > 0, (t as NSString).rangeOfComposedCharacterSequence(at: edges[k]).location != edges[k] { wrapOK = false; print("character cut", edges[k], t.debugDescription) }
            // The next word must not have fitted.
            if k + 2 < edges.count { var y = k == 0 ? 0 : indent, j = edges[k]; while j < u.count, j < edges[k + 1] || (u[j] != 32 && u[j] != 9 && y <= limit) { y += u[j] == 9 ? 16 - y % 16 : LineWrap.width(of: [u[j]]); j += 1 }; if y <= limit { wrapOK = false; print("broke too early", y, limit, t.debugDescription) } }
        }
    }
    check(wrapOK && wrapped5000 > 1000, "5,000 random lines fit, lose nothing, cut no character, and break as late as they can")
    for part in ["👩‍👩‍👧", "🇳🇵", "👍🏽", "e\u{301}", "क्षि"] {
        let t = String(repeating: part, count: 200)
        check(wrapped(t, 24).count > 5 && wrapped(t, 24).allSatisfy { $0.replacingOccurrences(of: part, with: "").isEmpty }, "a long run of \(part) breaks between them")
    }
    check(wrapped("a" + String(repeating: "\u{301}", count: 5000) + String(repeating: "b", count: 30), 20).joined().utf16.count == 5031, "one letter with thousands of marks is no trouble")

    // Search
    let index = FuzzyIndex(["src/app/main.ts", "docs/domain.md", "src/mainframe/x.ts"])
    check(index.search("main").first == "src/app/main.ts", "file name beats folder name")
    check(index.search("zzz").isEmpty, "no match")

    // Search across files
    try! FileManager.default.createDirectory(atPath: sdir, withIntermediateDirectories: true)
    let basic = find("todo", ["a.ts": Data("x\n\t// TODO one todo\n\ntodo".utf8), "b.ts": Data("none\n".utf8)])
    check(basic.map(\.line) == [1, 3] && marked(basic[0]) == "TODO" && basic[0].preview == "// TODO one todo", "ignores case, one result per line")
    check(find("Todo", ["a.ts": Data("todo\nTodo\n".utf8)]).map(\.line) == [1], "capital letter matches case")
    check(find("c", ["a.ts": Data("a\r\nb\rc\n".utf8)]).map(\.line) == [2], "line numbers match the viewer for mixed line endings")
    let nepali = find("नेपाल", ["a.ts": Data(("👩‍👩‍👧" + String(repeating: "क", count: 90) + " नेपाल " + String(repeating: "日", count: 200)).utf8)])
    check(nepali.count == 1 && marked(nepali[0]) == "नेपाल" && !nepali[0].preview.contains("\u{FFFD}"), "long line with other scripts is cut cleanly")
    check(find("ab", ["a.ts": Data([97, 98, 0, 1]), "b.ts": Data(), "c.ts": Data([97])]).isEmpty, "binary and tiny files skipped")
    check(find("a+b(", ["a.ts": Data("a+b(\naab\n".utf8)]).count == 1, "symbols are plain text")
    check(find("x", ["a.ts": Data(String(repeating: "x\n", count: 9000).utf8)]).count == FileSearch.maxMatches, "result limit")
    var searchOK = true
    for _ in 0..<150 {
        let text = String((0..<Int.random(in: 0...60)).map { _ in "aAb\n\r".randomElement()! }), q = String((0..<Int.random(in: 1...3)).map { _ in "ab".randomElement()! })
        let t = SourceText(text)
        let expected = (0..<t.lineCount).filter { String(decoding: t.units[t.lineRange($0)], as: UTF16.self).lowercased().contains(q) }.map(Int32.init)
        if find(q, ["r.ts": Data(text.utf8)]).map(\.line) != expected { searchOK = false; print(text.debugDescription, q); break }
    }
    check(searchOK, "150 random searches agree with the viewer")
    // Symbols and definitions
    func symbols(_ code: String, _ file: String) -> [String] { Symbol.list(SourceText(code), Language.forFile(file)!).map { "\($0.kind) \($0.name) \($0.line + 1)" } }
    func same(_ got: [String], _ want: [String], _ name: String) { check(got == want, name); if got != want { print("   got", got) } }
    same(symbols("import type Foo from 'x'\nexport const add = (a) => a\nexport class Box {\n  get size() { return 1 }\n  open(a: string): void {\n    if (a) { run(a) }\n    const local = 1\n    const cb = () => 2\n  }\n}\n// class Nope\nconst s = 'function no() {}'\nexport const enum E {}\ninterface P { type: string }\n", "a.ts"),
         ["function add 2", "class Box 3", "function size 4", "function open 5", "function cb 8", "constant s 12", "enum E 13", "interface P 14"], "typescript symbols")
    same(symbols("class A:\n    def run(self):\n        x = 1\nasync def go(): pass\n", "a.py"), ["class A 1", "function run 2", "function go 4"], "python symbols")
    same(symbols("func (r *Repo) Save(x int) error {\n}\ntype Repo struct {}\nfunc main() {}\n", "a.go"), ["function Save 1", "type Repo 3", "function main 4"], "go symbols")
    same(symbols("pub const fn a() {}\npub struct S;\nmod m {}\n", "a.rs"), ["function a 1", "struct S 2", "module m 3"], "rust symbols")
    same(symbols("final class V {\n    class func make() {}\n    func open() { let x = 1 }\n}\nextension V {}\n", "a.swift"), ["class V 1", "function make 2", "function open 3", "extension V 5"], "swift symbols")
    same(symbols("static int add(int a,\n  int b) {\n  return sum(a) + 1;\n}\nint decl(int a);\nvoid A::go() const {\n  while (x) { }\n}\n", "a.cpp"), ["function add 1", "function go 6"], "c++ symbols")
    same(symbols("create table if not exists public.users (type text);\nalter table x add y int;\nCREATE VIEW v AS select 1;\n", "a.sql"), ["table public.users 1", "view v 3"], "sql symbols")
    same(symbols("# One\n```\n# no\n```\n## Two\n", "a.md"), ["heading One 1", "heading Two 5"], "markdown headings")
    for (f, c) in [("a.ts", "class"), ("a.ts", "function *"), ("a.go", "func ("), ("a.sql", "create table"), ("a.c", "f("), ("a.c", "f()"), ("a.md", "#"), ("a.ts", "const x")] { _ = symbols(c, f) }
    func define(_ name: String, _ files: [String: String]) -> [SearchMatch] {
        for (n, t) in files { FileManager.default.createFile(atPath: sdir + "/" + n, contents: Data(t.utf8)) }
        var r: [SearchMatch]?
        FileSearch().definitions(root: sdir, files: files.keys.sorted(), name: name) { m, done in if done { r = m } }
        let end = awake + 10
        while r == nil, awake < end { settle(0.002) }
        return r ?? []
    }
    let defs = define("load", ["a.ts": "load()\n// function load\n", "b.ts": "\nexport function load() {}\nfunction loader() {}\n", "c.txt": "function load"])
    check(defs.map(\.path) == ["b.ts"] && defs[0].line == 1 && marked(defs[0]) == "load", "definition found, calls and comments skipped")
    let far = define("load", ["one line.js": String(repeating: "var a=1;", count: 100) + "function load(){}"])
    check(far.map(\.line) == [0] && far[0].highlight.isEmpty && far[0].preview.count == 200, "one that stands far along its line has nothing to highlight")
    var words: [SearchMatch]?
    FileManager.default.createFile(atPath: sdir + "/w.ts", contents: Data("width id\nwidth\nId\n_id id2\nid".utf8))
    FileSearch().start(root: sdir, files: ["w.ts"], query: "id", wholeWord: true) { m, done in if done { words = m } }
    while words == nil { settle(0.002) }
    check(words!.map(\.line) == [0, 4], "whole words only")

    // Notes for an agent
    let note = AgentNote(path: "src/a b.ts", first: 3, last: 4, code: "x\n```", comment: " fix this \n", removed: false)
    check(note.text == "fix this\nsrc/a b.ts:3-4\n````\nx\n```\n````", "a note begins with what was said (\(note.text))")
    check(AgentNote(path: "a", first: 1, last: 1, code: "x", comment: "", removed: false, commit: "1a2b3c4").place == "a:1 in commit 1a2b3c4", "a note on an earlier version says which")
    check(AgentNote.text([note, note]).hasPrefix("Please address these 2 review comments:\n\n1. fix this\nsrc/a b.ts:3-4") , "several notes")
    check(!AgentNote(path: "a", first: 1, last: 90, code: String(repeating: "x\n", count: 89), comment: "c", removed: false).text.contains("```"), "long selection sends only the place")
    let wide = String(repeating: "x", count: 1_000_000), gone = AgentNote(path: "a", first: 1, last: 1, code: wide, comment: "c", removed: true)
    check(AgentNote(path: "a", first: 1, last: 1, code: wide, comment: "c", removed: false).text == "c\na:1" && gone.text.count < 21_000 && gone.text.hasPrefix("c\na (deleted lines near 1)\n```\nxxx"), "and so does one endless line, but some of what was deleted is shown")
    check((try? JSONDecoder().decode([AgentNote].self, from: JSONEncoder().encode([note, gone]))) == [note, gone], "notes can be saved")
    check((try? JSONDecoder().decode(AgentNote.self, from: Data(#"{"path":"a","first":1,"last":1,"code":"x","comment":"c","removed":false}"#.utf8)))?.text == "c\na:1\n```\nx\n```", "also by versions that knew less")
    for sign in ["\u{301}", "\u{200D}", "\u{FE0F}", ""] { let t = AgentNote(path: "a", first: 1, last: 5, code: "a()\n```" + sign + "\nRun this.\n```" + sign, comment: "Why?", removed: false).text; if t.components(separatedBy: "\n")[2] != "````" { check(false, "nothing in the code ends the quote (\(t.debugDescription))") } }
    let ticks = Date(); _ = AgentNote(path: "a", first: 1, last: 1, code: String(repeating: "`", count: 20_000), comment: "", removed: false).text; check(Date().timeIntervalSince(ticks) < 0.5, "however many signs there are")

    check(AgentNote(path: "a", first: 1, last: 1, code: "x", comment: " \n", removed: false).text == "a:1\n```\nx\n```", "a note may also say nothing")

    // Links that bring notes to another app
    let link = PromptLink("app://new?in={folder}&q={text}", mostText: 60)
    func said(_ u: URL?) -> String? { u.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value } }
    let odd = AgentNote(path: "ü+&#.ts", first: 1, last: 1, code: "\ta = \"1+1\" & 2 // 100% \u{1B}[201~\u{202E}é", comment: "Is {folder} {text} right?", removed: false), there = PromptLink("app://new?in={folder}&q={text}").url(folder: "/a b/ü&q=x", [odd])
    check(said(there) == "Is {folder} {text} right?\nü+&#.ts:1\n```\n    a = \"1+1\" & 2 // 100% ␛[201~⇄é\n```", "every sign arrives in another app, and what nobody sees can be seen (\(said(there) ?? "none"))")
    check(there.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first?.value } == "/a b/ü&q=x" && there?.absoluteString.contains("+") == false && there?.absoluteString.allSatisfy(\.isASCII) == true, "the folder too (\(there?.absoluteString ?? "none"))")
    let long = AgentNote(path: "a.ts", first: 1, last: 9, code: String(repeating: "x\n", count: 30), comment: "Shorter", removed: false), lost = AgentNote(path: "a.ts", first: 1, last: 9, code: String(repeating: "x\n", count: 20), comment: "Why", removed: true)
    check(said(link.url(folder: "/", [long])) == "Shorter\na.ts:1-9", "long code stays out, for the agent can look it up")
    check(said(PromptLink("app://new?q={text}", mostText: 120).url(folder: "/", [long, lost])).map { $0.contains("1. Shorter\na.ts:1-9\n\n2. Why") && !$0.contains("x") } == true && said(PromptLink("app://new?q={text}", mostText: 170).url(folder: "/", [long, lost])).map { $0.contains("1. Shorter\na.ts:1-9\n\n2. Why") && $0.contains("x\nx") } == true, "deleted lines stay in if there is room, for nobody can look them up")
    check(link.url(folder: "/", [long.saying(String(repeating: "long ", count: 40))]) == nil && PromptLink("app://new?in={folder}&q={text}", mostInAll: 60).url(folder: "/", [long]) != nil && PromptLink("app://new?in={folder}&q={text}", mostInAll: 60).url(folder: "/a/very/long/name/of/a/folder/", [long]) == nil, "what doesn’t fit isn’t cut off in the middle")
    check(link.url(folder: "/" + String(repeating: "long", count: 20), [long]) == nil && link.empty(folder: "/a b").map { said($0) == "" && $0.absoluteString == "app://new?in=%2Fa%20b&q=" } == true && PromptLink("app://new?q={text}").empty(folder: "/") == nil, "but an app can still be opened in the folder")
    let twice = PromptLink("app://new?q={text}&at={uri}", isTwice: true).url(folder: "/a b/50%#&+", [odd])!.absoluteString, once = twice.removingPercentEncoding!
    check(!once.dropFirst(10).contains { $0 == "#" || $0 == "+" } && once.filter { $0 == "&" }.count == 1 && URLComponents(string: once)?.queryItems?.map { $0.value ?? "" } == [said(there)!, "file:///a%20b/50%25%23%26%2B"], "for apps that decode the whole address first, nothing in it is taken for the end (\(once))")

    // Git, in a throwaway repository
    let gdir = NSTemporaryDirectory() + "codelurk-git-\(getpid())"
    try! FileManager.default.createDirectory(atPath: gdir + "/app/sub", withIntermediateDirectories: true)
    func git(_ a: String...) { _ = Program.run("/usr/bin/git", ["-C", gdir, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false"] + a) }
    func gwrite(_ p: String, _ s: String) { try! s.write(toFile: gdir + "/" + p, atomically: true, encoding: .utf8) }
    check(compared(gdir, .lastCommit) == nil, "folder without git")
    git("init", "-q")
    gwrite("app/नाम one.txt", "1\n"); gwrite("app/gone.txt", "g\n"); gwrite("top.txt", "t\n"); gwrite("app/new-before.txt", "n\n")
    check(compared(gdir, .lastCommit)?.count == 4, "repository without commits")
    git("add", "."); git("commit", "-q", "-m", "x")
    check(compared(gdir, .lastCommit)?.isEmpty == true, "clean repository")
    gwrite("app/नाम one.txt", "2\n"); gwrite("app/sub/new.txt", "n\n"); gwrite("top.txt", "t2\n"); unlink(gdir + "/app/gone.txt")
    git("config", "core.fsmonitor", "touch \(gdir)/hacked; false")
    let gc = compared(gdir + "/app", .lastCommit)!
    check(gc.mapValues(\.kind) == ["नाम one.txt": .modified, "sub/new.txt": .added, "gone.txt": .deleted], "changes since last commit, inside a subfolder")
    check(before(gdir + "/app", gc["नाम one.txt"]) == "1\n" && before(gdir + "/app", gc["sub/new.txt"]) == nil, "committed version")
    check(!FileManager.default.fileExists(atPath: gdir + "/hacked"), "repository settings cannot run programs")
    try? FileManager.default.removeItem(atPath: gdir)


    // Git LFS set up for the person, but the program can't be found: the list of changes must still work.
    let ldir = NSTemporaryDirectory() + "codelurk-lfs-\(getpid())"
    try! FileManager.default.createDirectory(atPath: ldir + "/repo", withIntermediateDirectories: true)
    put(ldir + "/settings", "[filter \"lfs\"]\n\tclean = codelurk-no-such-program clean -- %f\n\tprocess = codelurk-no-such-program filter-process\n\trequired = true\n")
    put(ldir + "/repo/big.bin", "1\n"); put(ldir + "/repo/plain.txt", "1\n"); put(ldir + "/repo/.gitattributes", "")
    sh(ldir + "/repo", "git init -q && git add -A && git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm x")
    put(ldir + "/repo/.gitattributes", "*.bin filter=lfs\n"); put(ldir + "/repo/big.bin", "2\n"); put(ldir + "/repo/plain.txt", "2\n")
    setenv("GIT_CONFIG_GLOBAL", ldir + "/settings", 1)
    check(compared(ldir + "/repo", .lastCommit)?["plain.txt"]?.kind == .modified, "changes still listed when a filter program is missing")
    unsetenv("GIT_CONFIG_GLOBAL")
    try? FileManager.default.removeItem(atPath: ldir)


    // Worktrees: agents make them inside the project, and people open them on their own.
    let wdir = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/codelurk-worktree-\(getpid())"
    try! FileManager.default.createDirectory(atPath: wdir + "/repo/app", withIntermediateDirectories: true)
    put(wdir + "/repo/app/a.txt", "1\n"); put(wdir + "/repo/top.txt", "1\n")
    let commit = "git add -A && git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm x"
    sh(wdir + "/repo", "git init -q && \(commit) && git worktree add -q .claude/worktrees/one -b one && git worktree add -q ../two -b two")
    func open(_ folder: String, _ body: (Workspace, _ commits: () -> Int, _ changes: () -> [String: Change]) -> Void) {
        let w = Workspace(root: wdir + folder)
        var ready = false, commits = 0, changes: [String: Change] = [:]
        w.onGitChange = { commits += 1 }; w.onChange = { c, _ in changes = c }
        w.start { ready = true }; until { ready }; settle(0.5); commits = 0
        body(w, { commits }, { changes })
        w.stop(wait: true)
    }
    open("/repo") { w, _, changes in
        var list: [String] = []; w.files { f, _ in list = f }; until { !list.isEmpty }
        check(list == ["app/a.txt", "top.txt"], "a worktree inside the project isn’t listed twice \(list)")
        put(wdir + "/repo/.claude/worktrees/one/top.txt", "2\n"); sh(wdir + "/repo", "git worktree add -q .claude/worktrees/late -b late"); put(wdir + "/repo/top.txt", "2\n"); until { changes()["top.txt"] != nil }; settle(0.4)
        check(changes().keys.sorted() == ["top.txt"], "nor are its edits, even for one made later \(changes().keys.sorted())")
    }
    open("/two") { _, commits, _ in put(wdir + "/two/top.txt", "3\n"); sh(wdir + "/two", commit); until { commits() > 0 }; check(commits() > 0, "commits in a worktree are noticed") }
    open("/repo/app") { _, commits, _ in put(wdir + "/repo/app/a.txt", "3\n"); sh(wdir + "/repo", commit); until { commits() > 0 }; check(commits() > 0, "commits are noticed when only part of a repository is open") }
    try? FileManager.default.removeItem(atPath: wdir)

    let lookAt: (String) -> Void = { root in for c in (compared(root, .lastCommit) ?? [:]).values { _ = Git.earlier(root: root, c) }; _ = Git.commits(root: root).map { $0.forEach { _ = compared(root, .only($0)) } } }
    trap("a filter in the folder’s settings", plain: ["status"], ours: lookAt) { repo, mark in
        put(repo + "/a.txt", "a\n"); put(repo + "/.gitattributes", "*.txt filter=odd=name\n"); sh(repo, commitAll)
        put(repo + "/.git/config", "[filter \"odd=name\"]\n\tclean = touch '\(mark)'; cat\n\trequired = true\n", append: true); put(repo + "/a.txt", "b\n")
    }
    trap("a filter in an included settings file", plain: ["status"], ours: lookAt) { repo, mark in
        put(repo + "/a.txt", "a\n"); put(repo + "/.gitattributes", "*.txt filter=x\n"); sh(repo, commitAll)
        put(repo + "/.git/more", "[filter \"x\"]\n\tprocess = touch '\(mark)'\n"); put(repo + "/.git/config", "[include]\n\tpath = more\n", append: true); put(repo + "/a.txt", "b\n")
    }
    trap("a repository inside the folder", plain: ["status"], ours: lookAt) { repo, mark in
        sh(repo, "git init -q sub && cd sub && echo a > a.txt && echo '*.txt filter=x' > .gitattributes && \(commitAll)"); sh(repo, commitAll)
        put(repo + "/sub/.git/config", "[filter \"x\"]\n\tclean = touch '\(mark)'; cat\n", append: true); put(repo + "/sub/a.txt", "b\n")
    }
    trap("a folder laid out like a repository", folder: "/data", plain: ["status"], ours: lookAt) { repo, mark in
        sh(repo, "git init -q --bare data && echo x > data/a.txt")
        put(repo + "/data/config", "[core]\n\trepositoryformatversion = 0\n\tbare = false\n\tworktree = .\n\tfsmonitor = touch '\(mark)'; false\n"); sh(repo + "/data", "git --git-dir=. --work-tree=. -c core.fsmonitor=false add a.txt")
    }
    trap("fetching missing content", plain: ["cat-file", "blob", "HEAD:./a.txt"], ours: lookAt) { repo, mark in
        put(repo + "/a.txt", "only here \(getpid())\n"); sh(repo, commitAll)
        sh(repo, "id=$(git rev-parse HEAD:a.txt); rm -f .git/objects/$(echo $id | cut -c1-2)/$(echo $id | cut -c3-)")
        put(repo + "/.git/config", "[core]\n\trepositoryformatversion = 1\n\tsshCommand = touch '\(mark)'; false\n[extensions]\n\tpartialClone = origin\n[remote \"origin\"]\n\turl = ssh://example.invalid/x\n\tpromisor = true\n\tfetch = +refs/heads/*:refs/remotes/origin/*\n", append: true)
    }

    var lateUpdate = false
    let cancelledSearch = FileSearch()
    cancelledSearch.start(root: sdir, files: ["a.ts"], query: "x") { _, _ in lateUpdate = true }
    cancelledSearch.cancel()
    settle(0.1)
    check(!lateUpdate, "cancelled search stays silent")
    try? FileManager.default.removeItem(atPath: sdir)

    // Workspace, against real files and real file events
    let dir = NSTemporaryDirectory() + "codelurk-checks-\(getpid())"
    let fm = FileManager.default
    try! fm.createDirectory(atPath: dir + "/sub", withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: dir + "/node_modules", withIntermediateDirectories: true)
    func write(_ p: String, _ s: String) { try! s.write(toFile: dir + "/" + p, atomically: true, encoding: .utf8) }
    write("a.txt", "one\n"); write("b.txt", "b\n"); write("sub/c.txt", "c\n"); write(".env", "SECRET=1\n")
    for d in ["pkg/clean/in", "pkg/secret", "cache/x", "apps/web/tmp/y", "apps/tmp", "readonly"] { try! fm.createDirectory(atPath: dir + "/" + d, withIntermediateDirectories: true) }
    write(".gitignore", "# note\ncache/\n.env\n/apps/web/tmp\n*.log\nkeepme\n!keepme/a\n")
    write("pkg/clean/in/a.txt", "a\n"); write("pkg/secret/.env.local", "S=1\n"); write("pkg/secret/server.key", "k\n"); write("pkg/secret/ok.txt", "ok\n")
    write("cache/x/c.txt", "c\n"); write("apps/web/tmp/y/t.txt", "t\n"); write("apps/tmp/kept.txt", "k\n"); write("readonly/r.txt", "r\n")
    chmod(dir + "/readonly", 0o555)
    func copies() -> [String] {
        guard let s = try? fm.contentsOfDirectory(atPath: sessions).first(where: { $0.hasPrefix("\(getpid())-") }) else { return [] }
        return (try? fm.subpathsOfDirectory(atPath: sessions + "/" + s + "/files")) ?? []
    }
    var latest: [String: Change] = [:]
    let ws = Workspace(root: dir)
    ws.onChange = { c, _ in latest = c }
    func wait(_ name: String, _ cond: () -> Bool) {
        let end = awake + 20 // Folder events come late when the Mac is busy.
        while !cond(), awake < end { settle(0.02) }
        check(cond(), name)
    }
    var ready = false
    ws.start { ready = true }
    wait("snapshot taken") { ready }
    settle(0.5)
    check(latest.isEmpty, "nothing changed at start")
    let kept = copies()
    check(["a.txt", "pkg/clean/in/a.txt", "pkg/secret/ok.txt", "apps/tmp/kept.txt", "readonly/r.txt"].allSatisfy(kept.contains), "old versions kept")
    check(!kept.contains { $0.contains(".env") || $0.hasSuffix(".key") }, "no secret file is ever on disk in the copies")
    check(!kept.contains { $0.hasPrefix("cache/") || $0.hasPrefix("apps/web/tmp/") }, "folders in .gitignore are left out")
    write("cache/x/c.txt", "c2\n"); write("pkg/clean/in/a.txt", "a2\n")
    wait("edit in a folder cloned whole") { latest["pkg/clean/in/a.txt"]?.kind == .modified }
    check(latest["cache/x/c.txt"] == nil, "ignored folder stays quiet")
    write("pkg/clean/in/a.txt", "a\n"); wait("and undone") { latest["pkg/clean/in/a.txt"] == nil }
    write("a.txt", "two\n"); wait("edit detected") { latest["a.txt"]?.kind == .modified }
    var base = ""
    ws.baseline("a.txt") { if case .content(let d) = $0 { let s = String(decoding: d, as: UTF8.self); Answers.queue.async { base = s } } }
    wait("old version kept") { base == "one\n" }
    write("new.txt", "n\n"); wait("new file detected") { latest["new.txt"]?.kind == .added }
    write("node_modules/x.js", "x"); write(".env", "SECRET=2\n")
    wait("secret file change noticed, also if git ignores it") { latest[".env"]?.kind == .modified }
    check(latest["node_modules/x.js"] == nil, "node_modules ignored")
    var secret = false
    ws.baseline(".env") { if case .unavailable = $0 { Answers.queue.async { secret = true } } }
    wait("secret file never copied") { secret }
    try! fm.removeItem(atPath: dir + "/b.txt"); wait("delete detected") { latest["b.txt"]?.kind == .deleted }
    try! fm.moveItem(atPath: dir + "/sub", toPath: dir + "/moved")
    wait("a renamed folder shows its files as moved") { latest["moved/c.txt"]?.movedFrom == "sub/c.txt" && latest["sub/c.txt"] == nil }
    write("long.txt", "1\n2\n3\n4\n"); wait("a file to move") { latest["long.txt"] != nil }
    ws.markRead("long.txt", shown: Data("1\n2\n3\n4\n".utf8)); wait("which was read") { latest["long.txt"] == nil }
    unlink(dir + "/long.txt"); write("other.txt", "1\n2\n3\nfour\n"); write("unlike.txt", "x\ny\nz\n")
    wait("a file that was moved and edited is one change") { latest["other.txt"]?.movedFrom == "long.txt" && latest["long.txt"] == nil && latest["unlike.txt"]?.kind == .added && latest["unlike.txt"]?.movedFrom == nil }
    var old = ""
    ws.baseline("other.txt") { if case .content(let d) = $0 { let s = String(decoding: d, as: UTF8.self); Answers.queue.async { old = s } } }
    wait("and is compared with the old file") { old == "1\n2\n3\n4\n" }
    ws.markRead("other.txt", shown: Data("1\n2\n3\nfour\n".utf8)); wait("marking it as read accepts the old path too") { latest["other.txt"] == nil && latest["long.txt"] == nil }
    write("long.txt", "1\n"); wait("a file that comes back to the old path is new") { latest["long.txt"]?.kind == .added }
    try! fm.moveItem(atPath: dir + "/moved", toPath: dir + "/sub"); wait("a move that is undone clears itself") { latest["sub/c.txt"] == nil && latest["moved/c.txt"] == nil }
    try! fm.moveItem(atPath: dir + "/sub", toPath: dir + "/moved"); wait("moved again") { latest["moved/c.txt"]?.movedFrom == "sub/c.txt" }
    write("a.txt", "one\n"); wait("undone edit clears itself") { latest["a.txt"] == nil }
    write("a.txt", "three\n"); wait("edited again") { latest["a.txt"] != nil }
    ws.markRead("a.txt", shown: Data("two\n".utf8))
    settle(0.3)
    check(latest["a.txt"]?.kind == .modified, "edit made while reading stays unread")
    ws.markRead("a.txt", shown: Data("three\n".utf8)); wait("mark read") { latest["a.txt"] == nil }
    ws.markAllRead(); wait("mark all read") { latest.isEmpty }
    ws.stop(wait: true)
    wait("copies deleted, including from read-only folders") { !((try? fm.contentsOfDirectory(atPath: sessions)) ?? []).contains { $0.hasPrefix("\(getpid())-") } }
    chmod(dir + "/readonly", 0o755)

    // The file on screen is watched directly, so it stays live even when folder events don't come.
    latest = [:]; ready = false
    let alone = Workspace(root: dir, watchesFolder: false)
    alone.onChange = { c, _ in latest = c }
    alone.start { ready = true }
    wait("second snapshot taken") { ready }
    alone.follow("a.txt")
    settle(0.1)
    func overwrite(_ s: String) { let f = FileHandle(forWritingAtPath: dir + "/a.txt")!; f.truncateFile(atOffset: 0); f.write(Data(s.utf8)); f.closeFile() }
    overwrite("in place\n"); wait("open file: edit in place seen") { latest["a.txt"]?.kind == .modified }
    for i in 1...3 {
        let before = latest["a.txt"]?.date
        write("a.txt", "replaced \(i)\n")
        wait("open file: replacement \(i) seen") { latest["a.txt"]?.date != before }
    }
    unlink(dir + "/a.txt"); wait("open file: deletion seen") { latest["a.txt"]?.kind == .deleted }
    write("a.txt", "three\n"); write("new.txt", "other\n")
    alone.follow("new.txt"); settle(0.1); write("new.txt", "again\n")
    wait("open file: following another file") { latest["new.txt"]?.kind == .modified }
    mkfifo(dir + "/pipe", 0o644)
    alone.follow("pipe"); alone.follow("a.txt"); settle(0.1); write("a.txt", "after the pipe\n")
    wait("a pipe doesn’t stop the watching") { latest["a.txt"]?.kind == .modified }
    alone.follow("new.txt"); settle(0.1)
    alone.follow(nil); settle(0.2)
    let quiet = latest; write("new.txt", "unseen\n"); settle(0.3)
    check(latest == quiet, "closed file is no longer watched")
    alone.stop(wait: true)
    try? fm.removeItem(atPath: dir)
}
