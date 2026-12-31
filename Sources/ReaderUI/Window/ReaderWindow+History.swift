import AppKit
import ReaderCore

extension Commit {
    var age: String {
        let seconds = -date.timeIntervalSinceNow
        for (size, name) in [(31_557_600.0, "year"), (2_629_800, "month"), (604_800, "week"), (86_400, "day"), (3_600, "hour"), (60, "minute")] where seconds >= size {
            let n = Int(seconds / size)
            return "\(n) \(name)\(n == 1 ? "" : "s") ago"
        }
        return "just now"
    }
    /// Everything but the subject.
    var about: String { author.shortened(30) + (agent.map { " with \($0)" } ?? "") + ", \(age), \(short)" }
}

/// What git knows about the folder and its files: branches, commits, who changed a line, and links to the code.
extension ReaderWindow {
    /// The branch, the commits or the staged files may be others now.
    func gitChanged() {
        guard let root = workspace?.root else { return }
        refreshGit()
        gitPlace.ask { [weak self] job in
            let place = Git.place(root: root, job: job)
            return {
                guard let self else { return }
                self.place = place
                self.window?.subtitle = place?.branch ?? place?.commit ?? ""
                self.updateCompare()
            }
        }
    }

    // MARK: Commits

    /// Lists commits in the quick-open box, the newest first. `path` is the name that a file had in each.
    func showCommits(_ placeholder: String, none: String, load: @escaping (Git.Job) -> [(commit: Commit, path: String?)]?, choose: @escaping (_ commit: Commit, _ path: String?) -> Void) {
        guard let window else { return }
        let job = Git.Job()
        let visit = quickOpen.show(QuickList(placeholder: "Looking for commits…", onClose: job.cancel), over: window)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = load(job) ?? [], all = Array(found.prefix(Git.maxCommits)), isCut = found.count > all.count
            let details = all.map(\.commit.about), names = zip(all, details).map { "\($0.commit.subject) \($1) \($0.commit.hash)" }
            DispatchQueue.main.async {
                self?.quickOpen.update(visit, QuickList(placeholder: all.isEmpty ? none : placeholder + (isCut ? " (newest \(Git.maxCommits.formatted()))" : ""), names: names, keepsOrder: true, limit: Git.maxCommits,
                                                       row: { i, _ in .init(title: all[i].commit.subject, detail: details[i], detailAtEnd: true, tip: all[i].commit.subject) },
                                                       open: { choose(all[$0].commit, all[$0].path) }))
            }
        }
    }

    /// The names that git may know the open file by: a file that was just moved is only known by its old one.
    private var names: [String] { current.map { [$0] + (shownChange?.movedFrom.map { [$0] } ?? []) } ?? [] }

    @objc func showHistory() {
        guard let root = workspace?.root, let current else { return }
        let names = names, shown = shownCommit
        showCommits("Commits that changed \(current.lastComponent)", none: "No commits have changed this file", load: { job in
            names.lazy.compactMap { Git.history(root: root, $0, from: shown, job: job) }.first { !$0.isEmpty }
        }) { [weak self] commit, path in self?.compare(with: .only(commit), thenOpen: path.map { ($0, .firstChange) }) }
    }

    // MARK: One line

    /// Stops what is still being looked up about a line, and closes its box.
    func endLineJob() {
        lineJob?.cancel()
        lineJob = nil
        blame?.popover.close()
        blame = nil
    }
    /// Asks something about the text on screen. The answer is dropped when another file or version is shown by then.
    private func ask<Answer>(_ question: @escaping (_ root: String, _ job: Git.Job) -> Answer, _ use: @escaping (Answer) -> Void) {
        guard let root = workspace?.root else { return }
        endLineJob()
        let job = Git.Job()
        lineJob = job
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let answer = question(root, job)
            DispatchQueue.main.async {
                guard let self, job === self.lineJob else { return }
                self.lineJob = nil
                self.notice = nil
                self.updateHeader()
                use(answer)
            }
        }
    }

    @objc func showBlame() {
        if code.isPreviewing { notify("Choose Show Source to pick a line"); return }
        guard !isLoading, case .content(let data) = code.document.marking, !code.textView.rows.isEmpty else { notify("There are no lines here to look up"); return }
        let place = code.textView.selectedRange().location, row = code.textView.rows[code.textView.row(at: place)]
        guard row.isCurrent else { notify(row.kind == .removed ? "This line was removed. Click a line that is still here" : "Click a line first"); return }
        let names = names, shown = shownCommit
        notify("Looking up line \(row.line + 1)…")
        ask({ root, job in Git.blame(root: root, names, line: row.line, of: data, in: shown, job: job) }) { [weak self] found in
            guard let self else { return }
            guard let found else { self.notify("Git doesn’t know who changed this line"); return }
            let box = BlamePopover(found, onShow: { [weak self] in
                guard let commit = found.commit else { return }
                self?.compare(with: .only(commit), thenOpen: found.path.map { ($0, .match(line: found.line, text: "")) })
            }, onCopy: { [weak self] in
                self?.copy(found.commit?.hash ?? "")
                self?.notify("Hash copied")
            })
            self.blame = box
            if self.window?.isVisible == true { box.popover.show(relativeTo: self.code.selectionRect, of: self.code.textView, preferredEdge: .maxY) }
        }
    }

    @objc func copyLink() {
        guard !isLoading, current != nil else { return }
        var text: SourceText?, lines: ClosedRange<Int>?, data: Data?
        if !code.isPreviewing, case .content(let d) = code.document.marking, let s = code.selectedLines() {
            if s.removed { notify("This line was removed. Select lines that are still here"); return }
            (data, lines) = (d, (s.first - 1)...(s.last - 1))
        }
        let names = names, shown = shownCommit
        ask({ root, job -> Git.Link in
            text = data.flatMap { SourceText(data: $0) }
            return Git.link(root: root, names, lines: lines, of: text, in: shown, job: job)
        }) { [weak self] link in
            guard let self else { return }
            switch link {
            case .found(let url, let isPushed, let unknown):
                self.copy(url)
                self.notify("Link copied." + (isPushed ? "" : " This commit doesn’t look pushed yet, so it may not open.") + (unknown.map { " \($0) isn’t a server CodeLurk knows, so check it." } ?? ""))
            case .notCommitted: self.notify(lines == nil ? "This file isn’t committed yet, so there is nothing to link to" : "These lines aren’t committed yet, so there is nothing to link to")
            case .noCommits: self.notify("There are no commits here yet, so there is nothing to link to")
            case .noAddress: self.notify("Git has no web address for this repository (the remote called “origin”)")
            case .noRepository: self.notify("This folder isn’t in a git repository, so there is nothing to link to")
            }
        }
    }

    // MARK: Worktrees

    @objc func showWorktrees() {
        guard let root = workspace?.root else { return }
        ask({ root, job in Git.worktrees(root: root, job: job) }) { [weak self] found in
            guard let self, let window = self.window, root == self.workspace?.root else { return }
            guard let found else { self.notify("This folder isn’t in a git repository, so it has no worktrees"); return }
            guard found.count > 1 else { self.notify("This is the only worktree of this repository"); return }
            func title(_ t: Git.Worktree) -> String { t.branch ?? "No branch, at \(t.commit.prefix(7))" }
            func folder(_ t: Git.Worktree) -> String { (t.path as NSString).abbreviatingWithTildeInPath }
            self.quickOpen.show(QuickList(placeholder: "Open a worktree in its own window", names: found.map { title($0) + " " + folder($0) }, keepsOrder: true, limit: found.count, truncation: .byTruncatingMiddle,
                                          row: { i, _ in .init(title: title(found[i]), detail: folder(found[i]) + (found[i].isHere ? "  (this one)" : ""), tip: found[i].path) },
                                          open: { self.onOpenFolder?(URL(fileURLWithPath: found[$0].path)) }), over: window)
        }
    }

    func validateHistory(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(showHistory), #selector(copyLink): return current != nil
        case #selector(showBlame): return !code.textView.rows.isEmpty
        case #selector(showWorktrees): return workspace != nil
        default: return nil
        }
    }
}
