import AppKit
import ReaderCore

/// Showing files other than as source, and finding text.
extension ReaderWindow {
    func isPreviewed(_ rel: String) -> Bool {
        guard let type = PreviewType.forFile(rel) else { return false }
        if !type.hasSource { return true }
        // With changes to check, the source comes first.
        return previewChoice[rel] ?? (type.opensFirst && (changes[rel] == nil || !showChanges))
    }
    @objc func togglePreview() {
        guard let current, PreviewType.forFile(current)?.hasSource == true else { return }
        previewChoice[current] = !isPreviewed(current)
        reload()
    }

    /// Text and code each remember their own choice.
    @objc func toggleWrapping() { CodeView.wrapping(code.document).value.toggle() }

    /// For pages that need the internet, which the preview doesn't allow.
    @objc func openInBrowser() {
        guard let workspace, let current, let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: workspace.root + "/" + current)], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Opens web links in the browser and links to files here. Anything else is ignored.
    func follow(link: URL) {
        if let scheme = link.scheme?.lowercased() {
            if ["http", "https", "mailto"].contains(scheme) { openExternally(link) } else { notify("This kind of link can’t be opened") }
            return
        }
        let part = (link.fragment?.removingPercentEncoding ?? link.fragment).flatMap { $0.isEmpty ? nil : $0 }
        if link.path.isEmpty, let part {
            guard let preview = code.preview, preview.topLine != nil else { return }
            rememberPlace()
            if !preview.show(part: part) { notify("There is no “\(part)” in this file") }
            return
        }
        guard let workspace, let current, let raw = link.path.removingPercentEncoding, !raw.isEmpty else { return }
        var isDirectory: ObjCBool = false
        guard let rel = PreviewFiles.resolve(raw, from: current), FileManager.default.fileExists(atPath: workspace.root + "/" + rel, isDirectory: &isDirectory), !isDirectory.boolValue else { notify("“\(raw)” isn’t a file in this folder"); return }
        open(rel, position: part.map { .part($0) })
    }

    /// The menu item may be used while the sidebar has the keyboard, so send it to the text directly.
    @objc func findInFile(_ sender: NSMenuItem) {
        // Searching only what is on screen would miss the rest without saying so.
        if !code.document.gaps.isEmpty, !code.isPreviewing { shownParts = [0 ... .max]; if let current { folds[current] = nil }; reload() }
        if !code.find(sender) { notify(current.flatMap(PreviewType.forFile)?.hasSource == false ? "Find doesn’t work in this kind of file yet" : "Choose Show Source to search this file") }
    }

    func validatePreviews(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(togglePreview):
            item.state = code.isPreviewing ? .on : .off
            return current.flatMap(PreviewType.forFile)?.hasSource ?? false
        case #selector(toggleWrapping):
            item.state = CodeView.wrapping(code.document).value ? .on : .off
            return !code.textView.rows.isEmpty && !code.isPreviewing
        case #selector(openInBrowser): return current.flatMap(PreviewType.forFile)?.opensInBrowser ?? false
        case #selector(findInFile(_:)): return !code.textView.rows.isEmpty || code.isPreviewing
        default: return nil
        }
    }
}
