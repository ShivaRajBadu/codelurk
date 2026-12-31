import AppKit
import ReaderCore

/// Moving around: history, symbols, definitions and uses.
extension ReaderWindow {
    @objc func goBack() { travel(from: &back, to: &forward) }
    @objc func goForward() { travel(from: &forward, to: &back) }
    func travel(from: inout [Place], to: inout [Place]) {
        guard let target = from.popLast() else { return }
        if let current { to.append(Place(path: current, line: code.topLine)) }
        open(target.path, position: .restore(line: target.line), remember: false)
    }

    @objc func showSymbols() {
        guard let window, current != nil, case .content(let data) = code.document.marking, let text = SourceText(data: data),
              let language = Language.forFile(((current ?? "") as NSString).lastPathComponent) else { notify("No symbols to show for this file"); return }
        quickOpen.show(over: window, mode: .symbols(text.units.count > Document.maxHighlightUnits ? [] : Symbol.list(text, language)))
    }
    @objc func showGoToLine() { if let window, !code.textView.rows.isEmpty { quickOpen.show(over: window, mode: .line) } }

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
                else if let only = local.count == 1 ? local.first : found.count == 1 ? found.first : nil { self.open(only.path, position: .match(line: only.line, text: name)) }
                else { self.revealSidebar(tab: 2); self.sidebar.search.present(found, name: name) }
            }
        }
    }

    @objc func showQuickOpen() {
        guard let workspace, let window else { return }
        quickOpen.show(over: window)
        workspace.files { [weak self] files, partial in if self?.quickOpen.isVisible == true { self?.quickOpen.setFiles(files, partial: partial) } }
    }
    @objc func showSearch() {
        guard workspace != nil else { return }
        revealSidebar(tab: 2)
        // Start from the selected word, if there is one.
        let selection = (code.textView.string as NSString).substring(with: code.textView.selectedRange())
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
