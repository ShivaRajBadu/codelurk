import Foundation
@testable import ReaderCore

// What the app still knows after it was closed. --memory --random does more rounds.

private let files = FileManager.default

/// A folder that is open, as in a window.
final class Session {
    let w: Workspace
    private(set) var changes: [String: Change] = [:], returned: Int?, ready = false
    var troubles: [Workspace.Trouble?] = []
    /// - Parameter starts: Otherwise the check does that itself, for example while it does something else.
    init(_ root: String, remembers: Bool = true, starts: Bool = true) {
        w = Workspace(root: root, remembers: remembers)
        w.onChange = { [weak self] c, _ in self?.changes = c }
        w.onReturn = { [weak self] in self?.returned = $0 }
        w.onTrouble = { [weak self] in self?.troubles.append($0) }
        if !starts { return }
        w.start { [weak self] in self?.ready = true }
        until { ready }
    }
    /// Twice, as happens when the last window closes and the app quits.
    func close() { w.stop(wait: true); w.stop(wait: true) }
    /// Each path with what happened to it, such as "a.txt modified". A moved file says where it was.
    var list: [String] { changes.map { "\($0.key) \($0.value.movedFrom.map { "was \($0)" } ?? "\($0.value.kind)")" }.sorted() }
    /// What was read last. Nil if there is nothing to compare with.
    func before(_ rel: String) -> String? {
        var answer: Workspace.Baseline?; let lock = NSLock()
        w.baseline(rel) { b in lock.lock(); answer = b; lock.unlock() }
        until { lock.lock(); defer { lock.unlock() }; return answer != nil }
        if case .content(let d) = answer! { return String(decoding: d, as: UTF8.self) }
        return nil
    }
    var all: [String] { var out: [String]?; w.files { f, _ in out = f }; until { out != nil }; return out! }
}

