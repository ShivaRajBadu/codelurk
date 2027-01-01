import Foundation
@testable import ReaderCore

// Everything the app asks git, in throwaway repositories.

let commitAll = "git add -A && git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm x"

/// Runs a script, and gives back what it printed. In it, `g` is git with the same settings on every Mac.
@discardableResult
func script(_ dir: String, _ text: String) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "g() { git -c user.name=Ann -c user.email=ann@example.invalid -c commit.gpgsign=false -c init.defaultBranch=main -c protocol.file.allow=always \"$@\"; }\n" + text]
    p.currentDirectoryURL = URL(fileURLWithPath: dir)
    p.standardError = FileHandle.nullDevice
    return String(decoding: try! p.output(), as: UTF8.self).trimmingCharacters(in: .newlines)
}

/// An empty folder that is removed afterwards.
func inFolder(_ name: String, _ body: (String) -> Void) {
    let made = NSTemporaryDirectory() + "codelurk-\(name)-\(getpid())"
    try! FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true)
    let real = realpath(made, nil)!
    body(String(cString: real))
    free(real)
    try? FileManager.default.removeItem(atPath: made)
}

func compared(_ root: String, _ c: Comparison) -> [String: Change]? { try? Git.compare(root: root, c).get().changes }
func committed(_ root: String, _ path: String) -> Data? { Git.file(root, path, in: "HEAD", nil).flatMap { Git.run(root, ["cat-file", "blob", $0.stored.id]) } }
func text(_ d: Data?) -> String? { d.map { String(decoding: $0, as: UTF8.self) } }
func before(_ root: String, _ c: Change?) -> String? { if let c, case .content(let d) = Git.earlier(root: root, c) { return text(d) }; return nil }
func after(_ root: String, _ path: String, _ c: Change?) -> String? { if let c, case .data(let d)? = Git.later(root: root, path, c) { return text(d) }; return nil }
/// Short enough to compare with a word: "added", "modified < old name" and so on.
func short(_ changes: [String: Change]?) -> [String: String] { (changes ?? ["no answer": Change(kind: .added, date: Date())]).mapValues { "\($0.kind)" + ($0.movedFrom.map { " < " + $0 } ?? "") } }
func expect(_ got: [String: Change]?, _ want: [String: String], _ name: String) { check(short(got) == want, name + (short(got) == want ? "" : " \(short(got))")) }

let gitParts: [(name: String, run: () -> Void)] = [
    ("git-random", checkRandomComparisons), ("git-comparisons", checkComparisons), ("git-special", checkSpecialFiles), ("git-odd", checkOddRepositories),
    ("git-limits", checkLimits), ("git-commits", checkCommits), ("git-blame", checkBlame), ("git-links", checkLinks), ("git-moved", checkMovedFiles), ("git-traps", checkTraps),
].map { name, run in
    (name, {
        // The person's own settings would make these differ from Mac to Mac.
        setenv("GIT_CONFIG_GLOBAL", "/dev/null", 1)
        run()
        unsetenv("GIT_CONFIG_GLOBAL")
    })
}

// MARK: Comparisons

/// Random edits, commits and staging. What git lists must be what a plain look at every file finds.
private func checkRandomComparisons() {
    typealias Files = [String: String]
    /// Everything in a folder: its kind, and what it holds.
    func look(_ dir: String) -> Files {
        var out: Files = [:]
        for case let path as String in FileManager.default.enumerator(atPath: dir)! where !path.hasPrefix(".git/") && path != ".git" {
            var st = stat()
            lstat(dir + "/" + path, &st)
            switch st.st_mode & S_IFMT {
            case S_IFLNK: out[path] = "link " + (try! FileManager.default.destinationOfSymbolicLink(atPath: dir + "/" + path))
            case S_IFREG: out[path] = (st.st_mode & 0o100 != 0 ? "program " : "file ") + (try! String(contentsOfFile: dir + "/" + path, encoding: .utf8))
            default: break
            }
        }
        return out
    }
    func content(_ s: String) -> String { String(s[s.index(after: s.firstIndex(of: " ")!)...]) }
    /// Nil if the list is right, and otherwise what is wrong.
    func mistake(_ root: String, _ got: [String: Change]?, _ old: Files, _ new: Files, isOnDisk: Bool, committed: Files) -> String? {
        guard let got else { return "no answer" }
        var added: Set<String> = [], deleted: Set<String> = [], modified: Set<String> = []
        for (path, c) in got {
            switch c.kind {
            case .added: added.insert(path)
            case .deleted: deleted.insert(path)
            case .modified: if let from = c.movedFrom { added.insert(path); deleted.insert(from) } else { modified.insert(path) }
            }
            let was = old[c.movedFrom ?? path], now = new[path]
            if before(root, c) != was.map(content) { return "wrong earlier version of \(path)" }
            if isOnDisk && now?.hasPrefix("link ") != true ? after(root, path, c) != nil : after(root, path, c) != now.map(content) { return "wrong later version of \(path)" }
            // A file that moved in a commit may have been rewritten since.
            if let from = c.movedFrom, !isOnDisk || committed[path] == nil || committed[path] == now {
                let a = content(old[from]!).split(separator: "\n"), b = content(new[path]!).split(separator: "\n")
                if content(old[from]!) != content(new[path]!), Double(a.filter(b.contains).count) < Double(max(a.count, b.count)) * 0.3 { return "\(from) and \(path) have little in common" }
            }
        }
        let wantAdded = Set(new.keys).subtracting(old.keys), wantDeleted = Set(old.keys).subtracting(new.keys), wantModified = Set(new.keys.filter { old[$0] != nil && old[$0] != new[$0] })
        return added == wantAdded && deleted == wantDeleted && modified == wantModified ? nil : "listed \(short(got)), but added are \(wantAdded), deleted \(wantDeleted), modified \(wantModified)"
    }

    let names = ["a.txt", "b c.txt", "-dash", "new\nline", "sub/d.txt", "sub/deep/e.txt", ":(top)x", "é😀.txt", "sub/\"q\".txt", "tab\there"]
    var wrong: String?, checked = 0, moved = 0
    for round in 0..<24 where wrong == nil {
        inFolder("random") { root in
            script(root, "g init -q")
            var commits: [(hash: String, files: Files)] = []
            func lines() -> String { (0..<Int.random(in: 1...9)).map { _ in "line \(Int.random(in: 0...40))\n" }.joined() }
            func save(_ name: String, _ s: String) {
                let path = root + "/" + name
                try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                unlink(path)
                try! s.write(toFile: path, atomically: false, encoding: .utf8)
            }
            func change() {
                let there = look(root), name = names.randomElement()!, path = root + "/" + name
                switch Int.random(in: 0...9) {
                case 0...2: save(name, lines())
                case 3: unlink(path)
                case 4: if let old = there[name], old.hasPrefix("file ") { save(name, content(old) + "more\n") }
                case 5: if there[name] != nil { chmod(path, there[name]!.hasPrefix("file ") ? 0o755 : 0o644) }
                case 6: unlink(path); try? FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: ["a.txt", "gone"].randomElement()!)
                case 7: utimes(path, nil)
                default:
                    guard let to = names.filter({ there[$0] == nil }).randomElement(), let old = there[name], old.hasPrefix("file ") else { return }
                    save(to, content(old) + (Bool.random() ? "moved\n" : ""))
                    unlink(path)
                }
            }
            func quoted(_ s: String) -> String { "'" + s + "'" }
            for _ in 0..<Int.random(in: 2...4) {
                for _ in 0..<Int.random(in: 1...8) { change() }
                script(root, "g add -A && g commit -q --allow-empty -m x")
                commits.append((script(root, "git rev-parse HEAD"), look(root)))
            }
            for i in 0..<Int.random(in: 0...8) {
                if i % 3 == 1 { script(root, "export GIT_LITERAL_PATHSPECS=1; git \(["add", "rm -q --cached", "add -N"].randomElement()!) -- \(quoted(names.randomElement()!))") }
                change()
            }
            let now = look(root), index = FileManager.default.contents(atPath: root + "/.git/index"), date = (try? FileManager.default.attributesOfItem(atPath: root + "/.git/index"))?[.modificationDate] as? Date
            func test(_ name: String, _ c: Comparison, _ old: Files, _ new: Files, isOnDisk: Bool) {
                let got = compared(root, c)
                checked += 1
                moved += got?.values.filter { $0.movedFrom != nil }.count ?? 0
                if let m = mistake(root, got, old, new, isOnDisk: isOnDisk, committed: commits.last!.files) { wrong = "round \(round), \(name): \(m)\n\(short(got))\nbefore \(old)\nafter \(new)\n\(script(root, "git status --short; git log --stat"))" }
            }
            test("last commit", .lastCommit, commits.last!.files, now, isOnDisk: true)
            for (i, c) in commits.enumerated() {
                guard let commit = Git.commit(root: root, c.hash) else { wrong = "no commit"; return }
                test("since \(i)", .since(commit), c.files, now, isOnDisk: true)
                test("only \(i)", .only(commit), i == 0 ? [:] : commits[i - 1].files, c.files, isOnDisk: false)
            }
            // The description of a mistake touches it too.
            if wrong == nil, FileManager.default.contents(atPath: root + "/.git/index") != index || (try? FileManager.default.attributesOfItem(atPath: root + "/.git/index"))?[.modificationDate] as? Date != date { wrong = "the index was touched" }
        }
    }
    check(wrong == nil, "\(checked) random comparisons list what a plain look finds, with \(moved) moved files\(wrong.map { ": " + $0 } ?? "")")
}

