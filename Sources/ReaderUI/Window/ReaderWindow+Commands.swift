import AppKit
import ReaderCore

/// The actions of the menus and buttons. The desk carries most of them out, under the same names.
extension ReaderWindow: NSMenuItemValidation {
    @objc func nextChange() { desk.perform(.nextChange) }
    @objc func previousChange() { desk.perform(.previousChange) }
    @objc func nextChangedFile() { desk.perform(.nextChangedFile) }
    @objc func previousChangedFile() { desk.perform(.previousChangedFile) }
    @objc func markRead() { desk.perform(.markRead) }
    @objc func markChangeRead() { desk.perform(.markChangeRead) }
    @objc func markAllRead() { desk.perform(.markAllRead) }

    @objc func toggleChanges() { desk.perform(.toggleChanges) }
    @objc func toggleCompare() { desk.perform(.toggleCompare) }
    @objc func showComparisons() { desk.perform(.showComparisons) }
    @objc func toggleSideBySide() { desk.perform(.toggleSideBySide) }
    @objc func toggleOnlyChanges() { desk.perform(.toggleOnlyChanges) }
    @objc func toggleSpaces() { desk.perform(.toggleSpaces) }
    @objc func toggleFollow() { desk.perform(.toggleFollow) }

    @objc func goBack() { desk.perform(.goBack) }
    @objc func goForward() { desk.perform(.goForward) }
    @objc func nextTab() { desk.perform(.nextTab) }
    @objc func previousTab() { desk.perform(.previousTab) }
    @objc func keepTab() { desk.perform(.keepTab) }
    @objc func closeTab() { desk.perform(.closeTab) }

    @objc func showQuickOpen() { desk.perform(.showQuickOpen) }
    @objc func showSearch() { desk.perform(.showSearch) }
    @objc func showSymbols() { desk.perform(.showSymbols) }
    @objc func showGoToLine() { desk.perform(.showGoToLine) }
    @objc func goToDefinitionAtCursor() { desk.perform(.goToDefinitionAtCursor) }
    @objc func findUsesAtCursor() { desk.perform(.findUsesAtCursor) }
    @objc func goToHidden() { desk.perform(.goToHidden) }

    @objc func showHistory() { desk.perform(.showHistory) }
    @objc func showBlame() { desk.perform(.showBlame) }
    @objc func showWorktrees() { desk.perform(.showWorktrees) }
    @objc func copyPath() { desk.perform(.copyPath) }
    @objc func copyLink() { desk.perform(.copyLink) }

    @objc func showFiles() { desk.perform(.showFiles) }
    @objc func showChanged() { desk.perform(.showChanged) }
    @objc func togglePreview() { desk.perform(.togglePreview) }
    @objc func collapse() { desk.perform(.collapse) }
    @objc func expand() { desk.perform(.expand) }
    @objc func collapseAll() { desk.perform(.collapseAll) }
    @objc func expandAll() { desk.perform(.expandAll) }

    @objc func toggleWrapping() { desk.perform(.toggleWrapping) }
    @objc func biggerText() { desk.perform(.biggerText) }
    @objc func smallerText() { desk.perform(.smallerText) }
    @objc func defaultText() { desk.perform(.defaultText) }

    @objc func copyReview() { asking.sendReview() }
    /// What was collected, to look through it once more.
    @objc func showReview(_ button: NSView) { asking.reviewMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 6), in: button) }
    @objc func writeNote() {
        if asking.isOpen, asking.box.hasWords { window?.makeFirstResponder(asking.box.text); return } // Keep what is written there.
        let side = sideInUse
        desk.writeNote(on: side.selectedLines(beside: side === code ? nil : code.textView.rows))
    }

    // MARK: Only on the Mac

    @objc func toggleSidebar(_ sender: Any?) {
        split.splitViewItems[0].isCollapsed.toggle()
        updateBars()
    }
    @objc func toggleCodeMap() { Settings.codeMap.value.toggle() }
    @objc func toggleAsking() { Settings.asksWhenSelecting.value.toggle() }

    /// For pages that need the internet, which the preview doesn't allow.
    @objc func openInBrowser() {
        guard let root = desk.workspace?.root, let current = desk.current, let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: root + "/" + current)], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
    }
    @objc func revealInFinder() {
        guard let root = desk.workspace?.root else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: root + (desk.current.map { "/" + $0 } ?? ""))])
    }

    /// The menu item may be used while the sidebar has the keyboard, so send it to the text directly.
    @objc func findInFile(_ sender: NSMenuItem) {
        desk.showWholeFile() // Searching only what is on screen would miss the rest without saying so.
        if !code.find(sender) { desk.notify(desk.current.flatMap(pageKind)?.hasSource == false ? "Find doesn’t work in this kind of file yet" : "Choose Show Source to search this file") }
    }

    /// Whether a menu command applies now.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let command = item.action.flatMap({ Command(rawValue: NSStringFromSelector($0)) }) {
            if command == .copyReview { item.title = asking.reviewTitle }
            item.state = desk.isOn(command) ? .on : .off
            return desk.can(command)
        }
        switch item.action {
        case #selector(toggleCodeMap): item.state = Settings.codeMap.value ? .on : .off; return true
        case #selector(toggleAsking): item.state = Settings.asksWhenSelecting.value ? .on : .off; return true
        case #selector(openInBrowser): return desk.current.flatMap(pageKind)?.opensInBrowser ?? false
        case #selector(revealInFinder): return desk.workspace != nil
        case #selector(findInFile(_:)): return !code.textView.rows.isEmpty || code.isPreviewing
        default: return true
        }
    }
}
