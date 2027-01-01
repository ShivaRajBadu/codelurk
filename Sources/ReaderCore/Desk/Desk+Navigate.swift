/// Moving around: back and forward, symbols, definitions, uses, and files by name.
extension Desk {
    /// Notes where the reader is, for going back.
    public func rememberPlace() {
        guard let current else { return }
        let here = Place(path: current, line: topLine)
        if back.last?.path != here.path || back.last?.line != here.line { back.append(here) }
        if back.count > 200 { back.removeFirst() }
        forward = []
    }
    func travel(from: ReferenceWritableKeyPath<Desk, [Place]>, to: ReferenceWritableKeyPath<Desk, [Place]>) {
        guard let target = self[keyPath: from].popLast() else { return }
        if let current { self[keyPath: to].append(Place(path: current, line: topLine)) }
        open(target.path, position: .restore(line: target.line), remember: false)
    }

    func showSymbols() {
        if let all = view?.page?.headings {
            quick.show(QuickList(placeholder: all.isEmpty ? "No headings found in this file" : "Go to a heading in this file", names: all.map(\.title), limit: 2000, row: { i, isFiltered in
                .init(title: (isFiltered ? "" : String(repeating: " ", count: (all[i].level - 1) * 3)) + all[i].title, detail: "\(all[i].line + 1)")
            }, open: { [weak self] in self?.goTo(line: Int32(all[$0].line)) }))
            return
        }
        guard let name = current?.lastPart, case .content(let data) = sheet.document.marking, sheet.document.message == nil else { notify("No symbols to show for this file"); return }
        let visit = quick.show(QuickList(placeholder: "Go to a symbol in this file"))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let text = SourceText(data: data), language = text.flatMap { Language.forFile(name, text: $0) }, isLarge = (text?.units.count ?? 0) > Document.maxHighlightUnits
            let all = language.map { isLarge ? [] : Symbol.list(text!, $0) } ?? []
            let title = !all.isEmpty ? "Go to a symbol in this file" : isLarge ? "This file is too large to look for symbols" : language == nil ? "No symbols to show for this kind of file" : "No symbols found in this file"
            let list = QuickList(placeholder: title, names: all.map(\.name), limit: 2000, row: { i, isFiltered in
                // Indent by nesting while browsing; a filtered list is in match order, where it means nothing.
                .init(title: (isFiltered ? "" : String(repeating: " ", count: min(all[i].indent, 12))) + all[i].name, detail: "\(all[i].kind)  \(all[i].line + 1)")
            }, open: { [weak self] in self?.goTo(line: all[$0].line) })
            Answers.queue.async { self?.quick.update(visit, list) }
        }
    }
    public func goToHidden() {
        // A page doesn't show them, so this goes to the source.
        if isPage, let current, let first = sheet.text.hidden.first {
            open(current, position: .match(line: sheet.rows[sheet.row(at: first.lowerBound)].line, text: ""))
            return
        }
        guard let next = sheet.nextHidden() else { return }
        sheet.select(next)
        view?.bring(next)
    }
    func showGoToLine() {
        guard !sheet.rows.isEmpty else { return }
        quick.show(QuickList(placeholder: "Go to line number", typed: { [weak self] in
            guard let n = Int32($0), n > 0 else { return false }
            self?.goTo(line: n - 1)
            return true
        }))
    }
    /// Shows a line of the file that is open. The first line is 0.
    public func goTo(line: Int32) {
        guard let current else { return }
        // A page that knows its lines stays formatted.
        if !isLoading, let page = view?.page, page.topLine != nil { rememberPlace(); _ = page.show(line: Int(line), isJump: true); return }
        open(current, position: .match(line: line, text: ""))
    }

    /// Does something with the name at the cursor.
    func useName(_ use: (String) -> Void) { if let name = sheet.name(at: sheet.selection.lowerBound) { use(name) } else { notify("Click a name first") } }

    public func findUses(of name: String) {
        view?.show(.search)
        search.search(name, wholeWord: true)
    }

    public func goToDefinition(of name: String) {
        guard let workspace, let from = current else { return }
        definitionJob?.cancel()
        let job = FileSearch()
        definitionJob = job
        notify("Looking for “\(name)”…")
        workspace.files { [weak self] files, _ in
            let related = files.filter { Language.areSame($0.lastPart, from.lastPart) }
            job.definitions(root: workspace.root, files: related, name: name) { found, done in
                guard done, let self, job === self.definitionJob else { return }
                self.definitionJob = nil
                self.view?.update()
                let local = found.filter { $0.path == from }
                if found.isEmpty { self.notify("No definition of “\(name)” found") }
                else if let only = local.count == 1 ? local.first : found.count == 1 ? found.first : nil { self.openOnDisk(only.path, line: only.line, text: name) }
                else { self.view?.show(.search); self.search.present(found, name: name) }
            }
        }
    }

    func showQuickOpen() {
        guard let workspace else { return }
        let visit = quick.show(QuickList(placeholder: "Find a file by name"))
        workspace.files { [weak self] files, partial in
            self?.quick.update(visit, QuickList(placeholder: "Find a file by name" + (partial ? " (first \(Workspace.maxFiles.forPeople) files)" : ""), names: files, cutsMiddle: true,
                                                row: { i, _ in .init(title: files[i].lastPart, detail: files[i].parentFolder, tip: files[i], file: files[i]) },
                                                open: { [weak self] in self?.open(files[$0]) }))
        }
    }
    func showSearch() {
        guard workspace != nil else { return }
        view?.show(.search)
        // Start from the selected word, if there is one.
        let selection = sheet.string(sheet.selection)
        view?.typeSearch(selection.count >= 2 && selection.count <= 200 && !selection.contains { $0.isNewline } ? selection : nil)
    }
}