private func checkComparisons() {
    inFolder("compare") { root in
        // A branch with a bit of everything, some of it committed and some not.
        script(root, """
            g init -q; mkdir -p sub/deep
            for f in same edit gone both late; do printf "$f\\n1\\n2\\n3\\n4\\n5\\n6\\n" > $f.txt; done
            printf 'run\\n' > run.sh; ln -s same.txt link; echo in > sub/deep/in.txt; printf 'x1\\nx2\\nx3\\n' > sub/away.txt
            g add -A; g commit -qm 'Start here'
            g checkout -qb work
            echo more >> edit.txt; g rm -q gone.txt; g mv both.txt sub/renamed.txt; sed -i '' s/3/three/ sub/renamed.txt; echo new > committed.txt
            g add -A; g commit -qm 'Do the work'
            chmod +x run.sh; ln -sf edit.txt link; mv late.txt later.txt; echo end >> later.txt; echo u > untracked.txt; mv sub/away.txt away.txt; echo again >> edit.txt
            """)
        let main = Git.commit(root: root, script(root, "git rev-parse main"))!, work = Git.commit(root: root, script(root, "git rev-parse HEAD"))!
        let here = ["run.sh": "modified", "link": "modified", "later.txt": "modified < late.txt", "untracked.txt": "added", "away.txt": "modified < sub/away.txt", "edit.txt": "modified"]
        let there = ["edit.txt": "modified", "gone.txt": "deleted", "sub/renamed.txt": "modified < both.txt", "committed.txt": "added"]
        expect(compared(root, .lastCommit), here, "since the last commit")
        expect(compared(root, .since(main)), here.merging(there) { a, _ in a }, "since a commit, with what isn’t committed yet")
        expect(compared(root, .since(work)), here, "since the commit that is checked out")
        expect(compared(root, .only(work)), there, "in one commit, without files that aren’t in it")
        expect(compared(root, .only(main)), Dictionary(uniqueKeysWithValues: ["same.txt", "edit.txt", "gone.txt", "both.txt", "late.txt", "run.sh", "link", "sub/deep/in.txt", "sub/away.txt"].map { ($0, "added") }), "everything is new in the first commit")
        let start = try? Git.compare(root: root, .branchStart(name: "main")).get()
        check(start?.changes.count == compared(root, .since(main))?.count && start?.comparison == .branchStart(name: "main"), "since the branch started")
        check(Git.place(root: root) == Git.Place(branch: "work", commit: work.short, start: .branchStart(name: "main")), "branch, commit and where it started \(String(describing: Git.place(root: root)))")

        let one = compared(root, .only(work))!, all = compared(root, .since(main))!
        check(before(root, one["edit.txt"]) == "edit\n1\n2\n3\n4\n5\n6\n" && after(root, "edit.txt", one["edit.txt"]) == "edit\n1\n2\n3\n4\n5\n6\nmore\n", "both versions come from the commit, not from the disk")
        check(before(root, one["sub/renamed.txt"])?.hasPrefix("both\n") == true && before(root, one["committed.txt"]) == nil, "a moved file is compared with the old one, and a new one with nothing")
        check(before(root, all["edit.txt"]) == "edit\n1\n2\n3\n4\n5\n6\n" && Git.later(root: root, "edit.txt", all["edit.txt"]!) == nil, "since a commit, the later version is the file on disk")
        check(before(root, all["link"]) == "same.txt" && after(root, "link", all["link"]) == "edit.txt", "a link is compared by where it leads")
        check(all["gone.txt"].map { if case .missing? = Git.later(root: root, "gone.txt", $0) { return true } else { return false } } == true, "a deleted file has no later version")

        // Undone edits are still on git’s own list for a while.
        script(root, "git show main:edit.txt > edit.txt; g add run.sh; chmod -x run.sh; echo x > same.txt; g add same.txt; git show main:same.txt > same.txt; g rm -q --cached sub/deep/in.txt; touch committed.txt")
        expect(compared(root, .since(main)), here.merging(there) { a, _ in a }.filter { $0.key != "edit.txt" && $0.key != "run.sh" }, "files that are back to what they were aren’t listed")
        expect(compared(root, .lastCommit), here.filter { $0.key != "run.sh" }, "nor since the last commit, even when they are staged or were taken out of git")

        // Part of a repository, and what moves across its edge.
        script(root, "mv untracked.txt sub/deep/; mv sub/renamed.txt out.txt")
        expect(compared(root + "/sub", .lastCommit), ["away.txt": "deleted", "deep/untracked.txt": "added", "renamed.txt": "deleted"], "only what is inside the opened folder")
        expect(compared(root + "/sub", .only(work)), ["renamed.txt": "added"], "a file that came from outside is new")
        check(before(root + "/sub", compared(root + "/sub", .lastCommit)?["away.txt"]) == "x1\nx2\nx3\n", "versions are found from inside a folder")
    }
}

