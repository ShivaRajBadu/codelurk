/// Comments for an agent.
extension Desk {
    /// Opens a box for a comment on some lines. Without any, it says why there are none.
    public func writeNote(on lines: Sheet.Lines?) {
        guard let current, let s = lines else { notify(isPage ? "Choose Show Source to comment on lines" : "Open a text file first"); return }
        view?.write(AgentNote(path: current, first: s.first, last: s.last, code: s.code, comment: "", removed: s.removed, commit: shownCommit?.short))
    }
    public func copy(_ note: AgentNote) {
        view?.copy(AgentNote.text([note]))
        notify("Copied. Paste it to your agent")
        onUse?(.comment)
    }
    public func add(_ note: AgentNote) {
        review.append(note)
        notify("\(review.count) in review. Press \(Keys.copyReview) to copy")
        onUse?(.comment)
    }
    func copyReview() {
        guard !review.isEmpty else { return }
        view?.copy(AgentNote.text(review))
        notify("Copied \(review.count) \(review.count == 1 ? "comment" : "comments"). Paste to your agent")
        review = []
    }
}

/// Comments that weren't copied yet, kept for each folder. Nobody should have to write them twice, whatever closed the app.
public enum SavedReviews {
    /// Where they are kept, by folder. Each system has its own place for that.
    public static var store: (read: () -> [String: Data], write: ([String: Data]) -> Void) = ({ [:] }, { _ in })
    private struct Saved: Codable { let date: Date, notes: [AgentNote] }
    /// After this they would only be in the way.
    static let maxAge = 30 * 86_400.0
    private static func read(_ data: Data?, _ now: Date) -> Saved? {
        data.flatMap { try? PropertyListDecoder().decode(Saved.self, from: $0) }.flatMap { now.timeIntervalSince($0.date) < maxAge ? $0 : nil }
    }

    public static func notes(for root: String, now: Date = Date()) -> [AgentNote] { read(store.read()[root], now)?.notes ?? [] }
    public static func set(_ all: [AgentNote], for root: String, now: Date = Date()) {
        // Lines from a file with secrets are never written anywhere, also if it was opened through a link.
        func isSecret(_ path: String) -> Bool {
            guard let real = realpath(root + "/" + path, nil) else { return Workspace.isSecret(path) }
            defer { free(real) }
            return Workspace.isSecret(path) || Workspace.isSecret(String(cString: real))
        }
        let notes = all.filter { !isSecret($0.path) }, before = store.read()
        if notes == self.notes(for: root, now: now) { return }
        var new = before.filter { read($0.value, now) != nil }
        new[root] = notes.isEmpty ? nil : try? PropertyListEncoder().encode(Saved(date: now, notes: notes))
        store.write(new)
    }
    /// Removes those that are too old.
    public static func clean(now: Date = Date()) {
        let all = store.read(), left = all.filter { read($0.value, now) != nil }
        if left.count < all.count { store.write(left) }
    }
}
