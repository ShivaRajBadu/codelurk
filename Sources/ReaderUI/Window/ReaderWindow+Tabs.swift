import AppKit
import ReaderCore

/// Tabs.
extension ReaderWindow {
    func showInTab(_ rel: String) {
        if let current, !isLoading, let i = tabs.firstIndex(where: { $0.path == current }) { tabs[i].line = code.topLine; tabs[i].seen = shownChange; tabs[i].wasLeft = true }
        if tabs.contains(where: { $0.path == rel }) { return }
        if let i = tabs.firstIndex(where: { !$0.kept }) { tabs[i] = Tab(path: rel) } else { tabs.append(Tab(path: rel)) }
    }

    func keep(_ rel: String) {
        guard let i = tabs.firstIndex(where: { $0.path == rel }) else { return }
        tabs[i].kept = true
        updateHeader()
    }
    @objc func keepTab() { if let current { keep(current) } }

    func close(_ rel: String) {
        guard let i = tabs.firstIndex(where: { $0.path == rel }) else { return }
        tabs.remove(at: i)
        guard rel == current else { updateHeader(); return }
        if let next = tabs.indices.contains(i) ? tabs[i] : tabs.last { open(next.path, remember: false); return }
        note?.popover.close()
        showNothing()
    }
    @objc func closeTab() { if let current { close(current) } else { window?.performClose(nil) } }
    @objc func nextTab() { switchTab(1) }
    @objc func previousTab() { switchTab(-1) }
    private func switchTab(_ by: Int) {
        guard tabs.count > 1, let i = tabs.firstIndex(where: { $0.path == current }) else { return }
        open(tabs[(i + by + tabs.count) % tabs.count].path)
    }

    func validateTabs(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(nextTab), #selector(previousTab): return tabs.count > 1
        case #selector(keepTab): return tabs.contains { $0.path == current && !$0.kept }
        default: return nil
        }
    }
}