private func checkSpecialFiles() {
    inFolder("special") { root in
        script(root, """
            g init -q mod; (cd mod && echo m > m.txt && g add -A && g commit -qm m && echo n >> m.txt && g add -A && g commit -qm n)
            mkdir repo; cd repo; g init -q; git config core.autocrlf true
            printf 'one\\r\\ntwo\\r\\nthree\\r\\n' > crlf.txt; printf 'a\\r\\nb\\r\\n' > touched.txt; echo x > mode.sh; mkfifo pipe; echo s > "$(printf 'new\\nline')"; echo d > ./-dash; : > empty
            g submodule --quiet add ../mod mod; (cd mod && g checkout -q HEAD~1)
            g add -A; g commit -qm 'Start'
            """)
        let repo = root + "/repo", first = Git.commit(root: repo, script(repo, "git rev-parse HEAD"))!
        script(repo, "sleep 1.1; touch touched.txt; printf 'one\\r\\n2\\r\\nthree\\r\\n' > crlf.txt; chmod +x mode.sh")
        expect(compared(repo, .lastCommit), ["crlf.txt": "modified", "mode.sh": "modified"], "a touched file, a pipe and Windows line endings don’t count as changes")
        let was = SourceText(before(repo, compared(repo, .lastCommit)?["crlf.txt"]) ?? ""), now = SourceText("one\r\n2\r\nthree\r\n")
        check(LineDiff.rows(old: was, new: now).map(\.kind) == [.same, .removed, .added, .same], "line endings that git converts aren’t shown as changes")

        script(repo, "(cd mod && g checkout -q main); g add mod; echo changed > ./-dash; g mv \"$(printf 'new\\nline')\" \"$(printf 'other\\nline')\"; mv empty void; g add -A; g commit -qm 'Update'")
        let update = Git.commit(root: repo, script(repo, "git rev-parse HEAD"))!, one = compared(repo, .only(update))
        expect(one, ["crlf.txt": "modified", "mode.sh": "modified", "mod": "modified", "-dash": "modified", "other\nline": "modified < new\nline", "void": "modified < empty"], "file modes, submodules and odd names in a commit")
        let ids = script(repo, "git rev-parse HEAD~1:mod HEAD:mod").split(separator: "\n")
        check(before(repo, one?["mod"]) == "Subproject commit \(ids[0])\n" && after(repo, "mod", one?["mod"]) == "Subproject commit \(ids[1])\n", "a submodule shows which commit it is at")
        check(before(repo, one?["mode.sh"]) == after(repo, "mode.sh", one?["mode.sh"]), "a new file mode leaves the text alone")
        expect(compared(repo, .since(first)), short(one), "the same since the commit before")
        check(before(repo, compared(repo, .since(first))?["mod"]) == "Subproject commit \(ids[0])\n" && after(repo, "mod", compared(repo, .since(first))?["mod"]) == "Subproject commit \(ids[1])\n", "a submodule isn’t read from the disk")

        check((try? Git.compare(root: repo, .lastCommit).get().hasModules) == true && (try? Git.compare(root: repo + "/mod", .lastCommit).get().hasModules) == false, "says when there are submodules, whose edits aren’t listed")

        // An edit in the submodule, a repository that git doesn’t know, a file that can’t be read, a folder in place of a file
        script(repo, "echo x >> mod/m.txt; g init -q other; echo o > other/o.txt; echo no > locked.txt; chmod 000 locked.txt; rm void; mkdir void; echo i > void/in.txt; rm crlf.txt; ln -s mode.sh crlf.txt")
        expect(compared(repo, .lastCommit), ["locked.txt": "added", "void": "deleted", "void/in.txt": "added", "crlf.txt": "modified"], "repositories inside are left alone, and a file can become a folder or a link")
        check(after(repo, "crlf.txt", compared(repo, .lastCommit)?["crlf.txt"]) == "mode.sh", "a file that became a link shows where it leads")
    }
}

