import AppKit
import ReaderCore

/// What the code is compared with, and showing both versions side by side.
extension ReaderWindow {
    /// Starts comparing with something else. The list and the code change together, once git has answered.
    func compare(with new: Comparison, thenOpen file: (path: String, position: CodeView.Position)? = nil) {
        guard workspace != nil else { return }
        wanted = new
        fileToOpen = file
        gitProblem = nil
        difference = nil
        compareRemark = ""
        gitChanges.cancel()
        if new == .lastRead { show(unread, since: new) } else { refreshGit(after: 0) }
        updateCompare()
        // Usually git answers sooner, and then saying this would only flicker.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.wanted == new, self.comparison != new else { return }
            self.compareRemark = "Comparing…"
            self.updateCompare()
        }
    }
    @objc func toggleCompare() { compare(with: wanted == .lastCommit ? .lastRead : .lastCommit); revealSidebar(tab: 1) }

    /// The commit that the open file is shown from. Nil when it is the file on disk.
    var shownCommit: Commit? { if case .only(let c) = comparison, shownChange != nil { return c }; return nil }

    /// Asks git again what has changed.
    func refreshGit(after delay: Double = 0.15) {
        guard wanted != .lastRead, let root = workspace?.root else { return }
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
            if d.total > d.changes.count { remarks.append("Showing the newest \(d.changes.count.formatted()) of \(d.total.formatted()) files.") }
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
        updateCompare()
    }
    private func fallBack(_ reason: String) {
        compare(with: .lastRead)
        compareRemark = reason + ", so this shows changes since you last read each file."
        revealSidebar(tab: 1)
    }

    private func show(_ new: [String: Change], since other: Comparison) {
        let isOther = other != comparison
        comparison = other
        changes = new
        if isOther { forgetCounts() }
        sidebar.update(changes: new, folders: [])
        followMoves()
        if let file = fileToOpen { fileToOpen = nil; open(file.path, position: file.position); return }
        // Git doesn't list files that it ignores, so an edit of one only shows up as unread.
        if let current, isOther || changes[current] != shownChange || (changes[current] == nil && unread[current] != shownUnread) { reload() }
        updateHeader()
    }

    /// Open files that were moved stay open under their new name.
    func followMoves() {
        guard let root = workspace?.root, !isOneCommit else { return }
        func new(_ path: String) -> String? { var st = stat(); return lstat(root + "/" + path, &st) == 0 ? nil : changes.first { $0.value.movedFrom == path }?.key }
        for tab in tabs {
            guard let path = new(tab.path), let i = tabs.firstIndex(of: tab) else { continue }
            if tabs.contains(where: { $0.path == path }) { tabs.remove(at: i); continue }
            tabs[i] = Tab(path: path, kept: tab.kept, line: tab.line, seen: tab.seen, wasLeft: tab.wasLeft)
            previewChoice[path] = previewChoice[tab.path]
        }
        if let current, let path = new(current) { open(path, position: .keep, remember: false) }
    }
    var isOneCommit: Bool { if case .only = comparison { return true }; return false }

    /// Opens a line that was found in the files on disk. Another version may have something else there.
    func openOnDisk(_ path: String, line: Int32, text: String) {
        if isOneCommit, changes[path] != nil { compare(with: .lastRead) }
        open(path, position: .match(line: line, text: text))
    }

    // MARK: Choosing

    /// The choices, in the order they are listed. The one in use is among them.
    private var choices: [(title: String, comparison: Comparison?, choose: () -> Void)] {
        var all: [Comparison] = [.lastRead, .lastCommit]
        if let start = place?.start { all.append(start) }
        if !all.contains(wanted) { all.append(wanted) }
        var out = all.map { c in (title: Self.title(c), comparison: Optional(c), choose: { [weak self] in if let self { self.compare(with: c) } }) }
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
    private var emptyText: String {
        switch gitProblem {
        case .notInstalled?: return "Git isn’t installed, so there is no commit to compare with. It comes with Apple’s Command Line Tools."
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

    /// Shows what is compared above the list of changes.
    func updateCompare() {
        let all = choices
        sidebar.setCompare(all.map(\.title), selected: all.firstIndex { $0.comparison == wanted }!, empty: emptyText, remark: compareRemark)
    }
    func chooseComparison(_ i: Int) {
        let all = choices
        if all.indices.contains(i) { all[i].choose() }
        updateCompare() // Choosing a commit is still ahead, and can be called off.
    }
    @objc func showComparisons() {
        guard let window, workspace != nil else { return }
        let all = choices, used = wanted
        quickOpen.show(QuickList(placeholder: "Compare with…", names: all.map(\.title), row: { i, _ in .init(title: all[i].title, detail: all[i].comparison == used ? "In use" : "", detailAtEnd: true) }, open: { i in
            all[i].choose()
            if all[i].comparison != nil { self.revealSidebar(tab: 1) }
        }), over: window)
    }
    private func chooseCommit(_ placeholder: String, _ make: @escaping (Commit) -> Comparison) {
        guard let root = workspace?.root else { return }
        showCommits(placeholder, none: "There are no commits here yet", load: { job in Git.commits(root: root, job: job)?.map { ($0, nil) } }) { [weak self] commit, _ in
            self?.compare(with: make(commit))
            self?.revealSidebar(tab: 1)
        }
    }

    // MARK: Side by side

    func showOld(_ doc: Document) {
        let split = !doc.oldRows.isEmpty && doc.preview == nil
        if split, oldCode == nil, let parent = code.superview {
            let v = CodeView()
            v.showsMarks = false
            v.gutter.numbersRemoved = true
            v.textView.setAccessibilityLabel("Earlier version")
            v.textView.onNameClick = code.textView.onNameClick
            v.textView.onCopy = code.textView.onCopy
            v.textView.onGap = code.textView.onGap
            v.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(v, positioned: .below, relativeTo: code) // Under what lies on the code.
            splitConstraints = [v.leadingAnchor.constraint(equalTo: parent.leadingAnchor), v.topAnchor.constraint(equalTo: code.topAnchor), v.bottomAnchor.constraint(equalTo: code.bottomAnchor),
                                code.leadingAnchor.constraint(equalTo: v.trailingAnchor, constant: 1), v.widthAnchor.constraint(equalTo: code.widthAnchor)]
            v.onScroll = { [weak self, weak v] in if let v { self?.sync(from: v) } }
            code.onScroll = { [weak self] in if let self { self.sync(from: self.code) } }
            oldCode = v
        }
        guard let oldCode else { return }
        oldCode.isHidden = !split
        if split { codeLeading.isActive = false; NSLayoutConstraint.activate(splitConstraints) }
        else { NSLayoutConstraint.deactivate(splitConstraints); codeLeading.isActive = true }
        code.textView.partner = split ? oldCode.textView : nil
        oldCode.textView.partner = code.textView
        var left = Document()
        left.isProse = doc.isProse
        left.indentation = doc.indentation
        if split { left.rows = doc.oldRows; left.text = doc.oldText }
        isSyncing = true
        oldCode.show(left, position: .top)
        isSyncing = false
    }

    /// Scrolls the other side to the same place.
    func sync(from source: CodeView) {
        guard !isSyncing, let oldCode, !oldCode.isHidden else { return }
        isSyncing = true
        (source === code ? oldCode : code).match(scrollOf: source)
        isSyncing = false
    }

    @objc func toggleSideBySide() { Settings.sideBySide.value.toggle() }
    @objc func toggleOnlyChanges() { Settings.onlyChanges.value.toggle() }

    /// Shows the lines that a row stands for.
    func showGap(_ row: Int) {
        let rows = code.textView.rows
        guard !isLoading, rows.indices.contains(row), rows[row].kind == .gap else { return }
        let i = rows[..<row].filter { $0.kind == .gap }.count
        guard code.document.gaps.indices.contains(i) else { return }
        let lines = code.document.gaps[i]
        if Settings.onlyChanges.value { shownParts.append(lines) }
        if let current, let closed = folds[current] {
            let inside = Set((code.document.folding?.parts ?? []).filter { $0.lines.overlaps(lines) }.map(\.fold))
            // From the outside in: what is collapsed inside stays so.
            if let outer = closed.intersection(inside).min(by: { $0.line < $1.line }) { folds[current]!.remove(outer) }
        }
        // The lines appear where the row was, not above the screen.
        code.nextAnchor = (lines.lowerBound, code.textView.y(ofRow: row) - code.textView.visibleRect.minY)
        reload()
    }
    @objc func toggleSpaces() { Settings.ignoreSpaces.value.toggle() }

    func validateCompare(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(toggleCompare): item.state = wanted == .lastCommit ? .on : .off; return workspace != nil
        case #selector(showComparisons): return workspace != nil
        case #selector(toggleOnlyChanges): item.state = Settings.onlyChanges.value ? .on : .off; return true
        case #selector(toggleSpaces): item.state = Settings.ignoreSpaces.value ? .on : .off; return true
        case #selector(toggleSideBySide): item.state = sideBySide ? .on : .off; return true
        default: return nil
        }
    }
}

extension String {
    /// Cut to a number of characters, with a sign that there is more.
    func shortened(_ most: Int) -> String { count > most ? prefix(most - 1).trimmingCharacters(in: .whitespaces) + "…" : self }
}
