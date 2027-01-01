/// What the code is compared with.
extension Desk {
    /// Starts comparing with something else. The list and the code change together, once git has answered.
    public func compare(with new: Comparison, thenOpen file: (path: String, position: Sheet.Position)? = nil) {
        guard workspace != nil else { return }
        wanted = new
        fileToOpen = file
        gitProblem = nil
        difference = nil
        compareRemark = ""
        gitChanges.cancel()
        if new == .lastRead { show(unread, since: new) } else { refreshGit(after: 0) }
        view?.updateComparisons()
        // Usually git answers sooner, and then saying this would only flicker.
        Answers.queue.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, wanted == new, comparison != new else { return }
            compareRemark = "Comparing…"
            view?.updateComparisons()
        }
    }

    /// Asks git again what has changed.
    func refreshGit(after delay: Double = 0.15) {
        guard wanted != .lastRead, let root else { return }
        let comparison = wanted
        gitChanges.ask(after: delay) { [weak self] job in
            let answer = Git.compare(root: root, comparison, job: job)
            return { self?.received(answer) }
        }
    }

    private func received(_ answer: Result<Git.Difference, Git.Problem>) {
        switch answer {
        case .success(let d):
            gitProblem = nil
            difference = d
            wanted = d.comparison
            var remarks: [String] = []
            if d.total > d.changes.count { remarks.append("Showing the newest \(d.changes.count.forPeople) of \(d.total.forPeople) files.") }
            if d.isCutOff { remarks.append("The history here starts with this commit, so every file looks new.") }
            if d.hasModules { remarks.append("Edits inside submodules aren’t included.") }
            compareRemark = remarks.joined(separator: " ")
            show(d.changes, since: d.comparison)
        case .failure(.gone): fallBack("“\(wanted.commit!.subject.shortened(60))” (\(wanted.commit!.short)) is no longer part of this repository")
        case .failure(.noStart): fallBack("There is no main branch to compare with any more")
        case .failure(let problem):
            fileToOpen = nil
            // During a rebase git can be busy for a moment. What it said before is better than nothing.
            if case .noAnswer = problem, comparison == wanted { compareRemark = "Git didn’t answer, so this list may be out of date."; break }
            gitProblem = problem
            compareRemark = ""
            show([:], since: wanted)
        }
        view?.updateComparisons()
    }
    private func fallBack(_ reason: String) {
        compare(with: .lastRead)
        compareRemark = reason + ", so this shows changes since you last read each file."
        view?.show(.changes)
    }

    private func show(_ new: [String: Change], since other: Comparison) {
        let isOther = other != comparison
        comparison = other
        changes = new
        if isOther { forgetCounts() }
        listChanges()
        followMoves()
        if let file = fileToOpen { fileToOpen = nil; open(file.path, position: file.position); return }
        // Git doesn't list files that it ignores, so an edit of one only shows up as unread.
        if let current, isOther || changes[current] != shownChange || (changes[current] == nil && unread[current] != shownUnread) { reload() }
        view?.update()
    }

    public var isOneCommit: Bool { if case .only = comparison { return true }; return false }
    /// The commit that the open file is shown from. Nil when it is the file on disk.
    public var shownCommit: Commit? { if case .only(let c) = comparison, shownChange != nil { return c }; return nil }

    /// Opens a line that was found in the files on disk. Another version may have something else there.
    public func openOnDisk(_ path: String, line: Int32, text: String) {
        if isOneCommit, changes[path] != nil { compare(with: .lastRead) }
        open(path, position: .match(line: line, text: text))
    }

    // MARK: Choosing

    /// What it can be compared with, in the order that it is listed. The one in use is among them.
    public var comparisons: [String] { choices.map(\.title) }
    public var chosenComparison: Int { choices.firstIndex { $0.comparison == wanted }! }
    public func chooseComparison(_ i: Int) {
        let all = choices
        if all.indices.contains(i) { all[i].choose() }
        view?.updateComparisons() // Choosing a commit is still ahead, and can be called off.
    }
    private var choices: [(title: String, comparison: Comparison?, choose: () -> Void)] {
        var all: [Comparison] = [.lastRead, .lastCommit]
        if let start = place?.start { all.append(start) }
        if !all.contains(wanted) { all.append(wanted) }
        var out = all.map { c in (title: Self.title(c), comparison: Optional(c), choose: { [weak self] in if let self { compare(with: c) } }) }
        if place?.commit != nil {
            out.append(("Since a commit…", nil, { [weak self] in self?.chooseCommit("Compare the files here with a commit") { .since($0) } }))
            out.append(("One commit…", nil, { [weak self] in self?.chooseCommit("See what one commit changed") { .only($0) } }))
        }
        return out
    }
    private static func title(_ c: Comparison) -> String {
        switch c {
        case .lastRead: return "Since you last read"
        case .lastCommit: return "Since last commit"
        case .branchStart(let name): return "Since branch started (\(name))"
        case .notPushed: return "Not yet pushed"
        case .since(let c): return "Since \(c.short) \(c.subject.shortened(60))"
        case .only(let c): return "In \(c.short) \(c.subject.shortened(60))"
        }
    }
    /// For the line above the code.
    var comparisonName: String {
        switch comparison {
        case .lastRead: return ""
        case .lastCommit: return "since last commit"
        case .branchStart(let name): return "since \(name)"
        case .notPushed: return "not yet pushed"
        case .since(let c): return "since \(c.short) \(c.subject.shortened(60))"
        case .only(let c): return "in \(c.short) \(c.subject.shortened(60))"
        }
    }
    /// What the list of changes says while nothing is in it.
    public var noChanges: String {
        switch gitProblem {
        case .notInstalled?: return "Git isn’t installed, so there is no commit to compare with. " + System.whereGitIs
        case .notRepository?: return "This folder isn’t in a git repository, so there is no commit to compare with."
        case .some: return "Git didn’t answer. Choose this again to retry."
        case nil: break
        }
        if comparison != wanted { return "Comparing…" }
        let nothing = difference?.hasModules == true ? "Nothing outside submodules" : "Nothing"
        switch comparison {
        case .lastRead: return "No unread changes. " + (workspace?.isInUse == true ? "Edits made while this folder is open appear here." : "New edits appear here, even those made while CodeLurk is closed.")
        case .lastCommit: return nothing + " has changed since the last commit."
        case .branchStart(let name): return nothing + " has changed since this branch left \(name)."
        case .notPushed(let name): return "Everything on \(name) has been pushed, as far as git knows here."
        case .since(let c): return nothing + " has changed since \(c.short)."
        case .only(let c): return "\(c.short) changed no files in this folder."
        }
    }

    func showComparisons() {
        guard workspace != nil else { return }
        let all = choices, used = wanted
        quick.show(QuickList(placeholder: "Compare with…", names: all.map(\.title), row: { i, _ in .init(title: all[i].title, detail: all[i].comparison == used ? "In use" : "", detailAtEnd: true) }, open: { [weak self] i in
            all[i].choose()
            if all[i].comparison != nil { self?.view?.show(.changes) }
        }))
    }
    private func chooseCommit(_ placeholder: String, _ make: @escaping (Commit) -> Comparison) {
        guard let root else { return }
        showCommits(placeholder, none: "There are no commits here yet", load: { job in Git.commits(root: root, job: job)?.map { ($0, nil) } }) { [weak self] commit, _ in
            self?.compare(with: make(commit))
            self?.view?.show(.changes)
        }
    }
}