private func checkOddRepositories() {
    inFolder("forgotten") { root in
        script(root, "g init -q; echo a > a; echo b > b; g add -A; g commit -qm one; g rm -q --cached a b; chmod +x a")
        expect(compared(root, .lastCommit), ["a": "modified"], "a file that git was told to forget, and that became a program")
        script(root, "g config core.fileMode false")
        expect(compared(root, .lastCommit), [:], "unless the repository doesn’t count that")
    }
    inFolder("announced") { root in
        script(root, "g init -q; mkdir sub; echo n > sub/-new; g add -N .; rm sub/-new")
        expect(compared(root, .lastCommit), [:], "a file that was announced and deleted before the first commit isn’t listed")
        script(root, "g rm -q --cached sub/-new; mkdir -p sub; touch sub/empty; echo k > sub/kept; g add -A; g commit -qm one; echo n > sub/-new; g add -N .; rm sub/-new sub/empty")
        expect(compared(root, .lastCommit), ["sub/empty": "deleted"], "nor after it, and an empty file that was committed is")
        expect(compared(root + "/sub", .lastCommit), ["empty": "deleted"], "also when a folder inside is open")
    }
    inFolder("odd") { root in
        check(Git.place(root: root) == nil && { if case .failure(.notRepository) = Git.compare(root: root, .lastCommit) { return true } else { return false } }(), "no repository")
        script(root, "g init -q -b trunk repo; echo a > repo/a.txt; mkdir repo/sub; echo b > repo/sub/b.txt")
        let repo = root + "/repo"
        check(Git.place(root: repo) == Git.Place(branch: "trunk", commit: nil, start: nil), "a repository without commits")
        expect(compared(repo, .lastCommit), ["a.txt": "added", "sub/b.txt": "added"], "without commits, everything is new")
        check(Git.commits(root: repo)?.isEmpty != false && Git.history(root: repo, "a.txt")?.isEmpty != false, "without commits, there is no history")

        script(repo, "g add -A; g commit -qm one")
        let one = Git.commit(root: repo, script(repo, "git rev-parse HEAD"))!
        check(Git.place(root: repo)?.start == nil && { if case .failure(.noStart) = Git.compare(root: repo, .branchStart(name: "main")) { return true } else { return false } }(), "a branch without a main one has no start")
        expect(compared(repo, .only(one)), ["a.txt": "added", "sub/b.txt": "added"], "a repository with one commit")

        // Two branches that change the same line, and the merge
        script(repo, """
            g branch main; g checkout -qb left; echo left > a.txt; echo l > l.txt; g add -A; g commit -qm left
            g checkout -qb right trunk; echo right > a.txt; echo r > r.txt; g add -A; g commit -qm right; g merge -q left
            """)
        expect(compared(repo, .lastCommit), ["a.txt": "modified", "l.txt": "added"], "a merge that has stopped")
        check(before(repo, compared(repo, .lastCommit)?["a.txt"]) == "right\n", "a conflict is compared with the current branch")
        script(repo, "echo right > a.txt")
        expect(compared(repo, .lastCommit), ["l.txt": "added"], "a conflict that was settled our way isn’t a change")
        script(repo, "echo both > a.txt; g add -A; g commit -qm merge")
        let merge = Git.commit(root: repo, script(repo, "git rev-parse HEAD"))!
        expect(compared(repo, .only(merge)), ["a.txt": "modified", "l.txt": "added"], "a merge is compared with its first parent")
        check(before(repo, compared(repo, .only(merge))?["a.txt"]) == "right\n", "and so are its files")
        expect(compared(repo, .branchStart(name: "main")), ["a.txt": "modified", "l.txt": "added", "r.txt": "added"], "since the branch started, with a merge in it")

        // On no branch, in another working copy, and on the main branch with a remote
        script(repo, "g checkout -q --detach; g worktree add -q ../tree -b tree main; echo t > ../tree/t.txt")
        check(Git.place(root: repo) == Git.Place(branch: nil, commit: merge.short, start: .branchStart(name: "main")), "no branch checked out")
        expect(compared(root + "/tree", .branchStart(name: "main")), ["t.txt": "added"], "in another working copy")
        let trees = Git.worktrees(root: root + "/tree") ?? []
        check(trees.map { ($0.path as NSString).lastPathComponent } == ["repo", "tree"] && trees.map(\.branch) == [nil, "tree"] && trees.map(\.isHere) == [false, true] && trees[0].commit == merge.hash, "all working copies are found")
        script(root, "rm -r tree; mkdir -p repo/.claude; cd repo; g worktree add -q .claude/in -b in main; g worktree add -q \"$(printf '../new\\nline')\" -b odd main")
        check((Git.worktrees(root: repo) ?? []).map { ($0.path as NSString).lastPathComponent }.sorted() == ["in", "new\nline", "repo"] && Git.worktrees(root: repo + "/.claude/in")?.first(where: \.isHere)?.branch == "in", "one that was deleted is left out, and the closest one is this one")
        check(Git.worktrees(root: root) == nil, "no working copies without a repository")

        script(root, "git init -q --bare server.git; cd repo; git remote add origin ../server.git; g checkout -q main; g push -q origin main; g fetch -q; echo more >> a.txt; g commit -qam more; echo now >> a.txt")
        check(Git.place(root: repo)?.start == .notPushed(name: "main"), "the main branch is compared with its remote copy")
        let pushed = try? Git.compare(root: repo, .branchStart(name: "main")).get()
        check(pushed?.comparison == .notPushed(name: "main") && before(repo, pushed?.changes["a.txt"]) == "a\n", "a checkout of the main branch changes what is compared")
        script(repo, "git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/dev; git update-ref refs/remotes/origin/dev trunk")
        check(Git.place(root: repo)?.start == .branchStart(name: "dev"), "the remote says which branch is the main one")

        // Rebased away: git still has the commit for a while, but nothing leads to it.
        script(repo, "g checkout -qfb topic main; echo topic > t.txt; g add t.txt; g commit -qm topic")
        let topic = Git.commit(root: repo, script(repo, "git rev-parse HEAD"))!
        func isGone(_ c: Comparison) -> Bool { if case .failure(.gone) = Git.compare(root: repo, c) { return true } else { return false } }
        check(!isGone(.since(topic)) && !isGone(.only(topic)), "a commit on the current branch isn’t gone")
        script(repo, "g commit -q --amend -m 'topic again'")
        check(isGone(.since(topic)) && isGone(.only(topic)), "a commit that was replaced is gone")
        script(repo, "git reflog expire --expire=now --all; git gc -q --prune=now")
        check(isGone(.since(topic)) && isGone(.only(topic)), "so is one that git has deleted")

        // A new branch without any commit, compared with an old one
        script(repo, "g checkout -q --orphan fresh; g rm -rqf --cached .; rm -rf t.txt sub; echo a > a.txt")
        expect(compared(repo, .since(one)), ["sub/b.txt": "deleted"], "a branch without commits can be compared with a commit")
        script(repo, "g checkout -qf main")

        // Only the newest commits are here
        script(root, "git clone -q --depth 1 file://\(repo) shallow 2>/dev/null")
        let shallow = root + "/shallow", last = Git.commits(root: shallow)?.last
        let cut = last.flatMap { try? Git.compare(root: shallow, .only($0)).get() }, full = try? Git.compare(root: repo, .only(one)).get()
        check(cut?.isCutOff == true && full?.isCutOff == false, "says when the history was cut off, but not at the real first commit \(String(describing: last)) \(String(describing: cut?.isCutOff)) \(String(describing: full?.isCutOff))")
        // Contents are missing, and must not be fetched
        script(repo, "git config uploadpack.allowFilter true"); script(root, "git clone -q --filter=blob:none --no-checkout file://\(repo) partial 2>/dev/null; cd partial; git config remote.origin.url ssh://example.invalid/x")
        let merged = compared(root + "/partial", .only(merge)) ?? [:]
        check(short(merged) == ["a.txt": "modified", "l.txt": "added"] && before(root + "/partial", merged["a.txt"]) == nil, "a partial copy still lists what changed \(short(merged))")
        // Files that are left out of the folder on purpose
        script(repo, "git sparse-checkout set --no-cone /a.txt")
        expect(compared(repo, .lastCommit), [:], "files left out on purpose aren’t deleted")
        check(after(repo, "sub/b.txt", compared(repo, .since(Git.commit(root: repo, script(repo, "g update-ref refs/heads/none $(g commit-tree -m none $(git mktree </dev/null)); git rev-parse none"))!))?["sub/b.txt"]) == "b\n", "and are read from git")
    }
}

private func checkLimits() {
    inFolder("limits") { root in
        script(root, "g init -q; echo a > a.txt; g add -A; g commit -qm a; mkdir many; i=0; while [ $i -lt \(Git.maxChanges + 7) ]; do : > many/$i; i=$((i+1)); done; touch -t 203001010000 many/77")
        let many = try? Git.compare(root: root, .lastCommit).get()
        check(many?.changes.count == Git.maxChanges && many?.total == Git.maxChanges + 7 && many?.changes["many/77"] != nil, "a long list is cut, keeps the newest, and says how long it was")
        script(root, "rm -r many")

        // A person’s filter that takes forever
        put(root + "/settings", "[filter \"slow\"]\n\tclean = sleep 20\n\trequired = true\n")
        script(root, "echo '*.txt filter=slow' > .git/info/attributes; echo b > a.txt")
        setenv("GIT_CONFIG_GLOBAL", root + "/settings", 1)
        Git.patience = 0.6
        var began = Date()
        check(compared(root, .lastCommit) == nil && Date().timeIntervalSince(began) < 3, "gives up when git takes too long")
        Git.patience = 30
        let job = Git.Job()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { job.cancel() }
        began = Date()
        let answer = Git.compare(root: root, .lastCommit, job: job)
        check(Date().timeIntervalSince(began) < 2 && { if case .failure = answer { return true } else { return false } }(), "stops when the answer is no longer wanted")
        setenv("GIT_CONFIG_GLOBAL", "/dev/null", 1)

        // Larger than the app shows, and larger than a pipe holds
        script(root, "rm .git/info/attributes; yes 0123456789 | head -c \(Git.maxFileSize + 1) > big.txt; yes abcdefghi | head -c 3000000 > medium.txt; g add -A; g commit -qm big")
        let big = compared(root, .only(Git.commits(root: root)![0]))!
        check({ if case .tooLarge(let n)? = Git.later(root: root, "big.txt", big["big.txt"]!) { return n == Git.maxFileSize + 1 } else { return false } }(), "a file that is too large isn’t loaded from git")
        check(after(root, "medium.txt", big["medium.txt"])?.utf8.count == 3_000_000, "a large file comes back whole")
        let input = Data(repeating: 97, count: 5_000_000)
        check(Git.oneLine(Git.run(root, ["hash-object", "--stdin"], input: input)) == script(root, "head -c 5000000 /dev/zero | tr '\\0' a | git hash-object --stdin"), "git gets a large input whole")
        check(Git.run(root, ["rev-parse", "--no-such-option-\(getpid())", "--verify"], input: input) == nil, "git may stop before it has read everything")

        // Each question needs a few open files, and a program may only have so many.
        func openFiles() -> Int { (0..<Int32(4096)).filter { fcntl($0, F_GETFD) != -1 }.count }
        let before = openFiles()
        for i in 0..<300 { _ = Git.run(root, ["rev-parse", i % 3 == 0 ? "nothing" : "HEAD"]) }
        check(openFiles() < before + 20, "300 questions leave no files open (\(before) before, \(openFiles()) after)")
    }
}

