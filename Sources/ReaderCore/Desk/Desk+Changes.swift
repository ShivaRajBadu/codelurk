/// Going through the changes, and marking them as read.
extension Desk {
    /// Sorts the changes again, and shows them.
    func listChanges(_ folders: Set<String> = []) {
        list = ChangeList(changes, root: root ?? "")
        counts = counts.filter { changes[$0.key] != nil }
        view?.updateChanges(folders)
    }

    // MARK: From one to the next

    func step(_ by: Int) {
        guard !isLoading else { return } // What is on screen isn't the open file yet.
        if !isPage, sheet.document.message == nil, let place = sheet.jumpToChange(by > 0, from: screen) { view?.go(to: place); return }
        stepFile(by)
    }
    func stepFile(_ by: Int) {
        if list.files.isEmpty { notify("No changes"); return }
        let target = current.flatMap(list.files.firstIndex).map { $0 + by } ?? 0
        guard list.files.indices.contains(target) else { notify(by > 0 ? "That was the last change" : "That was the first change"); return }
        // The file's own place in the list says where to go, so it doesn't matter if it has nothing to show, like a picture.
        open(list.files[target], position: by > 0 ? .firstChange : .lastChange)
    }
    /// The next file in the list, or the first one when this is the last. Nil if this is the only one.
    private func nextUnread(after rel: String) -> String? {
        guard let i = list.files.firstIndex(of: rel) else { return list.files.first }
        return list.files.count > 1 ? list.files[(i + 1) % list.files.count] : nil
    }

    // MARK: Reading

    private var canMark: Bool { current.map { changes[$0] != nil } ?? false && !isLoading && comparison == .lastRead }

    /// Marks what is on screen as read, and goes on to the next file that isn't.
    public func markRead() {
        guard let current, canMark else { return }
        defer { onUse?(.markRead) }
        let next = nextUnread(after: current)
        switch sheet.document.marking {
        case .content(let d): workspace?.markRead(current, shown: d)
        case .deleted: workspace?.markRead(current, shown: nil)
        case .fromDisk: workspace?.markReadFromDisk(current)
        }
        if let next { open(next, position: .firstChange) } else { notify("Everything is read") }
    }
    /// Marks only the change at the cursor, or the one jumped to last.
    func markChangeRead() {
        guard let current, canMark, let workspace else { return }
        guard case .content(let shown) = sheet.document.marking, !isPage, changes[current]?.kind == .modified, changes[current]?.movedFrom == nil else { markRead(); return }
        guard let place = sheet.changeAtCursor else { notify("Click the change first"); return }
        let id = generation
        workspace.markChangeRead(current, line: Int(place.line), isOld: place.kind == .removed, shown: shown, ignoringSpaces: options.ignoresSpaces) { [weak self] result in
            guard let self else { return }
            if case .marked = result { forgetCounts(); if self.current == current { reload() }; return }
            guard id == generation else { return }
            switch result {
            case .marked: break
            case .wholeFile: markRead()
            case .notPossible: notify("This change can’t be marked alone. Press \(Keys.markRead) to mark the file")
            }
        }
    }

    // MARK: How many lines

    /// Counts the changed lines of a file that came into view in the list.
    public func countLines(_ rel: String) {
        lineCounter.ask(rel) { [weak self] rel, done in
            guard let self, let change = changes[rel], let root else { _ = done(); return }
            let ignoringSpaces = options.ignoresSpaces
            func finish(_ c: LineCount) { Answers.queue.async { [weak self] in if done(), let self, changes[rel] != nil { counts[rel] = c; view?.counted(rel) } } }
            var st = stat()
            if !isOneCommit, stat(root + "/" + rel, &st) == 0, st.st_size > LineCounter.maxSize { finish(LineCount(change: change)); return }
            versions(rel) { earlier, later in
                DispatchQueue.global(qos: .utility).async {
                    var new: Data?
                    switch later {
                    case .data(let d)?: new = d
                    case .missing?: new = Data()
                    case .tooLarge?, .lost?: break
                    case nil:
                        var st = stat()
                        if stat(root + "/" + rel, &st) != 0 { new = Data() } else if st.isFile { new = FileManager.default.contents(atPath: root + "/" + rel) }
                    }
                    finish(LineCounter.lines(change, earlier, new, ignoringSpaces: ignoringSpaces))
                }
            }
        }
    }
    func forgetCounts() {
        lineCounter.forget()
        counts = [:]
        view?.counted(nil)
    }
}
