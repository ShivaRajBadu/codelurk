/// An open file. Only its place is remembered; the text is loaded again when shown, so tabs cost no memory.
public struct Tab: Equatable {
    public let path: String
    /// Kept open. The one tab that isn't is reused by the next file you look at.
    public internal(set) var kept = false
    /// The line at the top, and the change on screen, when it was left.
    var line: Int32 = 0
    var seen: Change?
    var wasLeft = false
}

extension Desk {
    /// What the tabs are called. Files with the same name also say which folder they are in.
    public var tabTitles: [String] {
        let all = Dictionary(grouping: tabs) { $0.path.lastPart }
        return tabs.map { t in
            let name = t.path.lastPart, folder = t.path.parentFolder.lastPart
            return (all[name]!.count > 1 ? (folder.isEmpty ? "./" : folder + "/") + name : name).visible
        }
    }

    func showInTab(_ rel: String) {
        if let current, !isLoading, let i = tabs.firstIndex(where: { $0.path == current }) { tabs[i].line = topLine; tabs[i].seen = shownChange; tabs[i].wasLeft = true }
        if tabs.contains(where: { $0.path == rel }) { return }
        if let i = tabs.firstIndex(where: { !$0.kept }) { tabs[i] = Tab(path: rel) } else { tabs.append(Tab(path: rel)) }
    }

    public func keep(_ rel: String) {
        guard let i = tabs.firstIndex(where: { $0.path == rel }) else { return }
        tabs[i].kept = true
        view?.update()
    }
    public func close(_ rel: String) {
        guard let i = tabs.firstIndex(where: { $0.path == rel }) else { return }
        tabs.remove(at: i)
        guard rel == current else { view?.update(); return }
        if let next = tabs.indices.contains(i) ? tabs[i] : tabs.last { open(next.path, remember: false) } else { showNothing() }
    }
    func switchTab(_ by: Int) {
        guard tabs.count > 1, let i = tabs.firstIndex(where: { $0.path == current }) else { return }
        open(tabs[(i + by + tabs.count) % tabs.count].path)
    }

    /// Open files that were moved stay open under their new name.
    func followMoves() {
        guard let root, !isOneCommit else { return }
        func new(_ path: String) -> String? { var st = stat(); return lstat(root + "/" + path, &st) == 0 ? nil : changes.first { $0.value.movedFrom == path }?.key }
        for tab in tabs {
            guard let path = new(tab.path), let i = tabs.firstIndex(of: tab) else { continue }
            if tabs.contains(where: { $0.path == path }) { tabs.remove(at: i); continue }
            tabs[i] = Tab(path: path, kept: tab.kept, line: tab.line, seen: tab.seen, wasLeft: tab.wasLeft)
            previewChoice[path] = previewChoice[tab.path]
        }
        if let current, let path = new(current) { open(path, position: .keep, remember: false) }
    }
}
