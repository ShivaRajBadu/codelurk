import AppKit
import ReaderCore

/// Going through all changes, from one file to the next.
extension ReaderWindow {
    @objc func nextChange() { step(1); used(.nextChange) }
    @objc func previousChange() { step(-1) }
    @objc func nextChangedFile() { stepFile(1) }
    @objc func previousChangedFile() { stepFile(-1) }

    private func step(_ by: Int) {
        guard !isLoading else { return } // What is on screen isn't the open file yet.
        if !code.isPreviewing, code.jumpToChange(forward: by > 0) { return }
        stepFile(by)
    }

    private func stepFile(_ by: Int) {
        let files = sidebar.ordered
        if files.isEmpty { notify("No changes"); return }
        let target = current.flatMap(files.firstIndex).map { $0 + by } ?? 0
        guard files.indices.contains(target) else { notify(by > 0 ? "That was the last change" : "That was the first change"); return }
        // The file's own place in the list says where to go, so it doesn't matter if it has nothing to show, like a picture.
        open(files[target], position: by > 0 ? .firstChange : .lastChange)
    }

    /// The next file in the list, or the first one when this is the last. Nil if this is the only one.
    func nextUnread(after rel: String) -> String? {
        let files = sidebar.ordered
        guard let i = files.firstIndex(of: rel) else { return files.first }
        return files.count > 1 ? files[(i + 1) % files.count] : nil
    }

    func validateSteps(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(nextChange), #selector(previousChange), #selector(nextChangedFile), #selector(previousChangedFile): return !changes.isEmpty
        default: return nil
        }
    }
}