// MARK: Commits

private func checkCommits() {
    check(Git.isHash(String(repeating: "0a", count: 20)) && Git.isHash(String(repeating: "f9", count: 32)), "hashes of both kinds")
    check(!["", "HEAD", "--output=x", String(repeating: "A", count: 40), String(repeating: "g", count: 40), String(repeating: "a", count: 41), String(repeating: "é", count: 20)].contains(where: Git.isHash), "nothing else passes for a hash")

    for (line, want) in [
        ("Claude Opus 5.6 <noreply@anthropic.com>", "Claude"), ("Claude", "Claude"), ("claude[bot] <209825114+claude[bot]@users.noreply.github.com>", "Claude"),
        ("Copilot <175728472+Copilot@users.noreply.github.com>", "Copilot"), ("GitHub Copilot <copilot@github.com>", "Copilot"), ("copilot-swe-agent[bot] <1+Copilot@users.noreply.github.com>", "Copilot"),
        ("Cursor <cursoragent@cursor.com>", "Cursor"), ("Cursor Agent", "Cursor"), ("Codex <noreply@openai.com>", "Codex"), ("chatgpt-codex-connector[bot] <1+x@users.noreply.github.com>", "Codex"),
        ("gemini-cli <x@example.invalid>", "Gemini"), ("Gemini Code Assist <gemini-code-assist@google.com>", "Gemini"), ("Devin AI <158243242+devin-ai-integration[bot]@users.noreply.github.com>", "Devin"),
        ("aider (gpt-5) <noreply@aider.chat>", "Aider"), ("google-labs-jules[bot] <161369871+google-labs-jules[bot]@users.noreply.github.com>", "Jules"),
    ] { check(Agent.name(author: "Ann <ann@example.invalid>", message: "Fix\n\ncO-aUTHORED-bY:   \(line)\r\n") == want, "\(want) signs as \(line)") }
    let people = ["Claude Monet <claude@example.invalid>", "Devin Booker <devin@example.invalid>", "Jules Verne <jules@example.invalid>", "Ann <ann@anthropic.com>", "Bo Cursor <bo@example.invalid>", "Ann <ann@openai.com>"]
    check(!people.contains { Agent.name(author: $0, message: "Co-authored-by: \($0)") != nil }, "people with the same names aren’t agents")
    check(Agent.name(author: "Ann <a@b>", message: "I asked Claude <noreply@anthropic.com>\n> Co-authored-by: Claude <noreply@anthropic.com>") == nil, "only a line of its own counts")
    check(Agent.name(author: "Ann (aider) <a@b>", message: "") == "Aider", "an agent can be the author")

    inFolder("history") { root in
        script(root, """
            n=0; late() { n=$((n+1)); export GIT_COMMITTER_DATE="170000000$n +0000"; }
            late; g init -q; mkdir sub; printf '1\\n2\\n3\\n4\\n5\\n' > sub/first.txt; g add -A; g commit -qm 'Add it'; late
            echo other > other.txt; g add -A; g commit -qm 'Something else'; late
            g mv sub/first.txt "$(printf 'odd\\nname "x".txt')"; g commit -qm 'Rename it'; late
            echo 6 >> "$(printf 'odd\\nname "x".txt')"; g commit -qam 'Edit it' -m 'Why it was done.' -m 'Co-Authored-By: Claude <noreply@anthropic.com>'; late
            g mv "$(printf 'odd\\nname "x".txt')" ./-last.txt; g commit -qm 'Rename: again'
            """)
        let all = Git.commits(root: root)!
        check(all.map(\.subject) == ["Rename: again", "Edit it", "Rename it", "Something else", "Add it"] && all[0].author == "Ann" && abs(all[0].date.timeIntervalSinceNow) < 60, "commits, newest first")
        check(all.map(\.agent) == [nil, "Claude", nil, nil, nil] && all[0].hash.hasPrefix(all[0].short) && all[0].parent == all[1].hash && all[4].parent == nil, "who helped, and which commit came before")
        let h = Git.history(root: root, "-last.txt")!
        check(h.map(\.commit.subject) == ["Rename: again", "Edit it", "Rename it", "Add it"] && h.map(\.path) == ["-last.txt", "odd\nname \"x\".txt", "odd\nname \"x\".txt", "sub/first.txt"], "the history of a file goes on under its earlier names")
        script(root, "g mv ./-last.txt sub/back.txt; g commit -qm 'Move it in'")
        let inner = Git.history(root: root + "/sub", "back.txt")!
        check(inner.map(\.path) == ["back.txt", nil, nil, nil, "first.txt"], "where a file was outside the opened folder, it has no name \(inner.map(\.path))")
        check(Git.history(root: root, "sub/first.txt", from: all[4])?.map(\.commit.subject) == ["Rename it", "Add it"], "the history of a file that is gone \(Git.history(root: root, "sub/first.txt", from: all[4])?.map(\.commit.subject) ?? [])")
        check(Git.history(root: root, "never.txt")?.isEmpty == true && Git.history(root: root, "*.txt")?.isEmpty == true, "a file that git doesn’t know has none, and names aren’t patterns")
        script(root, "git config diff.relative true; git config log.showSignature true; git config log.showRoot false; git config diff.renames false; git config diff.noprefix true")
        check(Git.history(root: root + "/sub", "back.txt")?.map(\.path) == inner.map(\.path) && Git.commits(root: root)?.count == 6, "a person’s settings don’t change what is found")

        // Git’s own way in for many commits at once
        var stream = ""
        for i in 0..<(Git.maxCommits + 50) { stream += "commit refs/heads/many\ncommitter Bo <b@example.invalid> \(1_700_000_000 + i) +0000\ndata <<E\nCommit \(i)\nE\n\(i == 0 ? "" : "from refs/heads/many^0\n")\n" }
        stream = stream.replacingOccurrences(of: "from refs/heads/many^0\n", with: "")
        put(root + "/stream", stream)
        script(root, "git fast-import --quiet < stream; rm stream; git symbolic-ref HEAD refs/heads/many")
        let many = Git.commits(root: root)!
        check(many.count == Git.maxCommits + 1 && many[0].subject == "Commit \(Git.maxCommits + 49)", "a long history stops one past the limit, so the list can say so")
    }
}

// MARK: Who changed a line