func checkMemory(random: Bool) {
    let temporary = NSTemporaryDirectory(), home = String(cString: realpath(temporary, nil)) + "/codelurk-memory-\(getpid())", place = home + "/kept", p = home + "/project"
    FolderMemory.place = place
    defer { FolderMemory.place = nil; try? files.removeItem(atPath: home) }
    func put(_ rel: String, _ s: String) { try? files.createDirectory(atPath: ((p + "/" + rel) as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! s.write(toFile: p + "/" + rel, atomically: true, encoding: .utf8) }
    func delete(_ rel: String) { try! files.removeItem(atPath: p + "/" + rel) }
    func move(_ a: String, _ b: String) { check(rename(p + "/" + a, p + "/" + b) == 0, "moved \(a)") }
    func kept() -> [String] { ((try? files.contentsOfDirectory(atPath: place)) ?? []).flatMap { f in ((try? files.subpathsOfDirectory(atPath: place + "/\(f)/files")) ?? []) }.sorted() }
    let long = (1...30).map { "line \($0)\n" }.joined()

    // Opened for the first time, and again
    put("a.txt", "a\n"); put("b.txt", "b\n"); put("sub/c.txt", "c\n"); put("sub/deep/d.txt", long); put(".env", "SECRET=1\n"); put("sub/server.key", "k\n"); put("node_modules/x.js", "x\n"); symlink("a.txt", p + "/link")
    var s = Session(p); check(s.returned == nil && s.list.isEmpty && !s.w.isReturn, "a folder that is new to the app has nothing to say"); let all = s.all; s.close()
    check(kept().contains("sub/c.txt") && !kept().contains { $0.contains(".env") || $0.contains(".key") || $0.contains("node_modules") }, "the copies stay, but none of secrets \(kept())")
    let state = try! String(contentsOfFile: place + "/" + FolderMemory.name(p) + "/state.json", encoding: .utf8); check(state.contains(".env") && !state.contains("SECRET"), "of those only the size and date is known")
    s = Session(p); check(s.returned == 0 && s.list.isEmpty && s.w.isReturn && s.all == all, "opened again, nothing has changed \(s.list)"); s.close()

    // While it was closed
    put("a.txt", "a2\n"); delete("b.txt"); put("new.txt", "new\n"); put(".env", "SECRET=2\n"); move("sub/deep/d.txt", "sub/d moved.txt"); put("sub/c.txt", "c\n"); unlink(p + "/link"); symlink("new.txt", p + "/link")
    s = Session(p); let away = [".env modified", "a.txt modified", "b.txt deleted", "link modified", "new.txt added", "sub/d moved.txt was sub/deep/d.txt"]
    check(s.list == away, "whatever happened while it was closed is there, also a moved file, but not one that was only written again \(s.list)")
    check(s.returned == 6 && s.before("a.txt") == "a\n" && s.before("b.txt") == "b\n" && s.before("sub/d moved.txt") == long && s.before("new.txt") == nil && s.before(".env") == nil, "with what was read before (\(s.returned ?? -1))"); s.close()
    s = Session(p); check(s.list == away && s.before("a.txt") == "a\n", "what wasn't read is still there the next time \(s.list)")
    s.w.markRead("a.txt", shown: Data("a2\n".utf8)); s.w.markRead("b.txt", shown: nil); until { s.changes["a.txt"] == nil && s.changes["b.txt"] == nil }; s.close()
    s = Session(p); check(s.list == away.filter { !$0.hasPrefix("a.txt") && !$0.hasPrefix("b.txt") }, "what was read is not \(s.list)"); s.w.markRead(".env", shown: Data("SECRET=2\n".utf8)); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()
    s = Session(p); check(s.list.isEmpty, "all read \(s.list)")
    put("a.txt", "a3\n"); until { s.changes["a.txt"] != nil }; s.w.markRead("a.txt", shown: Data("a2.5\n".utf8)); until { s.before("a.txt") == "a2.5\n" }; s.close()
    s = Session(p); check(s.list == ["a.txt modified"] && s.before("a.txt") == "a2.5\n", "an edit that came after what was on screen is still unread"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()

    // Names
    let odd = ["with space.txt", "-dash.txt", "new\nline.txt", "caf\u{e9}.txt", "cafe\u{301} too.txt", "ünï/日本語.txt", "Case.txt", "emoji 👀.txt"]
    for n in odd { put(n, n) }; s = Session(p); check(Set(s.changes.keys) == Set(odd), "all kinds of names are new \(s.list)"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()
    s = Session(p); check(s.list.isEmpty, "and are known again \(s.list)"); s.close()
    #if os(macOS)
    rename(p + "/Case.txt", p + "/CASE.txt"); s = Session(p); check(s.list.isEmpty && s.all.contains("CASE.txt") && !s.all.contains("Case.txt"), "other capitals alone are no change \(s.list)"); s.close()
    #endif
    for n in odd where n != "Case.txt" { delete(n) }; try? files.removeItem(atPath: p + "/CASE.txt"); try? files.removeItem(atPath: p + "/Case.txt"); s = Session(p); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()

    // Large files
    let large = String(repeating: "0123456789\n", count: 200_000); put("large.txt", large); put("other large.txt", large + "x"); s = Session(p); s.w.markAllRead(); until { s.changes.isEmpty }
    put("large.txt", large + "more\n"); until { s.changes["large.txt"] != nil }; 
    // Elsewhere a copy takes as much room as the file, so there are none of large files.
    let canClone = System.clone(p + "/large.txt", into: AT_FDCWD, as: home + "/clone"); check(s.before("large.txt") == (canClone ? large : nil), "while it is open, a large file is compared as well, if the disk can make clones"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()
    until { !kept().contains("large.txt") }; check(!kept().contains { $0.contains("large") } && kept().contains("a.txt"), "but no copy of one stays when it closes \(kept())")
    s = Session(p); check(s.list.isEmpty, "it is still known as read"); put("large.txt", large); until { s.changes["large.txt"] != nil }; check(s.before("large.txt") == (canClone ? large + "more\n" : nil), "and compared again while it is open"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close(); until { !kept().contains("large.txt") }
    put("large.txt", large + "again\n"); s = Session(p); check(s.list == ["large.txt modified"] && s.before("large.txt") == nil, "changed meanwhile, it is listed without a comparison \(s.list)"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()
    delete("large.txt"); delete("other large.txt"); s = Session(p); check(s.list == ["large.txt deleted", "other large.txt deleted"], "and so is one that is gone \(s.list)"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()

    // Stopped in the middle
    let mine = place + "/" + FolderMemory.name(p), aside = home + "/aside"
    /// Puts back what was on disk at some moment, as if the app had died then.
    func crash(_ s: Session, _ during: () -> Void = {}) { try? files.removeItem(atPath: aside); until { !files.fileExists(atPath: mine + "/heavy") }; try! files.copyItem(atPath: mine, toPath: aside); s.close(); during(); try! files.removeItem(atPath: mine); try! files.moveItem(atPath: aside, toPath: mine) }
    s = Session(p); put("a.txt", "after\n"); until { s.changes["a.txt"] != nil }; crash(s); s = Session(p); check(s.list == ["a.txt modified"] && s.before("a.txt") == "a3\n", "a crash loses nothing \(s.list)"); s.w.markAllRead(); until { s.changes.isEmpty }; crash(s)
    s = Session(p); check(s.list.isEmpty, "nor does one after reading \(s.list)"); s.close(); unlink(mine + "/state.json"); put("a.txt", "x\n"); s = Session(p); check(s.returned == nil && s.list.isEmpty, "copies that were never finished count for nothing"); s.close()
    for junk in ["", "{", "[]", #"{"format":2,"root":"\#(p)","isPartial":false,"since":1,"stamps":{}}"#, #"{"format":1,"root":"/another","isPartial":false,"since":1,"stamps":{}}"#] { try! junk.write(toFile: mine + "/state.json", atomically: true, encoding: .utf8); s = Session(p); check(s.returned == nil && s.list.isEmpty && s.all.contains("a.txt"), "nor does a damaged note (\(junk.prefix(12)))"); s.close() }

    // When it can't be looked at. An administrator, as in many containers, may read everything, so there's no difference for them.
    let isRoot = geteuid() == 0; put("shut/in/a.txt", "a\n"); put("shut/b.txt", "b\n"); put("a.txt", "before\n"); s = Session(p); s.w.markAllRead(); until { s.changes.isEmpty }; put("b.txt", "unread\n"); until { s.changes["b.txt"] != nil }
    chmod(p + "/shut", 0); put("c.txt", "c\n"); until { s.changes["c.txt"] != nil }; check(s.list == ["b.txt added", "c.txt added"], "files in a folder that is closed for now don't count as deleted \(s.list)"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()
    s = Session(p); check(s.list.isEmpty && s.all.contains("shut/in/a.txt"), "nor when it is opened again \(s.list)"); chmod(p + "/shut", 0o755); put("shut/b.txt", "b2\n"); until { s.changes["shut/b.txt"] != nil }; check(s.list == ["shut/b.txt modified"] && s.before("shut/b.txt") == "b\n", "and all is known once it opens \(s.list)")
    s.w.markAllRead(); until { s.changes.isEmpty }; let b = open(p + "/shut/b.txt", O_WRONLY | O_TRUNC); chmod(p + "/shut", 0); put("c.txt", "c2\n"); until { s.changes["c.txt"] != nil }; _ = write(b, "b\n", 2); close(b); put("c.txt", "c3\n"); usleep(300_000); check(isRoot || s.list == ["c.txt modified"], "what happens in a closed folder can't be seen \(s.list)")
    chmod(p + "/shut", 0o755); check(until { s.changes["shut/b.txt"] != nil } && s.before("shut/b.txt") == "b2\n", "but is found when it opens \(s.list)"); put("c.txt", "c\n"); s.w.markAllRead(); until { s.changes.isEmpty }; put("shut/b.txt", "b2\n"); until { s.changes["shut/b.txt"] != nil }; s.close()
    chmod(p, 0); s = Session(p); check(isRoot || s.troubles == [.locked] && s.list.isEmpty, "a closed project says so \(s.troubles) \(s.list)"); if !isRoot { s.w.markAllRead() }; s.close(); chmod(p, 0o755); s = Session(p); check(s.troubles.isEmpty && s.list == ["shut/b.txt modified"] && s.before("shut/b.txt") == "b\n", "and nothing is lost by it \(s.list)")
    chmod(p, 0); check(isRoot || until { s.troubles == [.locked] } && s.list == ["shut/b.txt modified"], "nor when it is closed while it is open \(s.troubles) \(s.list)"); chmod(p, 0o755); check(isRoot || until { s.troubles == [.locked, nil] }, "which ends when it opens \(s.troubles)"); s.troubles = []
    check(rename(p, aside + " project") == 0 && until { s.troubles == [.gone] } && s.list == ["shut/b.txt modified"], "one that was moved away doesn't count as deleted \(s.troubles) \(s.list)"); s.w.markAllRead(); _ = s.all; try! "late\n".write(toFile: aside + " project/a.txt", atomically: true, encoding: .utf8)
    rename(aside + " project", p); check(until { s.troubles == [.gone, nil] && s.list.count == 2 } && s.list == ["a.txt modified", "shut/b.txt modified"], "and when it is back, so is what wasn't read \(s.troubles) \(s.list)"); s.troubles = []
    // Such as a disk that was unplugged. What comes back is another folder at the same place.
    sh("/", "cp -a '\(p)' '\(aside) copy'"); try! files.removeItem(atPath: p); check(until { s.troubles == [.gone] } && s.list == ["a.txt modified", "shut/b.txt modified"], "one that is deleted as a whole is only gone \(s.troubles) \(s.list)")
    rename(aside + " copy", p); check(until { s.troubles == [.gone, nil] } && s.list == ["a.txt modified", "shut/b.txt modified"], "and a copy of it goes on where it was \(s.troubles) \(s.list)"); put("shut/in/a.txt", "a2\n"); check(until { s.changes["shut/in/a.txt"] != nil } && s.before("shut/in/a.txt") == "a\n", "and is watched \(s.list)"); delete("b.txt"); delete("c.txt"); check(until { s.changes["b.txt"]?.kind == .deleted && s.changes["c.txt"]?.kind == .deleted }, "also at the top \(s.list)"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()
    if !isRoot { let new = home + "/new"; try! files.createDirectory(atPath: new, withIntermediateDirectories: true); try! "1\n".write(toFile: new + "/one.txt", atomically: true, encoding: .utf8); chmod(new, 0); s = Session(new); check(s.troubles == [.locked] && s.all.isEmpty, "a new project may be closed as well"); s.close(); s = Session(new); check(!s.w.isReturn, "which isn't remembered as an empty one")
        chmod(new, 0o755); check(until { s.troubles == [.locked, nil] && s.all == ["one.txt"] } && s.list.isEmpty, "once it opens, it counts as read \(s.troubles) \(s.list)"); try! "2\n".write(toFile: new + "/one.txt", atomically: true, encoding: .utf8); check(until { s.list == ["one.txt modified"] }, "and is watched from then on \(s.list)"); s.close(); s = Session(new); check(s.list == ["one.txt modified"], "and remembered"); s.close(); for f in [new, place + "/" + FolderMemory.name(new)] { try! files.removeItem(atPath: f) } }

    // Twice at once, and right after each other
    s = Session(p); let second = Session(p); check(!second.w.isReturn && second.list.isEmpty, "a second app starts from now"); put("b.txt", "b\n"); until { s.changes["b.txt"] != nil && second.changes["b.txt"] != nil }; second.w.markAllRead(); until { second.changes.isEmpty }; second.close(); check(s.list == ["b.txt added"], "and doesn't disturb the first")
    s.w.stop(); s = Session(p); check(s.w.isReturn && s.list == ["b.txt added"], "a window that is just closing is waited for \(s.list)"); s.close()
    let plain = Session(p, remembers: false); check(!plain.w.isReturn && plain.list.isEmpty, "where nothing should be remembered, nothing is"); plain.close(); s = Session(p); check(s.list == ["b.txt added"], "or forgotten"); s.w.markAllRead(); until { s.changes.isEmpty }; s.close()

    // What nobody needs
    func others() -> [String] { ((try? files.contentsOfDirectory(atPath: place)) ?? []).sorted() }
    let gone = home + "/gone", usb = "/Volumes/codelurk no such disk/project"; try! files.createDirectory(atPath: gone, withIntermediateDirectories: true); Session(gone).close(); try! files.removeItem(atPath: gone)
    try! files.createDirectory(atPath: place + "/" + FolderMemory.name(usb), withIntermediateDirectories: true); try! JSONEncoder().encode(FolderMemory.State(root: usb, isPartial: false, since: 0, stamps: [:])).write(to: URL(fileURLWithPath: place + "/" + FolderMemory.name(usb) + "/state.json"))
    try! files.createDirectory(atPath: place + "/junk", withIntermediateDirectories: true); check(others().count == 4, "four are there \(others())"); FolderMemory.clean()
    check(others() == [FolderMemory.name(p), FolderMemory.name(usb)].sorted(), "folders that are gone are forgotten, but not those on a disk that isn't connected \(others())")
    FolderMemory.clean(now: Date().addingTimeInterval(29 * 86_400)); check(others().count == 2, "after some weeks they are still there"); s = Session(p); FolderMemory.clean(now: Date().addingTimeInterval(31 * 86_400)); check(others() == [FolderMemory.name(p)], "after a month they go, except one that is open"); FolderMemory.clean(all: true); check(others() == [FolderMemory.name(p)], "which nothing takes away"); s.close(); FolderMemory.clean(all: true); check(others().isEmpty, "until it is closed")
    for i in 0..<FolderMemory.maxFolders + 3 { let f = home + "/many/\(i)"; try! files.createDirectory(atPath: f, withIntermediateDirectories: true); Session(f).close(); try! files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(i - 100))], ofItemAtPath: place + "/" + FolderMemory.name(f) + "/state.json") }
    FolderMemory.clean(); check(others().count == FolderMemory.maxFolders && !others().contains { $0.hasPrefix("0-") || $0.hasPrefix("1-") || $0.hasPrefix("2-") }, "and there are never more than \(FolderMemory.maxFolders)")
    check(FolderMemory.name("/a/b") == "b-" + String(0xcbf2_9ce4_8422_2325 as UInt64, radix: 16).prefix(0) + FolderMemory.name("/a/b").dropFirst(2) && FolderMemory.name("/a/b") != FolderMemory.name("/c/b") && FolderMemory.name("/") .hasPrefix("disk-"), "each folder has a name of its own")

    randomMemory(p, rounds: random ? 400 : 40, crash: crash)
}

/// Changes files at random while the folder is closed or open, reads some, and compares the app's answer with a simple list of
/// what was read.
private func randomMemory(_ p: String, rounds: Int, crash: (Session, () -> Void) -> Void) {
    try? files.removeItem(atPath: p); try! files.createDirectory(atPath: p + "/x/y", withIntermediateDirectories: true); FolderMemory.clean(all: true)
    let seed = CommandLine.arguments.compactMap(UInt64.init).last ?? UInt64(getpid())
    var state = seed &* 0x9e37_79b9_7f4a_7c15 | 1
    func roll(_ n: Int) -> Int { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return Int(state >> 1) % n }
    let names = ["a.txt", "b.txt", "c d.txt", "x/a.txt", "x/e.txt", "x/y/f.txt", "x/y/g.txt", "z/h.txt", "-i.txt"]
    var disk: [String: String] = [:], read: [String: String] = [:], step = 0
    func edit() {
        step += 1; let n = names[roll(names.count)], path = p + "/" + n
        switch roll(6) {
        case 0: if disk.removeValue(forKey: n) != nil { try! files.removeItem(atPath: path) }
        case 1: if disk[n] != nil { try! files.setAttributes([.modificationDate: Date()], ofItemAtPath: path) }
        case 2:
            let to = names[roll(names.count)]
            if to != n, let text = disk.removeValue(forKey: n) { try! files.createDirectory(atPath: ((p + "/" + to) as NSString).deletingLastPathComponent, withIntermediateDirectories: true); rename(path, p + "/" + to); disk[to] = text }
        default:
            let text = (0..<roll(12)).map { "\($0) of \(roll(3) == 0 ? step : 0)\n" }.joined()
            try! files.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! text.write(toFile: path, atomically: roll(2) == 0, encoding: .utf8); disk[n] = text
        }
    }
    /// Moved files count as one that is gone and one that is new.
    func expected() -> Set<String> { Set(Set(disk.keys).union(read.keys).compactMap { n in disk[n] == read[n] ? nil : disk[n] == nil ? "\(n) deleted" : read[n] == nil ? "\(n) added" : "\(n) modified" }) }
    func seen(_ s: Session) -> Set<String> { Set(s.changes.flatMap { c in c.value.movedFrom.map { ["\(c.key) added", "\($0) deleted"] } ?? ["\(c.key) \(c.value.kind)"] }) }
    var first = true, wrong: [String] = []
    for round in 0..<rounds where wrong.isEmpty {
        for _ in 0..<roll(8) { edit() }
        let s = Session(p); if first { read = disk; first = false }
        if seen(s) != expected() { wrong = ["round \(round), opened: \(seen(s).sorted()) instead of \(expected().sorted())"]; s.close(); break }
        for c in s.changes where c.value.kind != .added { let old = c.value.movedFrom ?? c.key; if s.before(c.key) != read[old] { wrong = ["round \(round): \(c.key) isn't compared with what was read"] } }
        if roll(3) == 0 { for _ in 0..<1 + roll(3) { edit() }; if !until({ seen(s) == expected() }) { wrong = ["round \(round), while open: \(seen(s).sorted()) instead of \(expected().sorted())"] } }
        for c in s.changes where roll(2) == 0 {
            if c.value.kind == .deleted { s.w.markRead(c.key, shown: nil); read[c.key] = nil } else { s.w.markRead(c.key, shown: Data(disk[c.key]!.utf8)); if let old = c.value.movedFrom { read[old] = nil }; read[c.key] = disk[c.key] }
        }
        if roll(6) == 0 { s.w.markAllRead(); read = disk }
        if !until({ seen(s) == expected() }) { wrong = ["round \(round), after reading: \(seen(s).sorted()) instead of \(expected().sorted())"] }
        if roll(4) == 0 { crash(s) { if roll(2) == 0 { edit() } } } else { s.close() }
    }
    check(wrong.isEmpty, "\(rounds) random openings and closings, with edits and reading in between (seed \(seed)) \(wrong)")
}

func checkMemorySpeed() {
    let home = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/codelurk-memory-speed-\(getpid())", p = home + "/big"
    FolderMemory.place = home + "/kept"
    defer { FolderMemory.place = nil; try? files.removeItem(atPath: home) }
    for i in 0..<100 { try! files.createDirectory(atPath: p + "/d\(i % 10)/e\(i)", withIntermediateDirectories: true); for k in 0..<50 { files.createFile(atPath: p + "/d\(i % 10)/e\(i)/f\(k).txt", contents: Data("file \(i) \(k)\n".utf8)) } }
    func time(_ body: () -> Void) -> Double { let t = Date(); body(); return Date().timeIntervalSince(t) * 1000 }
    var s: Session!; let first = time { s = Session(p) }; let quit = time { s.close() }, again = time { s = Session(p) }; check(s.list.isEmpty && s.all.count == 5000, "5,000 files are known again"); s.close()
    for i in stride(from: 0, to: 100, by: 2) { for k in 0..<50 { files.createFile(atPath: p + "/d\(i % 10)/e\(i)/f\(k).txt", contents: Data("file \(i) \(k) changed\n".utf8)) } }
    let many = time { s = Session(p) }; check(s.changes.count == 2500, "2,500 changes are found (\(s.changes.count))"); s.close()
    // A busy computer is slow at everything, so what counts then is how long only looking at all the files takes.
    var st = stat(); let look = time { for f in files.enumerator(atPath: p)! { lstat(p + "/\(f)", &st) } }
    print(String(format: "      5,000 files: opened in %.0f ms, closed in %.0f, opened again in %.0f, with 2,500 changes in %.0f. Only looking takes %.0f", first, quit, again, many, look))
    check(quit < max(200, 5 * look) && again < max(300, 8 * look) && many < max(500, 15 * look), "quickly")
}
