/// Comments for an agent.
extension Desk {
    /// A comment on some lines that says nothing yet. Nil if nothing can be said about what is open.
    public func note(on lines: Sheet.Lines?) -> AgentNote? {
        guard current != nil, let onScreen, let s = lines else { return nil }
        return AgentNote(path: onScreen, first: s.first, last: s.last, code: s.code, comment: "", removed: s.removed, commit: shownCommit?.short)
    }
    /// Opens a box for a comment on some lines. Without any, it says why there are none.
    public func writeNote(on lines: Sheet.Lines?) {
        if let note = note(on: lines) { view?.write(note) } else { notify(isPage ? "Choose Show Source to comment on lines" : sheet.rows.isEmpty ? "Open a text file first" : "Click to show these lines first") }
    }
    public func copy(_ note: AgentNote) {
        view?.copy(AgentNote.text(careful([note])))
        notify("Copied. Paste it to your agent")
        onUse?(.comment)
    }
    public func add(_ note: AgentNote) {
        review.append(note)
        notify("\(review.count) in review. Press \(Keys.copyReview) to hand over")
        onUse?(.comment)
    }
    func copyReview() {
        guard !review.isEmpty else { return }
        let notes = careful(review)
        view?.copy(AgentNote.text(notes))
        reviewIsOver("Copied \(review.count) \(review.count == 1 ? "comment" : "comments")\(notes == review ? "" : ", without lines that may be secret"). Paste to your agent")
    }
    /// The collected comments are where they belong.
    public func reviewIsOver(_ what: String, _ all: [AgentNote]? = nil) {
        review = all.map { gone in review.filter { !gone.contains($0) } } ?? []
        notify(what)
    }
    /// The same lines, numbered as they are by now. While somebody writes a comment, an agent may be adding lines above.
    public func upToDate(_ note: AgentNote) -> AgentNote {
        let count = note.last - note.first + 1, here = sheet.rows.indices.filter { sheet.rows[$0].isCurrent }
        guard note.path == current, !note.removed, note.commit == nil, !note.code.isEmpty, here.count >= count else { return note }
        let first = Array((note.code.components(separatedBy: "\n").first ?? "").utf16)
        let places = (0...here.count - count).filter { i in sheet.text.units[sheet.characters(ofRow: here[i])].elementsEqual(first) && sheet.string(ofRows: Array(here[i..<i + count])) == note.code }
        return places.map { Int(sheet.rows[here[$0]].line) + 1 }.min { abs($0 - note.first) < abs($1 - note.first) }.map { note.moved(to: $0) } ?? note
    }
    /// The same lines after the open file was edited or got another name. To be asked once for each time it was loaded.
    public func followed(_ note: AgentNote) -> AgentNote {
        guard let current, let root, !note.removed, note.commit == nil else { return note }
        if note.path == current {
            let line = sheet.document.newLine(of: Int32(note.first - 1))
            return note.moved(to: Int(line) + 1)
        }
        var st = stat()
        return shownChange?.movedFrom == note.path && lstat(root + "/" + note.path, &st) != 0 ? note.moved(to: note.first, in: current) : note
    }
    /// Lines from a file with secrets stay here, whichever way a comment goes. An agent that may read it can do that itself.
    public func careful(_ notes: [AgentNote]) -> [AgentNote] { notes.map { isSecret($0.path) ? $0.withoutCode : $0 } }
    /// Whether a file of this folder is for secrets, also if a link leads to it.
    public func isSecret(_ path: String) -> Bool { workspace.map { SavedReviews.isSecret(path, in: $0.root) } ?? Workspace.isSecret(path) }
    /// Goes back to the lines of a comment.
    public func show(_ note: AgentNote) { open(note.path, position: .match(line: Int32(note.first - 1), text: note.code.components(separatedBy: "\n").first?.trimmed() ?? "")) }
    /// Takes one comment out again.
    public func remove(_ note: AgentNote) { if let i = review.firstIndex(of: note) { review.remove(at: i); view?.update() } }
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
        // Lines from a file with secrets are never written anywhere.
        let notes = all.filter { !isSecret($0.path, in: root) }, before = store.read()
        if notes == self.notes(for: root, now: now) { return }
        var new = before.filter { read($0.value, now) != nil }
        new[root] = notes.isEmpty ? nil : try? PropertyListEncoder().encode(Saved(date: now, notes: notes))
        store.write(new)
    }
    /// Also if the file was opened through a link.
    static func isSecret(_ path: String, in root: String) -> Bool {
        guard let real = realpath(root + "/" + path, nil) else { return Workspace.isSecret(path) }
        defer { free(real) }
        return Workspace.isSecret(path) || Workspace.isSecret(String(cString: real))
    }
    /// Removes those that are too old.
    public static func clean(now: Date = Date()) {
        let all = store.read(), left = all.filter { read($0.value, now) != nil }
        if left.count < all.count { store.write(left) }
    }
}