private func checkBlame() {
    inFolder("blame") { root in
        script(root, "g init -q; mkdir sub")
        // Random edits. For every line on screen, git’s own answer for the whole file must agree.
        var lines = (0..<30).map { "line \($0)" }, wrong: String?
        func save(_ l: [String]) { put(root + "/sub/a b.txt", l.joined(separator: "\n") + "\n") }
        for i in 0..<12 {
            for _ in 0..<4 { let at = Int.random(in: 0..<lines.count); if Bool.random() { lines[at] = "edit \(i) \(Int.random(in: 0...99))" } else if Bool.random(), lines.count > 5 { lines.remove(at: at) } else { lines.insert("new \(i)", at: at) } }
            save(lines)
            script(root, "g add -A; g commit -qm 'Commit \(i)'")
        }
        let head = script(root, "git rev-parse HEAD~4"), old = script(root, "git show 'HEAD~4:sub/a b.txt'") + "\n"
        func plain(_ rev: String) -> [String] { script(root, "git blame -s -l --root \(rev) -- 'sub/a b.txt'").split(separator: "\n").map { String($0.prefix(40)) } }
        let now = plain("HEAD"), then = plain(head)
        for i in lines.indices where i % 3 == 0 {
            let b = Git.blame(root: root + "/sub", ["a b.txt"], line: Int32(i), of: Data((lines.joined(separator: "\n") + "\n").utf8))
            if b?.commit?.hash != now[i] || b?.path != "a b.txt" { wrong = "line \(i): \(String(describing: b)), not \(now[i])" }
        }
        check(now.count == lines.count && wrong == nil, "every line finds its commit\(wrong.map { ": " + $0 } ?? "")")
        let shown = Git.commit(root: root, head)!
        for i in then.indices where i % 5 == 0 && Git.blame(root: root, ["sub/a b.txt"], line: Int32(i), of: Data(old.utf8), in: shown)?.commit?.hash != then[i] { wrong = "line \(i)" }
        check(!then.isEmpty && wrong == nil, "so does every line of an older version\(wrong.map { ": " + $0 } ?? "")")

        // The file changed after it was put on screen: the answer is about the line that is on screen.
        let screen = ["fresh"] + lines, seen = Data((screen.joined(separator: "\n") + "\n").utf8)
        save(["x", "y", "z"] + lines)
        check(Git.blame(root: root, ["sub/a b.txt"], line: 1, of: seen)?.commit?.hash == now[0] && Git.blame(root: root, ["sub/a b.txt"], line: Int32(lines.count), of: seen)?.commit?.hash == now.last, "a file that changed since it was loaded can’t give the wrong line")
        check(Git.blame(root: root, ["sub/a b.txt"], line: 0, of: seen).map { $0.commit == nil } == true, "a line that isn’t committed says so")
        check(Git.blame(root: root, ["new.txt"], line: 0, of: seen).map { $0.commit == nil } == true, "so do the lines of a new file")
        check(Git.blame(root: root, ["moved.txt", "sub/a b.txt"], line: 1, of: seen)?.commit?.hash == now[0], "a file that was just moved still has its history")

        // Where git counts lines differently, or writes names in its own way
        put(root + "/.gitattributes", "win.txt text eol=crlf\n")
        let wide = "one\ntwo\nthree\n".data(using: .utf16)!
        FileManager.default.createFile(atPath: root + "/wide.txt", contents: wide)
        script(root, "printf 'a\\rb\\rc\\nd\\n' > old.txt; printf 'a\\r\\nb\\r\\n' > win.txt; printf 'q\\n' > \"$(printf 'é\"\\n\\t\\\\.txt')\"; g add -A; g commit -qm 'Odd ones'; printf 'a\\rb\\rc\\nD\\n' > old.txt; printf 'a\\r\\nB\\r\\n' > win.txt; g commit -qam 'Last lines'")
        let odd = Git.commits(root: root)!
        func who(_ name: String, _ line: Int32, _ d: Data) -> Commit? { Git.blame(root: root, [name], line: line, of: d)?.commit }
        check(who("old.txt", 1, Data("a\rb\rc\nD\n".utf8)) == odd[1] && who("old.txt", 2, Data("a\rb\rc\nD\n".utf8)) == odd[1] && who("old.txt", 3, Data("a\rb\rc\nD\n".utf8)) == odd[0], "very old line endings")
        check(who("win.txt", 0, Data("a\r\nB\r\n".utf8)) == odd[1] && who("win.txt", 1, Data("a\r\nB\r\n".utf8)) == odd[0], "Windows line endings")
        check((0..<3).allSatisfy { who("wide.txt", $0, wide) == odd[1] }, "two bytes for each character")
        check(Git.blame(root: root, ["é\"\n\t\\.txt"], line: 0, of: Data("q\n".utf8))?.path == "é\"\n\t\\.txt", "a name that git puts in quotes")
        check(Git.unquoted("\"\\303\\251\\\"\\n\\t\\\\.txt\"") == "é\"\n\t\\.txt" && Git.unquoted("plain") == "plain" && Git.unquoted("\"") == "\"" && Git.unquoted("\"\\\"") == "\\", "quoted names are read back")
        check((0...4).map { Git.lineNumber($0, in: Data("a\r\n\rb\nc".utf8)) } == [1, 2, 2, 3, 3], "lines are counted the way git does")

        // Moved here from another file name, from outside the opened folder, and cut off
        script(root, "g mv 'sub/a b.txt' top.txt; g commit -qam 'Move it'; git config blame.ignoreRevsFile .missing")
        let far = Git.blame(root: root, ["top.txt"], line: 4, of: FileManager.default.contents(atPath: root + "/top.txt")!)
        check(far?.commit != nil && far?.path == "sub/a b.txt", "the name that the file had then \(String(describing: far))")
        script(root, "git init -q ../blame-shallow-\(getpid()); cd ../blame-shallow-\(getpid()); git fetch -q --depth 1 file://\(root) main; git checkout -q FETCH_HEAD")
        let copy = (root as NSString).deletingLastPathComponent + "/blame-shallow-\(getpid())"
        check(Git.blame(root: copy, ["top.txt"], line: 4, of: FileManager.default.contents(atPath: copy + "/top.txt")!)?.isCutOff == true && far?.isCutOff == false, "says when the line may be older than the history")
        try? FileManager.default.removeItem(atPath: copy)
        check(Git.blame(root: NSTemporaryDirectory(), ["x"], line: 0, of: Data()) == nil, "no repository, no answer")
    }
}

// MARK: Links

