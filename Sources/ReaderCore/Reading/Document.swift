/// What to load, and how to show it.
public struct DocumentRequest {
    /// The opened folder, and the file's path inside it.
    public let root: String, rel: String
    public var change: Change?
    /// The version to compare with.
    public var earlier: Workspace.Baseline?
    /// What to show, if that isn't the file on disk.
    public var later: FileContents?
    public var showChanges = true, sideBySide = false, ignoreSpaces = false
    /// Leave out unchanged lines, except these. They are numbered as on screen now.
    public var onlyChanges = false, parts: [ClosedRange<Int32>] = []
    /// What is collapsed, numbered as on screen now.
    public var folds: Set<Fold> = []
    /// A line to go to, numbered as in the file.
    public var wanted: Int32?
    /// The contents on screen now, if the same file is loaded again.
    public var shown: Data?
    /// For files that this system can show other than as text.
    public var renderer: Renderer?
    public init(root: String, rel: String) { (self.root, self.rel) = (root, rel) }
}

/// Shows files other than as text, in whatever way a system has for that. Works on any queue.
public protocol Renderer {
    /// A picture, and its size in pixels. Nil if the file isn't one.
    func picture(_ file: DocumentRequest, _ data: Data) -> (picture: Any, width: Int, height: Int)?
    /// A formatted page, if one is wanted. The text is nil for files that aren't text.
    func page(_ file: DocumentRequest, _ data: Data, _ text: SourceText?) -> Any?
}

/// Everything needed to display one file. Built off the main thread.
public struct Document {
    public enum Marking { case content(Data), deleted, fromDisk }
    /// Rows next to each other that were changed in the same way.
    public struct Mark: Equatable {
        public enum Kind: UInt8 { case added = 1, removed = 2 }
        public internal(set) var rows: Range<Int>
        public let kind: Kind
    }

    public var rows: [Row] = [], text = CodeText()
    public internal(set) var message: String?
    /// What the system's `Renderer` made.
    public internal(set) var picture: Any?, page: Any?
    /// The earlier version, when shown side by side.
    public internal(set) var oldRows: [Row] = []
    public internal(set) var oldText = CodeText()
    /// Text for people, such as Markdown, rather than code.
    public var isProse = false
    /// Whether there was an earlier version to compare it with.
    public internal(set) var isCompared = false
    public internal(set) var added = 0
    public internal(set) var removed = 0
    /// Lines that differ from the earlier version only in spaces, and are shown as unchanged.
    public internal(set) var hiddenChanges = 0
    /// The last row only says how many more there are.
    public internal(set) var isCut = false
    /// The lines that each row in place of others stands for.
    public internal(set) var gaps: [ClosedRange<Int32>] = []
    private var gapTitles: [String] = []
    /// The rows in place of others that have changes behind them.
    public internal(set) var changedGaps: Set<Int> = []
    /// What can be collapsed, and what is.
    public internal(set) var folding: Folding?
    public internal(set) var folds: Set<Fold> = []
    /// Unchanged lines that are shown because someone asked for them.
    public internal(set) var parts: [ClosedRange<Int32>] = []
    /// Where the changes are. Worked out here, since looking at every row takes too long for the window in a long file.
    public private(set) var marks: [Mark] = []
    public var indentation: Indentation?
    /// How the file ends its lines, if it has more than one.
    public internal(set) var lineEnding: String?
    public internal(set) var languageName: String?
    public internal(set) var marking = Marking.fromDisk
    /// Where each line of the text that was on screen is now. Empty if none has moved.
    public internal(set) var moved: [Int32] = []
    public func newLine(of line: Int32) -> Int32 { moved.isEmpty ? line : moved[min(Int(line), moved.count - 1)] }

    public static let maxOpenSize = 20_000_000
    public static let maxHighlightUnits = 1_500_000
    /// Very long lines, as in minified files, take long to draw.
    public static let maxLineUnits = 20_000
    /// More rows than this can't be placed exactly on screen.
    public static let maxRows = 500_000

    public init() {}

