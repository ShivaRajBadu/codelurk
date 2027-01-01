/// What git knows about the folder and its files: branches, commits, who changed a line, and links to the code.
extension Desk {
    /// The branch, the commits or the staged files may be others now.
    public func gitChanged() {
        guard let root else { return }
        refreshGit()
        gitPlace.ask { [weak self] job in
            let place = Git.place(root: root, job: job)
            return {
                guard let self else { return }
                self.place = place
                self.view?.updateComparisons()
                self.view?.update()
            }
        }
    }

    // MARK: Commits

    /// Lists commits in the quick-open box, the newest first. `path` is the name that a file had in each.
    func showCommits(_ placeholder: String, none: String, load: @escaping (Git.Job) -> [(commit: Commit, path: String?)]?, choose: @escaping (_ commit: Commit, _ path: String?) -> Void) {
        let job = Git.Job()
        let visit = quick.show(QuickList(placeholder: "Looking for commits…", onClose: job.cancel))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = load(job) ?? [], all = Array(found.prefix(Git.maxCommits)), isCut = found.count > all.count
            let details = all.map(\.commit.about), names = zip(all, details).map { "\($0.commit.subject) \($1) \($0.commit.hash)" }
            Answers.queue.async {
                self?.quick.update(visit, QuickList(placeholder: all.isEmpty ? none : placeholder + (isCut ? " (newest \(Git.maxCommits.forPeople))" : ""), names: names, keepsOrder: true, limit: Git.maxCommits,
                                                    row: { i, _ in .init(title: all[i].commit.subject, detail: details[i], detailAtEnd: true, tip: all[i].commit.subject) },
                                                    open: { choose(all[$0].commit, all[$0].path) }))
            }
        }
    }

    /// The names that git may know the open file by: a file that was just moved is only known by its old one.
    private var names: [String] { current.map { [$0] + (shownChange?.movedFrom.map { [$0] } ?? []) } ?? [] }

    func showHistory() {
        guard let root, let current else { return }
        let names = names, shown = shownCommit
        showCommits("Commits that changed \(current.lastPart)", none: "No commits have changed this file", load: { job in
            names.lazy.compactMap { Git.history(root: root, $0, from: shown, job: job) }.first { !$0.isEmpty }
        }) { [weak self] commit, path in self?.compare(with: .only(commit), thenOpen: path.map { ($0, .firstChange) }) }
    }

    // MARK: One line

    /// Stops what is still being looked up about a line, and closes its box.
    func endLineJob() {
        lineJob?.cancel()
        lineJob = nil
        view?.show(nil as Blame?)
    }
    /// Asks something about the text on screen. The answer is dropped when another file or version is shown by then.
    private func ask<Answer>(_ question: @escaping (_ root: String, _ job: Git.Job) -> Answer, _ use: @escaping (Answer) -> Void) {
        guard let root else { return }
        endLineJob()
        let job = Git.Job()
        lineJob = job
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let answer = question(root, job)
            Answers.queue.async {
                guard let self, job === self.lineJob else { return }
                self.lineJob = nil
                self.notice = nil
                self.view?.update()
                use(answer)
            }
        }
    }

    func showBlame() {
        if isPage { notify("Choose Show Source to pick a line"); return }
        guard !isLoading, case .content(let data) = sheet.document.marking, !sheet.rows.isEmpty else { notify("There are no lines here to look up"); return }
        let row = sheet.rows[sheet.row(at: sheet.selection.lowerBound)]
        guard row.isCurrent else { notify(row.kind == .removed ? "This line was removed. Click a line that is still here" : "Click a line first"); return }
        let names = names, shown = shownCommit
        notify("Looking up line \(row.line + 1)…")
        ask({ root, job in Git.blame(root: root, names, line: row.line, of: data, in: shown, job: job) }) { [weak self] found in
            if let found { self?.view?.show(found) } else { self?.notify("Git doesn’t know who changed this line") }
        }
    }
    public func showCommit(of line: Blame) {
        guard let commit = line.commit else { return }
        compare(with: .only(commit), thenOpen: line.path.map { ($0, .match(line: line.line, text: "")) })
    }
    public func copyHash(of line: Blame) {
        view?.copy(line.commit?.hash ?? "")
        notify("Hash copied")
    }

    func copyLink() {
        guard !isLoading, current != nil else { return }
        var lines: ClosedRange<Int>?, data: Data?
        if !isPage, case .content(let d) = sheet.document.marking, let s = sheet.selectedLines(visible: rowsOnScreen) {
            if s.removed { notify("This line was removed. Select lines that are still here"); return }
            (data, lines) = (d, (s.first - 1)...(s.last - 1))
        }
        let names = names, shown = shownCommit
        ask({ [data, lines] root, job in Git.link(root: root, names, lines: lines, of: data.flatMap { SourceText(data: $0) }, in: shown, job: job) }) { [weak self] link in
            guard let self else { return }
            switch link {
            case .found(let url, let isPushed, let unknown):
                view?.copy(url)
                notify("Link copied." + (isPushed ? "" : " This commit doesn’t look pushed yet, so it may not open.") + (unknown.map { " \($0) isn’t a server CodeLurk knows, so check it." } ?? ""))
            case .notCommitted: notify(lines == nil ? "This file isn’t committed yet, so there is nothing to link to" : "These lines aren’t committed yet, so there is nothing to link to")
            case .noCommits: notify("There are no commits here yet, so there is nothing to link to")
            case .noAddress: notify("Git has no web address for this repository (the remote called “origin”)")
            case .noRepository: notify("This folder isn’t in a git repository, so there is nothing to link to")
            }
        }
    }

    // MARK: Worktrees

    func showWorktrees() {
        ask({ root, job in Git.worktrees(root: root, job: job) }) { [weak self] found in
            guard let self else { return }
            guard let found else { notify("This folder isn’t in a git repository, so it has no worktrees"); return }
            guard found.count > 1 else { notify("This is the only worktree of this repository"); return }
            func title(_ t: Git.Worktree) -> String { t.branch ?? "No branch, at \(t.commit.prefix(7))" }
            quick.show(QuickList(placeholder: "Open a worktree in its own window", names: found.map { title($0) + " " + $0.path.fromHome }, keepsOrder: true, limit: found.count, cutsMiddle: true,
                                 row: { i, _ in .init(title: title(found[i]), detail: found[i].path.fromHome + (found[i].isHere ? "  (this one)" : ""), tip: found[i].path) },
                                 open: { [weak self] in self?.view?.openWindow(found[$0].path) }))
        }
    }
}

extension Commit {
    public var age: String {
        let seconds = -date.timeIntervalSinceNow
        for (size, name) in [(31_557_600.0, "year"), (2_629_800, "month"), (604_800, "week"), (86_400, "day"), (3_600, "hour"), (60, "minute")] where seconds >= size {
            let n = Int(seconds / size)
            return "\(n) \(name)\(n == 1 ? "" : "s") ago"
        }
        return "just now"
    }
    /// Everything but the subject.
    public var about: String { author.shortened(30) + (agent.map { " with \($0)" } ?? "") + ", \(age), \(short)" }
}

extension String {
    /// A path as people write it, with "~" for their own folder.
    public var fromHome: String {
        guard let home = getenv("HOME").map({ String(cString: $0) }), home.count > 1, self == home || hasPrefix(home + "/") else { return self }
        return "~" + dropFirst(home.count)
    }
}
