import AppKit
import ReaderCore

/// Moving around: history, symbols, definitions and uses.
extension ReaderWindow {
    @objc func goBack() { travel(from: \.back, to: \.forward) }
    @objc func goForward() { travel(from: \.forward, to: \.back) }
    private func travel(from: ReferenceWritableKeyPath<ReaderWindow, [Place]>, to: ReferenceWritableKeyPath<ReaderWindow, [Place]>) {
        guard let target = self[keyPath: from].popLast() else { return }
        if let current { self[keyPath: to].append(Place(path: current, line: code.topLine)) }
        open(target.path, position: .restore(line: target.line), remember: false)
    }

    @objc func showSymbols() {
        if let window, let all = code.preview?.headings {
            quickOpen.show(QuickList(placeholder: all.isEmpty ? "No headings found in this file" : "Go to a heading in this file", names: all.map(\.title), limit: 2000, row: { i, isFiltered in
                .init(title: (isFiltered ? "" : String(repeating: " ", count: (all[i].level - 1) * 3)) + all[i].title, detail: "\(all[i].line + 1)")
            }, open: { [weak self] in self?.goTo(line: Int32(all[$0].line)) }), over: window)
            return
        }
        guard let window, let name = current?.lastComponent, case .content(let data) = code.document.marking, code.document.message == nil else { notify("No symbols to show for this file"); return }
        let visit = quickOpen.show(QuickList(placeholder: "Go to a symbol in this file"), over: window)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let text = SourceText(data: data), language = text.flatMap { Language.forFile(name, text: $0) }, isLarge = (text?.units.count ?? 0) > Document.maxHighlightUnits
            let all = language.map { isLarge ? [] : Symbol.list(text!, $0) } ?? []
            let title = !all.isEmpty ? "Go to a symbol in this file" : isLarge ? "This file is too large to look for symbols" : language == nil ? "No symbols to show for this kind of file" : "No symbols found in this file"
            let list = QuickList(placeholder: title, names: all.map(\.name), limit: 2000, row: { i, isFiltered in
                // Indent by nesting while browsing; a filtered list is in match order, where it means nothing.
                .init(title: (isFiltered ? "" : String(repeating: " ", count: min(all[i].indent, 12))) + all[i].name, detail: "\(all[i].kind)  \(all[i].line + 1)")
            }, open: { self?.goTo(line: all[$0].line) })
            DispatchQueue.main.async { self?.quickOpen.update(visit, list) }
        }
    }
    @objc func goToHidden() {
        // A preview doesn't show them, so this goes to the source.
        if code.isPreviewing, let current, let first = code.document.text.hidden.first {
            open(current, position: .match(line: code.document.rows[code.textView.row(at: first.location)].line, text: ""))
            return
        }
        code.textView.goToNextHidden()
        window?.makeFirstResponder(code.textView)
    }
    @objc func showGoToLine() {
        guard let window, !code.textView.rows.isEmpty else { return }
        quickOpen.show(QuickList(placeholder: "Go to line number", typed: { [weak self] in
            guard let n = Int32($0), n > 0 else { return false }
            self?.goTo(line: n - 1)
            return true
        }), over: window)
    }
    /// Shows a line of the file that is open. The first line is 0.
    func goTo(line: Int32) {
        guard let current else { return }
        // A page that knows its lines stays formatted.
        if !isLoading, code.preview?.topLine != nil { rememberPlace(); _ = code.preview?.show(line: Int(line), isJump: true); return }
        open(current, position: .match(line: line, text: ""))
    }

    var nameAtCursor: String? { code.textView.name(at: code.textView.selectedRange().location) }
    @objc func goToDefinitionAtCursor() { if let n = nameAtCursor { goToDefinition(of: n) } else { notify("Click a name first") } }
    @objc func findUsesAtCursor() { if let n = nameAtCursor { findUses(of: n) } else { notify("Click a name first") } }

    func findUses(of name: String) {
        revealSidebar(tab: 2)
        sidebar.search.findUses(of: name)
    }

    func goToDefinition(of name: String) {
        guard let workspace, let from = current else { return }
        definitionJob?.cancel()
        let job = FileSearch()
        definitionJob = job
        notify("Looking for “\(name)”…")
        workspace.files { [weak self] files, _ in
            let related = files.filter { Language.areSame($0.lastComponent, from.lastComponent) }
            job.definitions(root: workspace.root, files: related, name: name) { found, done in
                guard done, let self, job === self.definitionJob else { return }
                self.definitionJob = nil
                self.updateHeader()
                let local = found.filter { $0.path == from }
                if found.isEmpty { self.notify("No definition of “\(name)” found") }
                else if let only = local.count == 1 ? local.first : found.count == 1 ? found.first : nil { self.openOnDisk(only.path, line: only.line, text: name) }
                else { self.revealSidebar(tab: 2); self.sidebar.search.present(found, name: name) }
            }
        }
    }

    @objc func showQuickOpen() {
        guard let workspace, let window else { return }
        let visit = quickOpen.show(QuickList(placeholder: "Find a file by name"), over: window)
        workspace.files { [weak self] files, partial in
            self?.quickOpen.update(visit, QuickList(placeholder: "Find a file by name" + (partial ? " (first \(Workspace.maxFiles.formatted()) files)" : ""), names: files, truncation: .byTruncatingMiddle,
                                                    row: { i, _ in .init(title: files[i].lastComponent, detail: (files[i] as NSString).deletingLastPathComponent, tip: files[i], icon: FileIcon.file(files[i])) },
                                                    open: { self?.open(files[$0]) }))
        }
    }
    @objc func showSearch() {
        guard workspace != nil else { return }
        revealSidebar(tab: 2)
        // Start from the selected word, if there is one.
        let selection = code.textView.substring(code.textView.selectedRange())
        let usable = selection.count >= 2 && selection.count <= 200 && !selection.contains { $0.isNewline }
        sidebar.search.focus(with: usable ? selection : nil)
    }

    func validateNavigate(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(goBack): return !back.isEmpty
        case #selector(goForward): return !forward.isEmpty
        case #selector(showGoToLine), #selector(goToDefinitionAtCursor), #selector(findUsesAtCursor): return !code.textView.rows.isEmpty
        case #selector(showSymbols): return current != nil
        case #selector(showQuickOpen), #selector(showSearch): return workspace != nil
        default: return nil
        }
    }
}

extension String { var lastComponent: String { (self as NSString).lastPathComponent } }