    public static func load(_ request: DocumentRequest) -> Document {
        let path = request.root + "/" + request.rel, name = request.rel.lastPart, change = request.change
        var doc = Document()
        var old: SourceText?
        if case .content(let d)? = request.earlier { old = SourceText(data: d) }
        let byName = Language.forFile(name)
        doc.isProse = byName?.isProse == true || ["txt", "text"].contains(name.fileEnding)

        var st = stat(), data = Data()
        var isGone = false
        switch request.later {
        case .data(let d)?: data = d
        case .tooLarge(let size)?: doc.message = tooLarge(size); return doc
        case .lost?: doc.message = "Git doesn’t have this version of the file here."; return doc
        case .missing?: isGone = true
        case nil: isGone = stat(path, &st) != 0
        }
        if isGone {
            if change?.kind == .deleted {
                doc.marking = .deleted
                guard let old else { doc.message = "This file was deleted."; return doc }
                if !old.units.isEmpty { doc.rows = (0..<old.lineCount).map { Row(kind: .removed, line: Int32($0)) } }
                doc.removed = doc.rows.count
                doc.compose(new: SourceText(""), old: old, oldTokens: colours(old, old.units.isEmpty ? byName : Language.forFile(name, text: old)))
                doc.mark()
            } else { doc.message = "This file can’t be found. It may have been moved or deleted." }
            return doc
        }
        if request.later == nil {
            // Reading a pipe or device could block forever.
            guard st.st_mode & S_IFMT == S_IFREG else { doc.message = "This isn’t a regular file, so it can’t be shown."; return doc }
            guard st.st_size <= maxOpenSize else { doc.message = tooLarge(Int(st.st_size)); return doc }
            guard let found = FileManager.default.contents(atPath: path) else { doc.message = "You don’t have permission to read this file."; return doc }
            data = found
        }
        doc.marking = .content(data)
        if let (picture, width, height) = request.renderer?.picture(request, data) {
            doc.picture = picture
            doc.message = "\(width) × \(height) pixels, \(data.count.sizeForPeople)"
            return doc
        }
        let text = SourceText(data: data)
        if !data.isEmpty { doc.page = request.renderer?.page(request, data, text) }
        guard let new = text else {
            if doc.page == nil { doc.message = "This is a binary file, so it can’t be shown as text." }
            return doc
        }
        let language = Language.forFile(name, text: new)
        doc.indentation = Indentation(new)
        doc.languageName = language?.title
        if let end = data.firstIndex(of: 10) { doc.lineEnding = end > data.startIndex && data[end - 1] == 13 ? "CRLF" : "LF" }
        if let shown = request.shown, shown != data, let before = SourceText(data: shown), before.units.count + new.units.count <= 2 * maxHighlightUnits {
            var next: Int32 = 0
            for r in LineDiff.rows(old: before, new: new) { if r.kind != .added { doc.moved.append(next) }; if r.kind != .removed { next += 1 } }
        }
        var words = WordDiff.Marks()
        if request.showChanges, let old {
            doc.isCompared = true
            doc.rows = LineDiff.rows(old: old, new: new, ignoringSpaces: request.ignoreSpaces)
            if request.ignoreSpaces { doc.hiddenChanges = LineDiff.differences(doc.rows, old: old, new: new) }
            let blocks = LineDiff.blocks(doc.rows)
            for b in blocks { doc.added += b.new.count; doc.removed += b.old.count }
            words = WordDiff.marks(blocks, old: old, new: new)
        } else if !new.units.isEmpty { doc.rows = (0..<new.lineCount).map { Row(kind: .same, line: Int32($0)) } }
        let rest = max(0, doc.rows.count - maxRows)
        doc.rows.removeLast(rest)
        doc.isCut = rest > 0
        doc.parts = request.parts.map { p in
            if p.upperBound == .max { return p } // The whole file.
            let first = doc.newLine(of: p.lowerBound)
            return first...max(first, doc.newLine(of: p.upperBound))
        }
        // A formatted page always shows everything, and comments on it need all its lines.
        let hides = request.onlyChanges && doc.added + doc.removed > 0 && doc.page == nil
        let (tokens, symbols) = language.flatMap { new.units.count <= maxHighlightUnits ? Highlighter.all(new, $0) : nil } ?? ([], [])
        let folding = Folding(symbols, new)
        doc.folding = folding
        doc.folds = folding.find(request.folds, line: doc.newLine)
        if let line = request.wanted { doc.folds = doc.folds.filter { f in !folding.parts.contains { $0.fold == f && $0.lines.contains(line) } } }
        let folds = doc.page == nil ? doc.folds : []
        // Characters that can't be seen must not be left out without a word.
        let kept = hides || !folds.isEmpty ? HiddenCharacters.lines(new) : []
        /// All rows that go away, for either reason.
        func left(out rows: [Row], _ new: [Row]) -> [Range<Int>] {
            var out: [Range<Int>] = []
            let far = hides ? LineDiff.gaps(rows, shown: doc.parts, kept: kept) : []
            for r in (far + folding.rows(new, folds, kept: kept)).sorted(by: { $0.lowerBound < $1.lowerBound }) {
                if let last = out.last, r.lowerBound < last.upperBound { out[out.count - 1] = last.lowerBound..<max(last.upperBound, r.upperBound) } else { out.append(r) }
            }
            return out
        }
        if hides, let line = request.wanted, LineDiff.gaps(doc.rows, shown: doc.parts, kept: kept).contains(where: { doc.rows[$0.lowerBound].line <= line && line <= doc.rows[$0.upperBound - 1].line }) {
            doc.parts.append(max(0, line - 3)...line + 3)
        }
        if request.sideBySide, doc.added + doc.removed > 0, let old {
            var sides = LineDiff.sideBySide(doc.rows, pairs: words.pairs)
            var before = Document()
            if hides || !folds.isEmpty {
                // Both sides change in the same rows, so they stay level.
                let both = zip(sides.new, sides.old).map { $1.kind == .same ? $0 : $1 }, gaps = left(out: both, sides.new)
                doc.hide(gaps, in: &sides.new, both, symbols)
                before.gapTitles = doc.gapTitles
                for g in gaps.reversed() { sides.old.replaceSubrange(g, with: [Row(kind: .gap, line: sides.old[g.lowerBound].line)]) }
            }
            before.rows = sides.old.map { $0.kind == .removed ? Row(kind: .same, line: $0.line) : $0 }
            before.compose(new: old, tokens: colours(old, language), words: words.old, rest: rest)
            doc.oldRows = sides.old + before.rows[sides.old.count...]
            doc.oldText = before.text
            doc.rows = sides.new
        } else if hides || !folds.isEmpty {
            var rows = doc.rows
            doc.hide(left(out: rows, rows), in: &rows, rows, symbols)
            doc.rows = rows
        }
        let shownOld = doc.rows.contains { $0.kind == .removed } ? old : nil
        doc.compose(new: new, tokens: tokens, words: words.new, old: shownOld, oldTokens: colours(shownOld, language), oldWords: words.old, rest: rest)
        doc.mark()
        return doc
    }

