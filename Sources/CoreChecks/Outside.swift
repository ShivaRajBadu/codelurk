import Foundation
@testable import ReaderCore

// CodeLurk only reads what isn't its own. Its copies can hold links, and through one of those it could end up in someone's real
// files: once a link became a folder of its own, the copy still led to the old place. Versions before 0.3.0 deleted files there,
// and also a file behind a link that was on screen, as soon as it was edited.

func checkOutside() {
    let files = FileManager.default, home = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/codelurk-links-\(getpid())", p = home + "/project", outside = home + "/outside"
    FolderMemory.place = home + "/kept"
    defer { FolderMemory.place = nil; try? files.removeItem(atPath: home) }
    func put(_ path: String, _ text: String) { try! files.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! text.write(toFile: path, atomically: true, encoding: .utf8) }
    /// Every file below a folder, with its size, date and first letters.
    func look(_ folder: String) -> [String] {
        ((try? files.subpathsOfDirectory(atPath: folder)) ?? []).sorted().map { f in
            var st = stat(); lstat(folder + "/" + f, &st)
            return "\(f) \(st.st_size) \(st.st_mode) \(Stamp(st)) " + (st.st_mode & S_IFMT == S_IFREG ? String(decoding: files.contents(atPath: folder + "/" + f)!.prefix(20), as: UTF8.self) : "")
        }
    }
    func fill(_ folder: String, _ word: String) { for f in ["a.md", "b.md", "guide/c.md"] { put(folder + "/" + f, "\(f) \(word)\n") }; put(folder + "/large.csv", word + String(repeating: "x", count: 2_200_000)) }

    for (name, target) in [("somewhere else", outside), ("the same folder", p + "/shared/docs"), ("the same folder, by a short path", "../../shared/docs"), ("a folder with links", home + "/chain")] {
        for isOpen in [true, false] {
            let what = "a link to \(name) becomes a folder while this one is \(isOpen ? "open" : "closed")"
            try? files.removeItem(atPath: home); fill(outside, "outside"); fill(p + "/shared/docs", "shared"); put(p + "/top.txt", "1\n"); put(p + "/sub/in/x.txt", "1\n"); put(home + "/chain/own.md", "1\n")
            symlink(outside, home + "/chain/guide"); symlink(target, p + "/sub/in/docs")
            var s = Session(p); if !isOpen { s.close() }
            let before = look(outside), shared = look(p + "/shared"), chain = look(home + "/chain")
            func isUntouched(_ when: String) {
                if look(outside) != before || look(p + "/shared") != shared || look(home + "/chain") != chain { check(false, "\(what): nobody’s files are touched \(when) \(look(outside).count) of \(before.count), \(look(p + "/shared").count) of \(shared.count)") }
            }
            unlink(p + "/sub/in/docs"); fill(p + "/sub/in/docs", "copied"); if !isOpen { s = Session(p) }
            let new = ["a.md", "b.md", "guide/c.md", "large.csv"].map { "sub/in/docs/\($0) added" }
            until { Set(new).isSubset(of: s.list) }; settle(0.1); isUntouched("when it is noticed")
            check(Set(s.list) == Set(new + ["sub/in/docs deleted"]), "\(what): its files are new, and the link is gone \(s.list)")
            s.w.markRead("sub/in/docs/a.md", shown: Data("seen\n".utf8)); until { s.before("sub/in/docs/a.md") == "seen\n" }; isUntouched("when one is read")
            s.w.markAllRead(); until { s.list.isEmpty }; check(s.before("sub/in/docs/b.md") == "b.md copied\n", "\(what): what was read is the new file"); isUntouched("when all are read")
            s.close(); until { !files.fileExists(atPath: FolderMemory.place! + "/" + FolderMemory.name(p) + "/heavy") }; isUntouched("when it closes")
            put(p + "/sub/in/docs/b.md", "edited\n"); put(p + "/shared/docs/a.md", "a.md shared\n"); s = Session(p)
            check(s.list == ["sub/in/docs/b.md modified"] && s.before("sub/in/docs/b.md") == "b.md copied\n" && s.before("shared/docs/a.md") == "a.md shared\n", "\(what): the next time only what changed is there \(s.list)")
            s.close(); check(look(outside) == before && look(home + "/chain") == chain, "\(what): nobody’s files were touched")
        }
    }

    // A page can lead to a file behind a link, and the window watches what it shows.
    for (name, target) in [("somewhere else", outside), ("the same folder", p + "/shared/docs")] {
        try? files.removeItem(atPath: home); fill(outside, "outside"); fill(p + "/shared/docs", "shared"); put(p + "/sub/in/x.txt", "1\n"); symlink(target, p + "/sub/in/docs")
        func others() -> [String] { look(target).filter { !$0.hasPrefix("a.md ") } }
        let s = Session(p), before = others(); var told = 0; s.w.onEditElsewhere = { told += 1 }; s.w.follow("sub/in/docs/a.md"); settle(0.3)
        let pen = FileHandle(forWritingAtPath: target + "/a.md")!; pen.seekToEndOfFile(); pen.write(Data("more\n".utf8)); pen.closeFile(); until { told > 0 }; settle(0.3)
        check(others() == before && files.contents(atPath: target + "/a.md") == Data("a.md \(name == "somewhere else" ? "outside" : "shared")\nmore\n".utf8), "a file on screen that a link to \(name) leads to stays when it is edited")
        check(told > 0, "and the window hears of it"); s.close()
    }
}
