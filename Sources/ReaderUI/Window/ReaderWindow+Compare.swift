import AppKit
import ReaderCore

/// What the code is compared with, and showing both versions side by side.
extension ReaderWindow {
    func setSinceCommit(_ on: Bool) {
        guard workspace != nil else { return }
        sinceCommit = on
        sidebar.setCompare(sinceCommit: on, isRepository: true)
        if on { refreshGit() } else {
            gitRequest += 1
            isCheckingGit = false
            apply(unread)
        }
    }
    @objc func toggleCompare() { setSinceCommit(!sinceCommit); revealSidebar(tab: 1) }

    private func apply(_ new: [String: Change]) {
        changes = new
        sidebar.update(changes: new, folders: [])
        reload()
        updateHeader()
    }

    /// Waits for a quiet moment, so a burst of edits asks git once.
    func refreshGit() {
        guard sinceCommit, let root = workspace?.root else { return }
        gitRequest += 1
        isCheckingGit = true
        let id = gitRequest
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, id == self.gitRequest else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let found = Git.changes(root: root)
                DispatchQueue.main.async {
                    guard id == self.gitRequest else { return }
                    self.isCheckingGit = false
                    self.sidebar.setCompare(sinceCommit: true, isRepository: found != nil)
                    // The committed side can change without the file changing, so always redraw a listed file.
                    if found ?? [:] != self.changes || self.current.map({ found?[$0] != nil }) == true { self.apply(found ?? [:]) }
                }
            }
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
            v.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(v)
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
    @objc func toggleSpaces() { Settings.ignoreSpaces.value.toggle() }

    func validateCompare(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(toggleCompare): item.state = sinceCommit ? .on : .off; return workspace != nil
        case #selector(toggleSpaces): item.state = Settings.ignoreSpaces.value ? .on : .off; return true
        case #selector(toggleSideBySide): item.state = sideBySide ? .on : .off; return true
        default: return nil
        }
    }
}