    private mutating func mark() {
        for i in 0..<rows.count - (isCut ? 1 : 0) {
            let kind = rows[i].kind
            if kind == .same || kind == .gap && !changedGaps.contains(i) { continue }
            // Beside the earlier version, an empty row stands for a removed line.
            let mark: Mark.Kind = kind == .added || kind == .gap ? .added : .removed
            if let last = marks.last, last.kind == mark, last.rows.upperBound == i { marks[marks.count - 1].rows = last.rows.lowerBound..<i + 1 } else { marks.append(Mark(rows: i..<i + 1, kind: mark)) }
        }
    }

    /// Puts one row in place of each range, and says how many lines it stands for and what the next lines belong to.
    /// - Parameter both: The rows with what changed on either side.
    private mutating func hide(_ ranges: [Range<Int>], in rows: inout [Row], _ both: [Row], _ symbols: [Symbol]) {
        guard !ranges.isEmpty else { return }
        // The lines that are collapsed, in order and never touching each other.
        var closed: [ClosedRange<Int32>] = []
        for p in folding?.parts ?? [] where folds.contains(p.fold) {
            if let last = closed.last, p.lines.lowerBound <= last.upperBound + 1 { closed[closed.count - 1] = last.lowerBound...max(last.upperBound, p.lines.upperBound) } else { closed.append(p.lines) }
        }
        var out: [Row] = [], at = 0, next = 0, fold = 0
        for r in ranges {
            out += rows[at..<r.lowerBound]
            let lines = rows[r].filter(\.isCurrent), changed = both[r].filter(\.isChange).count
            // With only removed lines behind it, the row belongs to the line above.
            let first = lines.first?.line ?? rows[..<r.lowerBound].last(where: \.isCurrent)?.line ?? 0
            if changed > 0 { changedGaps.insert(out.count) }
            out.append(Row(kind: .gap, line: first))
            gaps.append(first...(lines.last?.line ?? first))
            while fold < closed.count, closed[fold].upperBound < first { fold += 1 }
            let isFold = fold < closed.count && closed[fold].lowerBound <= gaps.last!.upperBound
            var title = "⋯  \(r.count.forPeople) \(changed > 0 ? "" : isFold ? "" : "unchanged ")\(r.count == 1 ? "line" : "lines")"
            if changed > 0 { title += ", \(changed.forPeople) changed" }
            if !isFold, let after = rows[r.upperBound...].first(where: \.isCurrent) {
                while next < symbols.count, symbols[next].line < after.line { next += 1 }
                if let around = symbols[..<next].suffix(500).last(where: { $0.lastLine >= after.line }) { title += "  \(around.name)" }
            }
            gapTitles.append(title)
            at = r.upperBound
        }
        rows = out + rows[at...]
    }