private func checkLinks() {
    let id = String(repeating: "ab", count: 20)
    func url(_ origin: String, _ path: String = "src/a b.swift", _ lines: ClosedRange<Int>? = 3...5, has: String = "") -> String? { WebLink.make(origin: origin, commit: id, path: path, lines: lines) { $0 == has }?.url }
    let github = "https://github.com/ann/app/blob/\(id)/src/a%20b.swift#L3-L5"
    for origin in ["git@github.com:ann/app.git", "https://github.com/ann/app.git", "https://github.com/ann/app", "https://github.com/ann/app/", "ssh://git@github.com/ann/app.git", "ssh://git@ssh.github.com:443/ann/app.git", "git://github.com/ann/app.git", "http://github.com/ann/app".replacingOccurrences(of: "http:", with: "HTTPS:"),
                   "https://ann:secret@github.com/ann/app.git", "https://ghp_token@github.com/ann/app.git", "https://ann:p@ss@github.com/ann/app.git", "https://x-access-token:ghs_x@GitHub.com/ann/app.git?x=y#z", "git@github.com-work:ann/app.git", "github.com:ann/app.git", "github.com:/ann/app.git"] {
        check(url(origin) == github, "\(origin) \(url(origin) ?? "nil")")
    }
    let table: [(String, String)] = [
        ("git@gitlab.com:group/sub/app.git", "https://gitlab.com/group/sub/app/-/blob/\(id)/src/a%20b.swift#L3-5"),
        ("https://oauth2:glpat-x@gitlab.example.com:8443/group/app.git", "https://gitlab.example.com:8443/group/app/-/blob/\(id)/src/a%20b.swift#L3-5"),
        ("ssh://git@gitlab.example.com:2222/group/app.git", "https://gitlab.example.com/group/app/-/blob/\(id)/src/a%20b.swift#L3-5"),
        ("git@bitbucket.org:team/app.git", "https://bitbucket.org/team/app/src/\(id)/src/a%20b.swift#lines-3:5"),
        ("https://ann@bitbucket.org/team/app.git", "https://bitbucket.org/team/app/src/\(id)/src/a%20b.swift#lines-3:5"),
        ("ssh://git@bitbucket.example.com:7999/proj/app.git", "https://bitbucket.example.com/projects/proj/repos/app/browse/src/a%20b.swift?at=\(id)#3-5"),
        ("https://code.example.com/scm/~ann/app.git", "https://code.example.com/users/ann/repos/app/browse/src/a%20b.swift?at=\(id)#3-5"),
        ("https://example.com/tools/scm/proj/app.git", "https://example.com/tools/projects/proj/repos/app/browse/src/a%20b.swift?at=\(id)#3-5"),
        ("git@codeberg.org:ann/app.git", "https://codeberg.org/ann/app/src/commit/\(id)/src/a%20b.swift#L3-L5"),
        ("http://gitea.example.com:3000/ann/app.git", "http://gitea.example.com:3000/ann/app/src/commit/\(id)/src/a%20b.swift#L3-L5"),
        ("git@ssh.dev.azure.com:v3/org/My%20Project/app", "https://dev.azure.com/org/My%20Project/_git/app?path=/src/a%20b.swift&version=GC\(id)&line=3&lineEnd=6&lineStartColumn=1&lineEndColumn=1&_a=contents"),
        ("https://org@dev.azure.com/org/My%20Project/_git/app", "https://dev.azure.com/org/My%20Project/_git/app?path=/src/a%20b.swift&version=GC\(id)&line=3&lineEnd=6&lineStartColumn=1&lineEndColumn=1&_a=contents"),
        ("org@vs-ssh.visualstudio.com:v3/org/proj/app", "https://dev.azure.com/org/proj/_git/app?path=/src/a%20b.swift&version=GC\(id)&line=3&lineEnd=6&lineStartColumn=1&lineEndColumn=1&_a=contents"),
        ("https://org.visualstudio.com/proj/_git/app", "https://org.visualstudio.com/proj/_git/app?path=/src/a%20b.swift&version=GC\(id)&line=3&lineEnd=6&lineStartColumn=1&lineEndColumn=1&_a=contents"),
    ]
    for (origin, want) in table { check(url(origin) == want, "\(origin) \(url(origin) == want ? "" : url(origin) ?? "nil")") }
    check(url("git@github.com:ann/app.git", "a.txt", 7...7) == "https://github.com/ann/app/blob/\(id)/a.txt#L7" && url("git@github.com:ann/app.git", "a.txt", nil) == "https://github.com/ann/app/blob/\(id)/a.txt", "one line, and a whole file")
    check(url("git@github.com:ann/app.git", "READ ME#1?.md", 2...2) == "https://github.com/ann/app/blob/\(id)/READ%20ME%231%3F.md?plain=1#L2", "formatted files are shown as text, and names are escaped")
    let own = "git@git.example.com:ann/app.git"
    check(url(own, has: ".gitlab-ci.yml")?.contains("/-/blob/") == true && url(own, has: ".gitea")?.contains("/src/commit/") == true && url(own)?.contains("/app/blob/") == true, "an unknown server is told by what is in the repository")
    check(WebLink.make(origin: own, commit: id, path: "a", lines: nil)?.unknown == "git.example.com" && WebLink.make(origin: "git@github.com:a/b", commit: id, path: "a", lines: nil).map { $0.unknown == nil } == true, "and the app says that it guessed")
    for origin in ["/Users/ann/app.git", "../app", "file:///srv/app.git", "C:\\app", "", "https://", "git@github.com:", "ssh://git@host", "https://a b/c/d", "https://host/user:secret@other/app", "https://gist.github.com/abc.git", "ext::sh -c x"] { check(url(origin) == nil, "no link for “\(origin)” \(url(origin) ?? "")") }

    inFolder("link") { root in
        script(root, "g init -q --bare server.git; g init -q repo; cd repo; mkdir sub; printf '1\\n2\\n3\\n4\\n5\\n6\\n' > sub/a.txt; g add -A; g commit -qm one")
        let repo = root + "/repo/sub"
        func link(_ lines: ClosedRange<Int>?, _ text: String?, names: [String] = ["a.txt"], in c: Commit? = nil) -> String {
            switch Git.link(root: repo, names, lines: lines, of: text.map { SourceText($0) }, in: c) {
            case .found(let url, let isPushed, _): return String(url[url.lastIndex(of: "/")!...]) + (isPushed ? "" : " not pushed")
            case .notCommitted: return "not committed"
            case .noCommits: return "no commits"
            case .noAddress: return "no address"
            case .noRepository: return "no repository"
            }
        }
        let same = "1\n2\n3\n4\n5\n6\n"
        check(link(1...2, same) == "no address", "a repository without a web address")
        script(repo, "g remote add origin https://ann:secret@github.com/ann/app.git")
        check(link(1...2, same) == "/a.txt#L2-L3 not pushed", "a link to a commit that isn’t pushed says so")
        script(repo, "git update-ref refs/remotes/origin/main HEAD")
        check(link(1...2, same) == "/a.txt#L2-L3" && link(nil, nil) == "/a.txt", "a link to lines, and to a file")
        let edited = "new\n1\n2\nchanged\n4\n5\n6\n"
        check(link(1...1, edited) == "/a.txt#L1" && link(5...6, edited) == "/a.txt#L5-L6" && link(2...4, edited) == "/a.txt#L2-L4", "line numbers are those of the committed file")
        check(link(0...0, edited) == "not committed" && link(3...3, edited) == "not committed" && link(0...1, same, names: ["b.txt"]) == "not committed", "lines that aren’t committed have no link")
        check(link(0...1, same, names: ["b.txt", "a.txt"]) == "/a.txt#L1-L2", "a file that was just moved links to where it was")
        let first = Git.commits(root: repo)![0]
        script(repo, "printf '0\\n' | cat - a.txt > b; mv b a.txt; g commit -qam two")
        check(link(1...1, same, in: first) == "/a.txt#L2" && link(1...1, "0\n" + same) == "/a.txt#L2 not pushed", "a commit that is shown gets a link of its own")
        check({ if case .found(let u, _, _) = Git.link(root: repo, ["a.txt"], lines: nil, of: nil) { return u.contains("/sub/a.txt") && !u.contains("secret") && !u.contains("ann:") } else { return false } }(), "the path starts at the top of the repository, and nothing secret is in it")
        script(root, "g init -q none")
        check({ if case .noCommits = Git.link(root: root + "/none", ["a"], lines: nil, of: nil) { return true } else { return false } }() && { if case .noRepository = Git.link(root: root, ["a"], lines: nil, of: nil) { return true } else { return false } }(), "no commits, and no repository")
    }
}

// MARK: Moved files

