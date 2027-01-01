/// What the window says around the code.
extension Desk {
    /// How a piece of text is coloured.
    public enum Tone { case quiet, added, removed }

    /// What the line above the code says about the changes of the open file.
    public var about: [(text: String, tone: Tone)] {
        guard let current else { return [] }
        guard let change = changes[current] else {
            if case .only(let c) = comparison { return [("Not changed in \(c.short). This is the current file", .quiet)] }
            return []
        }
        let doc = sheet.document
        var out = [(text: change.label, tone: Tone.quiet)]
        func add(_ text: String, _ tone: Tone = .quiet) { out.append((text.visible, tone)) }
        if !isLoading, doc.added + doc.removed > 0 {
            add("  ")
            add("+\(doc.added)", .added)
            add(" ")
            add("−\(doc.removed)", .removed)
        } else if !isLoading, showsChanges, change.kind == .modified, change.movedFrom == nil, doc.hiddenChanges == 0, !doc.rows.isEmpty { add(doc.isCompared ? "  no lines changed" : "  no earlier version to compare with") }
        if !isLoading, doc.hiddenChanges > 0 { add("  \(doc.hiddenChanges.forPeople) whitespace \(doc.hiddenChanges == 1 ? "change" : "changes") hidden") }
        if let i = list.files.firstIndex(of: current), list.files.count > 1 { add("  \((i + 1).forPeople) of \(list.files.count.forPeople)") }
        if comparison != .lastRead { add("  " + comparisonName) }
        return out
    }
    /// How many characters of the open file can't be seen.
    public var hiddenWords: String? {
        let n = isLoading ? 0 : sheet.text.hiddenCount
        return n == 0 ? nil : "\(n.forPeople) hidden \(n == 1 ? "character" : "characters")"
    }

    /// Where the cursor is, or how long the file is, and what kind of text it is. Nothing where there is no code on screen.
    public var whereabouts: (line: String, indent: String, ending: String, language: String) {
        let doc = sheet.document, hasCode = hasCode
        let language = current == nil ? "" : doc.languageName ?? (hasCode ? "Plain text" : "")
        guard hasCode else { return ("", "", "", language) }
        // The last ones may not be shown.
        let count = Int(max(doc.rows.last { $0.isCurrent }?.line ?? 0, doc.gaps.last?.upperBound ?? 0)) + 1
        var line = count.forPeople + (count == 1 ? " line" : " lines")
        if sheet.showsCursorLine { line = lineOfReader.map { "Ln \($0 + 1), Col \(sheet.head - sheet.characters(ofRow: sheet.row(at: sheet.head)).lowerBound + 1)" } ?? "Removed line" }
        return (line, doc.indentation.map { $0.usesTabs ? "Tabs" : "Spaces: \($0.width)" } ?? "", doc.lineEnding ?? "", language)
    }
    /// The line with the cursor, or the first one on screen. Nil for a line that was removed.
    private var lineOfReader: Int32? {
        guard hasCode else { return nil }
        let row = sheet.showsCursorLine ? sheet.row(at: sheet.head) : rowsOnScreen.lowerBound
        return row < sheet.rows.count && sheet.rows[row].isCurrent ? sheet.rows[row].line : nil
    }
    /// The same as folders, a file and a function.
    public var crumbs: [String] {
        let part = isLoading ? nil : lineOfReader.flatMap { sheet.document.folding?.around($0)?.fold.name.visible.shortened(60) }
        return (current?.split(separator: "/").map { String($0).visible } ?? []) + (part.map { [$0] } ?? [])
    }

    // MARK: Messages

    /// How long a message can be read.
    public static var noticeTime = 4.0

    /// Shows a short message, then puts the usual text back.
    /// - Parameters:
    ///   - canWait: It isn't about something the person just did, so it doesn't push another message away.
    ///   - stays: Until `endNotice`, or until another message comes.
    public func notify(_ text: String, canWait: Bool = false, stays: Bool = false) {
        if canWait, notice != nil { laterNotices.append(text); return }
        notice = text.visible
        noticeID += 1
        view?.update()
        view?.announce(text)
        if stays { return }
        let id = noticeID
        Answers.queue.asyncAfter(deadline: .now() + Self.noticeTime) { [weak self] in if let self, id == noticeID { nextNotice() } }
    }
    private func nextNotice() {
        notice = nil
        view?.update()
        if !laterNotices.isEmpty { notify(laterNotices.removeFirst()) }
    }
    /// Takes this message away, if it is still there.
    public func endNotice(_ text: String) { if notice == text || notice == nil { nextNotice() } }

    /// What somebody hears who tries to edit.
    public static let refusals = ["Nope. Your AI writes, you lurk.", "Nice try. This is a reading app.", "You can’t type here. Your agent can."]
    public func typed() { notify(Self.refusals.randomElement()!) }
}

extension Change {
    public var label: String {
        if let movedFrom { return "Moved from \(movedFrom.visible)" }
        switch kind { case .added: return "New file"; case .modified: return "Modified"; case .deleted: return "Deleted" }
    }
}

extension String {
    /// For names and words that come from the opened folder, or from git: hidden characters in them can be seen.
    public var visible: String { HiddenCharacters.safe(self) }
    /// Cut to a number of characters, with a sign that there is more.
    public func shortened(_ most: Int) -> String { count > most ? prefix(most - 1).trimmed() + "…" : self }
}