    private static func tooLarge(_ size: Int) -> String { "This file is too large to show (\(size.sizeForPeople))." }

    private static func colours(_ text: SourceText?, _ language: Language?) -> [Token] {
        guard let text, let language, text.units.count <= maxHighlightUnits else { return [] }
        return Highlighter.tokens(text, language)
    }

    /// Joins the text of all rows, and moves the colours and the marked words along. `rest` is the number of rows left out at the end.
    private mutating func compose(new: SourceText, tokens newTokens: [Token] = [], words: [Range<Int>] = [], old: SourceText? = nil, oldTokens: [Token] = [], oldWords: [Range<Int>] = [], rest: Int = 0) {
        func depths(_ t: SourceText?, _ tokens: [Token]) -> [Int16] { t.map { tokens.isEmpty || isProse ? [] : Brackets.depths($0, tokens) } ?? [] }
        let newDepths = depths(new, newTokens), oldDepths = depths(old, oldTokens)
        let starts = new.lineStarts
        // Usually the text is the file as it is.
        if old == nil, rest == 0, rows.count == starts.count, rows.allSatisfy(\.isCurrent),
           starts.indices.allSatisfy({ ($0 + 1 < starts.count ? starts[$0 + 1] : new.units.count) - starts[$0] <= Self.maxLineUnits }) {
            var units = new.units
            if units.last == 10 { units.removeLast() }
            text = CodeText(units: units, tokens: newTokens, starts: starts.map(Int32.init), words: words, depths: newDepths)
            return
        }
        var units: [UInt16] = []
        units.reserveCapacity(new.units.count + 64)
        var spans: [Token] = []
        spans.reserveCapacity(newTokens.count)
        var marked: [Range<Int>] = []
        // Rows visit each version's lines in order, so one cursor per version is enough.
        var newCursor = 0, oldCursor = 0, newWord = 0, oldWord = 0

        func append(_ t: SourceText, _ line: Int, _ tokens: [Token], _ cursor: inout Int, _ words: [Range<Int>], _ word: inout Int) {
            let r = t.lineRange(line)
            var end = min(r.upperBound, r.lowerBound + Self.maxLineUnits)
            if end < r.upperBound, t.units[end - 1] & 0xFC00 == 0xD800 { end -= 1 } // Don't split an emoji.
            let shift = units.count - r.lowerBound
            units.append(contentsOf: t.units[r.lowerBound..<end])
            while cursor < tokens.count, Int(tokens[cursor].start) < r.lowerBound { cursor += 1 }
            while cursor < tokens.count, Int(tokens[cursor].start) < r.upperBound {
                let k = tokens[cursor]
                let length = min(Int(k.length), end - Int(k.start))
                if length > 0 { spans.append(Token(start: Int32(Int(k.start) + shift), length: Int32(length), kind: k.kind)) }
                cursor += 1
            }
            while word < words.count, words[word].lowerBound < r.upperBound {
                let place = words[word]
                if place.lowerBound >= r.lowerBound { marked.append(place.lowerBound + shift..<place.upperBound + shift) }
                word += 1
            }
            if end < r.upperBound { units.append(contentsOf: Array("  … \(r.upperBound - end) more characters".utf16)) }
        }

        var places: [Int32] = [], gap = 0, depths: [Int16] = []
        places.reserveCapacity(rows.count + 1)
        for (i, row) in rows.enumerated() {
            if i > 0 { units.append(10) }
            places.append(Int32(units.count))
            let depth = row.kind == .removed && old != nil ? oldDepths : newDepths
            if !newDepths.isEmpty || !oldDepths.isEmpty { depths.append(row.kind != .filler && row.kind != .gap && depth.indices.contains(Int(row.line)) ? depth[Int(row.line)] : 0) }
            if row.kind == .filler { continue }
            if row.kind == .gap {
                let title = Array(gapTitles[gap].utf16)
                spans.append(Token(start: Int32(units.count), length: Int32(title.count), kind: .comment))
                units += title
                gap += 1
                continue
            }
            if row.kind == .removed, let old { append(old, Int(row.line), oldTokens, &oldCursor, oldWords, &oldWord) }
            else { append(new, Int(row.line), newTokens, &newCursor, words, &newWord) }
        }
        if rest > 0 {
            rows.append(Row(kind: .filler, line: 0))
            units.append(10)
            places.append(Int32(units.count))
            units += Array("… \(rest.forPeople) more \(rest == 1 ? "line isn’t" : "lines aren’t") shown".utf16)
        }
        text = CodeText(units: units, tokens: spans, starts: places, words: marked, depths: depths)
    }
}
