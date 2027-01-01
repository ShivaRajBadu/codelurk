import Foundation
@testable import ReaderCore

// What stays of the files that were read: which copies, for how long, and that nothing of it is lost or wrong, whatever happens in between.

/// Copies a folder while the engine works in it, as it would be after a crash. A file may be gone before its turn comes, and cp goes on then.
private func snapshot(_ from: String, _ to: String) { sh(from, "cp -Rp . '\(to)' 2>/dev/null") }

func checkKept() {
    let files = FileManager.default, home = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/codelurk-kept-\(getpid())", place = home + "/kept", isRoot = geteuid() == 0
    FolderMemory.place = place
    let usual = (FolderMemory.maxFile, FolderMemory.maxFolder, Workspace.maxFiles)
    defer { FolderMemory.place = nil; (FolderMemory.maxFile, FolderMemory.maxFolder, Workspace.maxFiles) = usual; #if os(macOS)
        sh("/", "chflags -R nouchg '\(home)'")
        #endif
        try? files.removeItem(atPath: home) }
    var p = ""
    func new(_ name: String) { p = home + "/" + name; try! files.createDirectory(atPath: p, withIntermediateDirectories: true) }
    func put(_ rel: String, _ s: String) { try? files.createDirectory(atPath: ((p + "/" + rel) as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! s.write(toFile: p + "/" + rel, atomically: true, encoding: .utf8) }
    func mine() -> String { place + "/" + FolderMemory.name(p) }
    func readAll(_ s: Session) { s.w.markAllRead(); until { s.changes.isEmpty } }
    /// Every copy that stays, and what they take. Waits for what is removed after closing.
    func kept() -> (names: [String], size: Int) {
        until { !files.fileExists(atPath: mine() + "/heavy") }
        var st = stat(), size = 0
        let names = ((try? files.subpathsOfDirectory(atPath: mine() + "/files")) ?? []).sorted().filter { if lstat(mine() + "/files/" + $0, &st) != 0 || st.isFolder { return false }; size += Int(st.st_size); return true }
        return (names, size)
    }

    // Secrets, whatever they are called
    new("secrets")
    let secret = [".env", ".ENV.local", "prod.env", ".envs/.local/.django", "a/key.pem", "a/Server.KEY", "a/b.p12", "a/b.pfx", "AuthKey.p8", "putty.ppk", "release.jks", "debug.keystore", "pass.kdbx", "id_rsa", "ssh/id_ed25519",
                  ".npmrc", ".pypirc", ".netrc", ".pgpass", ".git-credentials", ".htpasswd", "aws/credentials", "credentials.json", "config/secrets.yml", "secrets.toml"]
    for f in secret { put(f, "token-0 \(f)\n") }; put("id_rsa.pub", "public\n"); put("environment.ts", "open\n")
    var s = Session(p); for f in secret { put(f, "token-1 \(f)\n") }; until { s.changes.count == secret.count }; check(s.list == secret.map { "\($0) modified" }.sorted(), "files with secrets are watched like all others \(s.list)")
    check(s.before("ssh/id_ed25519") == nil && s.before("prod.env") == nil, "but without their text"); for f in secret.prefix(12) { s.w.markRead(f, shown: Data("token-1 \(f)\n".utf8)) }; until { s.changes.count == secret.count - 12 }; s.w.markAllRead(); until { s.changes.isEmpty }
    symlink(".env", p + "/settings"); symlink(p + "/id_rsa", p + "/a/other"); until { s.changes.count == 2 }; s.w.markRead("settings", shown: Data("token-1 .env\n".utf8)); s.w.markRead("a/other", shown: Data("token-1 id_rsa\n".utf8)); until { s.changes.isEmpty }
    /// Looks at every file that the app has written.
    func written() -> [String] { [mine(), sessions].flatMap { f in ((try? files.subpathsOfDirectory(atPath: f)) ?? []).filter { var st = stat(); return lstat(f + "/" + $0, &st) == 0 && st.isFile && (files.contents(atPath: f + "/" + $0)?.range(of: Data("token-".utf8)) != nil) } } }
    check(written().isEmpty, "no secret is ever written down, not even through a link \(written())"); s.close(); check(written().isEmpty && kept().names == ["environment.ts", "id_rsa.pub"], "nor is one after closing \(kept().names)")
    s = Session(p); check(s.list.isEmpty && s.w.isReturn, "and all are known as read \(s.list)"); s.close()

    // Files that only look the same
    new("dates"); let old = Date(timeIntervalSince1970: 1_600_000_000)
    /// As an archive does it: other text, but the same size and the same date.
    func unpack(_ rel: String, _ text: String) { put(rel, text); try! files.setAttributes([.modificationDate: old], ofItemAtPath: p + "/" + rel) }
    for f in ["a.txt", "b.txt", "c.txt"] { unpack(f, "one\n") }; s = Session(p); unpack("a.txt", "two\n"); check(until { s.list == ["a.txt modified"] } && s.before("a.txt") == "one\n", "other text with the same size and date is noticed \(s.list)"); s.close()
    unpack("b.txt", "two\n"); s = Session(p); check(s.list == ["a.txt modified", "b.txt modified"] && s.before("b.txt") == "one\n", "also while it is closed \(s.list)"); readAll(s); chmod(p + "/c.txt", 0o600); rename(p + "/b.txt", p + "/x"); rename(p + "/x", p + "/b.txt"); settle(0.5)
    check(s.list.isEmpty, "other rights, or a way there and back, are no change \(s.list)"); s.close(); var a = stat(), b = stat(); s = Session(p); lstat(p + "/c.txt", &a); lstat(mine() + "/files/c.txt", &b); check(s.list.isEmpty && Stamp(a) == Stamp(b) && (a.changed.tv_sec, a.changed.tv_nsec) <= (b.changed.tv_sec, b.changed.tv_nsec), "and such a file is only compared once \(s.list)"); s.close()

    // A file that becomes a folder, and back
    new("turns"); put("thing", "file\n"); put("d/in.txt", "in\n"); s = Session(p); unlink(p + "/thing"); put("thing/one.txt", "1\n"); try! files.removeItem(atPath: p + "/d"); put("d", "now a file\n")
    check(until { s.list == ["d added", "d/in.txt deleted", "thing deleted", "thing/one.txt added"] }, "a file that is now a folder is gone, and the other way round \(s.list)"); let turned = s.list; s.close(); s = Session(p); check(s.list == turned && s.before("thing") == "file\n", "also the next time \(s.list)"); readAll(s); check(s.all == ["d", "thing/one.txt"], "and is read like all others \(s.all)"); s.close()
    s = Session(p); check(s.list.isEmpty && s.all == ["d", "thing/one.txt"], "for good \(s.list)"); s.close()

    // More than one may take
    new("limits"); FolderMemory.maxFile = 1000; FolderMemory.maxFolder = 5000
    for i in 0..<8 { put("f\(i).txt", String(repeating: "a", count: 500)) }; put("big.txt", String(repeating: "b", count: 1001)); s = Session(p); s.close(); check(kept().size == 4000 && !kept().names.contains("big.txt"), "large files aren’t kept, and the others take \(kept().size)")
    s = Session(p); check(s.list.isEmpty, "which changes nothing \(s.list)"); for i in 8..<20 { put("f\(i).txt", String(repeating: "c", count: 500)) }; until { s.changes.count == 12 }; for i in 8..<20 { s.w.markRead("f\(i).txt", shown: Data(String(repeating: "c", count: 500).utf8)) }; until { s.changes.isEmpty }; settle(0.2); s.close()
    check(kept().size <= 5000 && kept().size >= 4500, "a folder never keeps more than it may, also after reading a lot \(kept().size)"); s = Session(p); check(s.list.isEmpty && s.all.count == 21, "and still knows everything \(s.list)")
    put("f3.txt", "short\n"); put("big.txt", "bigger no more\n"); until { s.changes.count == 2 }; check(s.before("big.txt") == String(repeating: "b", count: 1001), "while it is open, everything can be compared"); readAll(s); s.close(); check(kept().names.contains("big.txt"), "and what is small now is kept"); s = Session(p); check(s.list.isEmpty, "as read \(s.list)"); s.close()

    // Closed and opened again at once, while the large ones are still going
    new("at once"); FolderMemory.maxFolder = usual.1; for i in 0..<1500 { put("d\(i % 20)/big\(i).txt", String(repeating: "\(i)", count: 1001)) }; s = Session(p); var wrong: [String] = []
    for round in 0..<12 {
        let n = (round * 7) % 1500, f = "d\(n % 20)/big\(n).txt", was = try! String(contentsOfFile: p + "/" + f, encoding: .utf8); if round % 3 == 0 { s.close() } else { s.w.stop() }
        if round % 2 == 0 { usleep(UInt32(round) * 3000) }
        s = Session(p); if !s.list.isEmpty || !s.w.isReturn { wrong.append("round \(round) began with \(s.list.prefix(3)) \(s.w.isReturn)"); break }
        until { s.before(f) == was }; settle(0.1); put(f, was + "\(round)\n"); until { s.changes[f] != nil }; if s.before(f) != was { wrong.append("round \(round): \(f) can’t be compared") }; readAll(s)
    }
    s.close(); check(wrong.isEmpty, "a folder that is opened right after closing has all its copies \(wrong)"); check(kept().size == 0, "and the large ones go in the end \(kept().size)")
    wrong = []; for round in 0..<3 { s = Session(p); s.close(); FolderMemory.clean(all: true); if files.fileExists(atPath: mine()) { wrong.append("round \(round)") } }
    check(wrong.isEmpty, "one that was only just closed can be forgotten too \(wrong)"); FolderMemory.maxFile = usual.0

    // Too many files to know each one
    new("many"); Workspace.maxFiles = 30; for i in 0..<20 { put("d/f\(i).txt", "\(i)\n") }; for i in 0..<20 { put("e/deep/g\(i).txt", "\(i)\n") }; s = Session(p); var partial: Bool?; s.w.files { partial = $1 }; until { partial != nil }; check(partial! && s.all.count == 30, "there are more files than can be known (\(s.all.count))"); let unknown = (0..<20).map { "e/deep/g\($0).txt" }.filter { !s.all.contains($0) }.sorted(); s.close()
    settle(0.02); put("d/f3.txt", "later\n"); s = Session(p); check(s.list == ["d/f3.txt modified"] && s.before("d/f3.txt") == "3\n", "changes to those that are known are found after closing \(s.list)"); put(unknown[0], "later\n"); check(until { s.list == ["d/f3.txt modified", "\(unknown[0]) modified"] }, "and while it is open also to others \(s.list)")
    s.close(); s = Session(p); check(s.list == ["d/f3.txt modified", "\(unknown[0]) modified"], "and stay until they are read \(s.list)"); readAll(s); s.close(); s = Session(p); check(s.list.isEmpty, "but no longer \(s.list)")
    for i in 0..<12 { put("new\(i).txt", "n\n") }; until { s.changes.count == 12 }; readAll(s); s.close(); settle(0.02); put("d/f19.txt", "later\n"); let last = (0..<20).map { "e/deep/g\($0).txt" }.filter { s.all.contains($0) }.sorted().last; if let last { put(last, "later\n") }
    s = Session(p); check(s.changes["d/f19.txt"] != nil && last.map { s.changes[$0] != nil } != false, "also in files that the list doesn’t reach any more \(s.list)"); readAll(s); s.close(); Workspace.maxFiles = usual.2; s = Session(p); check(s.list.isEmpty, "when all fit again, none of them is new \(s.list)")
    check({ partial = nil; s.w.files { partial = $1 }; until { partial != nil }; return partial == false && s.all.count == 52 }(), "and all are known (\(s.all.count))"); put(unknown[5], "now\n"); check(until { s.list == ["\(unknown[5]) modified"] } && s.before(unknown[5]) == String(unknown[5].dropFirst(8).dropLast(4)) + "\n", "with what was read \(s.list)"); s.close()

    // When it can't be written down
    new("full"); put("a.txt", "a\n"); put("b.txt", "b\n"); s = Session(p); put("a.txt", "a2\n"); until { !s.changes.isEmpty }
    if !isRoot { chmod(mine(), 0o500); s.close(); chmod(mine(), 0o700); s = Session(p); check(s.w.isReturn && s.list == ["a.txt modified"] && s.before("a.txt") == "a\n", "if closing can’t write anything, nothing is forgotten \(s.list)"); readAll(s) }; s.close()

    // Stopped in the first session, before and after everything was copied
    new("first"); for i in 0..<300 { put("d\(i % 9)/f\(i).txt", "\(i)\n") }; let aside = home + "/aside"
    s = Session(p); put("d0/f0.txt", "edited\n"); until { !s.changes.isEmpty }; snapshot(mine(), aside); s.close(); try! files.removeItem(atPath: mine()); try! files.moveItem(atPath: aside, toPath: mine()); s = Session(p); check(s.w.isReturn && s.list == ["d0/f0.txt modified"] && s.before("d0/f0.txt") == "0\n", "a crash in the very first session loses nothing \(s.list)"); s.close()
    new("half"); for i in 0..<4000 { put("d\(i % 400)/f\(i).txt", "\(i)\n") }; let early = Workspace(root: p, remembers: true); early.start(); until { !((try? files.contentsOfDirectory(atPath: mine() + "/files")) ?? []).isEmpty }
    snapshot(mine(), aside); early.stop(wait: true); try? files.removeItem(atPath: mine()); try! files.moveItem(atPath: aside, toPath: mine()); s = Session(p); check(s.list.isEmpty && !s.w.isReturn, "after one in the middle of the copying, nothing counts as new (\(s.list.count))"); s.close()
    new("first"); var lost: [String] = []
    for i in 0..<25 { let w = Workspace(root: p, remembers: true); w.start(); usleep(UInt32(i * 400)); w.stop(wait: true) }; s = Session(p); if !s.w.isReturn || s.list != ["d0/f0.txt modified"] { lost.append("\(s.w.isReturn) \(s.list.prefix(3))") }; s.close(); check(lost.isEmpty, "nor does closing at any moment while it opens \(lost)")
    for i in 0..<25 { new("new\(i)"); for k in 0..<60 { put("d\(k % 5)/f\(k).txt", "\(k)\n") }; let w = Workspace(root: p, remembers: true); w.start(); usleep(UInt32(i * 300)); w.stop(wait: true); put("d1/f1.txt", "edited\n"); s = Session(p); let ok = s.w.isReturn ? s.list == ["d1/f1.txt modified"] && s.before("d1/f1.txt") == "1\n" : s.list.isEmpty; if !ok { lost.append("\(i): \(s.w.isReturn) \(s.list.prefix(3))") }; s.close() }
    check(lost.isEmpty, "and a new folder is known as a whole or not at all \(lost)")

    // Edits at the very moment it opens
    new("busy"); for i in 0..<2000 { put("d\(i % 30)/f\(i).txt", "\(i)\n") }; s = Session(p); s.close(); var missed: [String] = []
    for round in 0..<6 {
        let w = Session(p, starts: false), names = (0..<40).map { "d\(($0 * 37 + round) % 30)/f\(($0 * 37 + round) % 2000).txt" }.filter { $0.split(separator: "/")[0] == "d\(Int($0.split(separator: "f")[1].dropLast(4))! % 30)" }; let was = names.map { try! String(contentsOfFile: p + "/" + $0, encoding: .utf8) }
        DispatchQueue.global().async { w.w.start() }; for f in names { put(f, "round \(round)\n"); usleep(300) }
        if !until({ Set(w.changes.keys) == Set(names) }) { missed.append("round \(round): \(Set(names).subtracting(w.changes.keys).prefix(3)) missing, \(Set(w.changes.keys).subtracting(names).prefix(3)) too much") }
        for (f, t) in zip(names, was) where missed.isEmpty && w.before(f) != t { missed.append("round \(round): \(f) isn’t compared with what was read") }
        w.w.markAllRead(); until { w.changes.isEmpty }; w.w.stop(wait: true)
    }
    check(missed.isEmpty, "edits while it opens are all found, and compared with what was read before \(missed)")

    #if os(macOS)
    // Locked files, as the Finder can make them
    new("locked"); put("a.txt", "a\n"); put("d/b.txt", "b\n"); put("d/c.txt", "c\n"); chflags(p + "/a.txt", UInt32(UF_IMMUTABLE)); chflags(p + "/d/b.txt", UInt32(UF_IMMUTABLE)); s = Session(p); for (f, t) in [("a.txt", "a2\n"), ("d/b.txt", "b2\n")] { chflags(p + "/" + f, 0); put(f, t) }
    check(until { s.changes.count == 2 } && s.before("a.txt") == "a\n" && s.before("d/b.txt") == "b\n", "locked files that are unlocked and edited are listed \(s.list)"); s.w.markRead("a.txt", shown: Data("a2\n".utf8)); s.w.markAllRead(); until { s.changes.isEmpty }; put("a.txt", "a3\n"); put("d/b.txt", "b3\n"); check(until { s.changes.count == 2 } && s.before("a.txt") == "a2\n" && s.before("d/b.txt") == "b2\n", "and what was read takes the place of a locked copy \(s.list)")
    chflags(p + "/d/c.txt", UInt32(UF_IMMUTABLE)); readAll(s); s.close(); FolderMemory.clean(all: true); check(until { !files.fileExists(atPath: mine()) && !((try? files.contentsOfDirectory(atPath: sessions)) ?? []).contains { $0.hasPrefix("\(getpid())-old-") } }, "locked copies go as well when they aren’t needed")
    // Other capitals alone, for a file without a copy
    new("capitals"); FolderMemory.maxFile = 10; put("Large File.txt", "more than ten\n"); s = Session(p); s.close(); rename(p + "/Large File.txt", p + "/LARGE file.txt"); s = Session(p); check(s.list.isEmpty && s.all == ["LARGE file.txt"], "other capitals alone are no change, also without a copy \(s.list) \(s.all)"); s.close(); s = Session(p); check(s.list.isEmpty, "for good \(s.list)"); s.close(); FolderMemory.maxFile = usual.0
    #endif

    // Two at once, and how long it lasts
    new("twice"); put("a.txt", "a\n"); s = Session(p); let second = Session(p); check(!s.w.isInUse && second.w.isInUse, "a second app knows that the folder is open in another one"); second.close(); s.close(); try! files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -29 * 86_400)], ofItemAtPath: mine() + "/state.json")
    s = Session(p); let crashed = (try! files.attributesOfItem(atPath: mine() + "/state.json"))[.modificationDate] as! Date; check(crashed.timeIntervalSinceNow > -60, "the month starts again each time it is opened"); s.close(); check(Workspace.remembersFolders(except: []), "it is known that something is remembered"); let others = (0..<9).map { _ in UUID().uuidString }; FolderMemory.clean(all: true); s = Session(p); check(!Workspace.remembersFolders(except: [p] + others) && Workspace.remembersFolders(except: others), "besides what is open"); s.close(); FolderMemory.clean(all: true); check(!Workspace.remembersFolders(except: []), "and when nothing is")
}