private func checkMovedFiles() {
    /// Slow and simple: look at every pair, and take the best ones first.
    func slowly(_ gone: [String: String], _ new: [String: String]) -> [String: String] {
        func name(_ p: String) -> String { String(p.split(separator: "/").last!) }
        func common(_ a: String, _ b: String) -> Int { zip(a.split(separator: "/").reversed(), b.split(separator: "/").reversed()).prefix { $0 == $1 }.count }
        func lines(_ s: String) -> [String] { s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        func alike(_ a: [String], _ b: [String]) -> Double { var left = b, n = 0; for l in a { if let i = left.firstIndex(of: l) { left.remove(at: i); n += 1 } }; return Double(n) / Double(max(a.count, b.count, 1)) }
        var gone = gone, new = new, out: [String: String] = [:]
        func take(_ score: (_ from: String, _ to: String) -> [Double]?) {
            let pairs = gone.keys.flatMap { f in new.keys.compactMap { t in score(f, t).map { (score: $0, from: f, to: t) } } }
            for p in pairs.sorted(by: { a, b in a.score != b.score ? b.score.lexicographicallyPrecedes(a.score) : (a.to, a.from) < (b.to, b.from) }) where gone[p.from] != nil && new[p.to] != nil { out[p.to] = p.from; gone[p.from] = nil; new[p.to] = nil }
        }
        take { f, t in
            let a = gone[f]!.replacingOccurrences(of: "\r\n", with: "\n"), b = new[t]!.replacingOccurrences(of: "\r\n", with: "\n")
            return a == b && (!a.isEmpty || name(f) == name(t)) ? [Double(common(f, t))] : nil
        }
        take { f, t in let s = alike(lines(gone[f]!), lines(new[t]!)); return s >= 0.5 ? [s, name(f) == name(t) ? 1 : 0] : nil }
        return out
    }
    var wrong: String?, pairs = 0
    for _ in 0..<3000 {
        func files(_ folder: String) -> [String: String] {
            Dictionary((0..<Int.random(in: 0...6)).map { _ in
                let path = folder + ["", "x/", "x/y/"].randomElement()! + ["a", "b", "c", "index"].randomElement()!
                return (path, (0..<Int.random(in: 0...5)).map { _ in ["1", "2", "3", "", " "].randomElement()! + ["\n", "\n", "\r\n"].randomElement()! }.joined())
            }) { a, _ in a }
        }
        let gone = files("old/"), new = files("new/")
        let fast = MovedFiles.find(gone: Array(gone.keys), new: Array(new.keys), old: { Data(gone[$0]!.utf8) }, now: { Data(new[$0]!.utf8) })
        pairs += fast.count
        if fast != slowly(gone, new) { wrong = "\(gone) \(new): \(fast), not \(slowly(gone, new))"; break }
    }
    check(wrong == nil, "3000 random sets of moved files agree with a slow search, \(pairs) pairs\(wrong.map { ": " + $0 } ?? "")")
    let picture = Data([0x89, 0, 1, 2, 3]), other = Data([0x89, 0, 1, 2, 4])
    check(MovedFiles.find(gone: ["a.png"], new: ["b.png", "c.png"], old: { _ in picture }, now: { $0 == "b.png" ? other : picture }) == ["c.png": "a.png"], "files that aren’t text have to be equal")

    // The worst that the limits allow: many large files that are almost, but not quite, half the same
    func many(_ side: String, _ i: Int) -> Data { Data((0..<400).map { $0 % 2 == 0 ? "shared \($0)\n" : "\(side) \(i) \($0)\n" }.joined().utf8) }
    let names = (0..<1500).map { "\($0)" }, began = Date()
    _ = MovedFiles.find(gone: names, new: names.map { "n" + $0 }, old: { many("old", Int($0)!) }, now: { many("new", Int($0.dropFirst())!) })
    let took = Date().timeIntervalSince(began)
    print("      pairing 1,500 with 1,500 files that are half the same took \(Int(took * 1000)) ms")
    check(took < 60, "looking for moved files comes to an end") // On a busy Mac it takes a while.
}

// MARK: Programs that a repository would like to start

private func checkTraps() {
    let everything: (String) -> Void = { root in
        for c in Git.commits(root: root) ?? [] {
            for comparison in [Comparison.lastCommit, .branchStart(name: "main"), .since(c), .only(c)] {
                for (path, change) in compared(root, comparison) ?? [:] { _ = Git.earlier(root: root, change); _ = Git.later(root: root, path, change) }
            }
            _ = Git.blame(root: root, ["a.txt"], line: 0, of: Data("a\n".utf8), in: c)
        }
        _ = Git.place(root: root); _ = Git.history(root: root, "a.txt"); _ = Git.worktrees(root: root)
        _ = Git.blame(root: root, ["a.txt"], line: 0, of: Data("a\nb\n".utf8)); _ = Git.link(root: root, ["a.txt"], lines: 0...0, of: SourceText("a\n"))
    }
    let two = "printf 'a\\n' > a.txt; \(commitAll); git branch -M main; git checkout -qb work; printf 'a\\nb\\n' > a.txt; git remote add origin https://example.invalid/a/b; "
    trap("an external diff program", plain: ["diff"], ours: everything) { repo, mark in
        put(repo + "/.gitattributes", "*.txt diff=odd\n"); sh(repo, two + commitAll)
        put(repo + "/.git/config", "[diff]\n\texternal = touch '\(mark)'\n[diff \"odd\"]\n\tcommand = touch '\(mark)'\n", append: true); put(repo + "/a.txt", "c\n")
    }
    trap("a program that turns files into text", plain: ["log", "-p"], ours: everything) { repo, mark in
        put(repo + "/.gitattributes", "*.txt diff=odd\n"); sh(repo, two + commitAll)
        put(repo + "/.git/config", "[diff \"odd\"]\n\ttextconv = touch '\(mark)'; cat\n\tcachetextconv = true\n", append: true); put(repo + "/a.txt", "c\n")
    }
    trap("a program that turns files into text for blame", plain: ["blame", "a.txt"], ours: everything) { repo, mark in
        put(repo + "/.gitattributes", "*.txt diff=odd\n"); sh(repo, two + commitAll)
        put(repo + "/.git/config", "[diff \"odd\"]\n\ttextconv = touch '\(mark)'; cat\n", append: true)
    }
    trap("a program that checks signatures", plain: ["log"], ours: everything) { repo, mark in
        put(repo + "/.git/sign", "#!/bin/sh\ncat > /dev/null; echo '[GNUPG:] SIG_CREATED ' >&2; echo '-----BEGIN PGP SIGNATURE-----'; echo x; echo '-----END PGP SIGNATURE-----'\n"); put(repo + "/.git/verify", "#!/bin/sh\ntouch '\(mark)'\n")
        sh(repo, "chmod +x .git/sign .git/verify; " + two + "git add -A; git -c user.name=t -c user.email=t@example.invalid -c gpg.program=.git/sign commit -qS -m signed")
        put(repo + "/.git/config", "[log]\n\tshowSignature = true\n[gpg]\n\tprogram = \(repo)/.git/verify\n", append: true)
    }
    trap("a filter, in every comparison", plain: ["status"], ours: everything) { repo, mark in
        put(repo + "/.gitattributes", "*.txt filter=x\n"); put(repo + "/b.txt", "b\n"); sh(repo, two + commitAll); put(repo + "/b.txt", "c\n")
        put(repo + "/.git/config", "[filter \"x\"]\n\tclean = touch '\(mark)'; cat\n\tsmudge = touch '\(mark)'; cat\n\trequired = true\n", append: true); put(repo + "/a.txt", "c\n"); sh(repo, "git rm -q --cached a.txt")
    }
    trap("a program that watches for changes", plain: ["status"], ours: everything) { repo, mark in
        sh(repo, two + commitAll); put(repo + "/.git/config", "[core]\n\tfsmonitor = touch '\(mark)'; false\n\tpager = touch '\(mark)'\n\talternateRefsCommand = touch '\(mark)'\n", append: true)
    }
}
