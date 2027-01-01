/// The cursor and the selection: words, moving, and staying in place while the file changes.
extension Sheet {
    public enum Step { case character, word, row, rowEdge, page, text }

    public var selection: Range<Int> { min(anchor, head)..<max(anchor, head) }
    public func select(from anchor: Int, to head: Int) {
        self.anchor = min(max(0, anchor), text.units.count)
        self.head = min(max(0, head), text.units.count)
        showsCursorLine = true
    }
    public func select(_ range: Range<Int>) { select(from: range.lowerBound, to: range.upperBound) }

    // MARK: Pointer

    /// Begins to select at a place, by characters, words or rows.
    /// - Parameter extends: Keep the end of the selection that is further away.
    public func press(at index: Int, by step: Step, extends: Bool = false) {
        // The row where it began stays a part of it. After selecting upwards, that is the one before the anchor.
        pressed = (!extends ? unit(step, around: index) : step == .row ? unit(.row, around: anchor > head ? anchor - 1 : anchor) : anchor..<anchor, step)
        if extends { drag(to: index) } else { select(pressed.at) }
    }
    /// Grows the selection by whole words or rows after a double or triple click.
    public func drag(to index: Int) {
        let end = unit(pressed.by, around: index)
        if end.lowerBound < pressed.at.lowerBound { select(from: pressed.at.upperBound, to: end.lowerBound) }
        else { select(from: pressed.at.lowerBound, to: max(end.upperBound, pressed.at.upperBound)) }
    }
    private func unit(_ step: Step, around index: Int) -> Range<Int> {
        guard !rows.isEmpty else { return 0..<0 }
        switch step {
        case .word: return word(at: index)
        case .row:
            let r = characters(ofRow: row(at: index))
            return r.lowerBound..<min(r.upperBound + 1, text.units.count)
        default: return index..<index
        }
    }

    // MARK: Words

    private enum Class { case name, space, other }
    private static func kind(_ c: UInt16) -> Class {
        if (c | 32) &- 97 < 26 || c &- 48 < 10 || c == 95 || c == 36 || c > 127 { return .name }
        return c == 32 || c == 9 ? .space : .other
    }

    /// The name, gap or single sign at a place, inside its row.
    public func word(at index: Int) -> Range<Int> {
        let r = characters(ofRow: row(at: index)), units = text.units
        guard !r.isEmpty else { return r }
        // Just behind a name still means that name.
        let i = index == r.upperBound || (index > r.lowerBound && Self.kind(units[index]) != .name && Self.kind(units[index - 1]) == .name) ? index - 1 : index
        let k = Self.kind(units[i])
        if k == .other { return i..<i + 1 }
        var a = i, b = i + 1
        while a > r.lowerBound, Self.kind(units[a - 1]) == k { a -= 1 }
        while b < r.upperBound, Self.kind(units[b]) == k { b += 1 }
        return a..<b
    }

    /// The identifier around a place.
    public func name(at index: Int) -> String? {
        guard !rows.isEmpty else { return nil }
        let r = word(at: index)
        guard !r.isEmpty, r.count <= 200, Self.kind(text.units[r.lowerBound]) == .name, text.units[r.lowerBound] &- 48 >= 10 else { return nil }
        return string(r)
    }

    // MARK: Moving

    /// Where the cursor goes from here. Going up and down depends on how wide letters are, so the window finds those places.
    public func place(_ step: Step, isForward: Bool, extends: Bool) -> Int {
        switch step {
        // Without Shift, the first press only lets go of the selection, on the side it moves to.
        case .character: return !extends && anchor != head ? (isForward ? max(anchor, head) : min(anchor, head)) : character(from: head, isForward)
        case .word: return word(from: head, isForward)
        case .rowEdge: let r = characters(ofRow: row(at: head)); return isForward ? r.upperBound : r.lowerBound
        case .text: return isForward ? text.units.count : 0
        case .row, .page: return head
        }
    }

    /// The next place, skipping the inside of characters made of several parts, such as emoji. Hidden ones count as their signs.
    public func character(from index: Int, _ isForward: Bool) -> Int {
        let i = isForward ? index : index - 1
        guard text.units.indices.contains(i) else { return index }
        let r = characters(ofRow: row(at: i))
        guard i < r.upperBound else { return isForward ? index + 1 : index - 1 } // A line ending
        let c = Self.character(at: i, in: text.shown[r])
        return isForward ? c.upperBound : c.lowerBound
    }
    /// All parts of the character that one of them belongs to.
    static func character(at i: Int, in row: ArraySlice<UInt16>) -> Range<Int> {
        if (max(row.startIndex, i - 1)..<min(row.endIndex, i + 2)).allSatisfy({ row[$0] < 0x80 }) { return i..<i + 1 }
        let s = String(decoding: row, as: UTF16.self), inside = s.utf16.index(s.startIndex, offsetBy: i - row.startIndex), end = s.index(after: inside)
        return row.startIndex + s.utf16.distance(from: s.startIndex, to: s.index(before: end))..<row.startIndex + s.utf16.distance(from: s.startIndex, to: end)
    }
    private func word(from index: Int, _ isForward: Bool) -> Int {
        let units = text.units
        var i = index
        func next() -> Class? { let k = isForward ? i : i - 1; return units.indices.contains(k) ? Self.kind(units[k]) : nil }
        while let k = next(), k != .name { i += isForward ? 1 : -1 }
        while next() == .name { i += isForward ? 1 : -1 }
        return i
    }

    /// The next hidden characters after the selection. Starts again at the top after the last.
    public func nextHidden() -> Range<Int>? {
        let s = selection
        return text.hidden.first { $0.lowerBound > s.lowerBound || $0.lowerBound == s.lowerBound && s.isEmpty } ?? text.hidden.first
    }

    // MARK: Staying in place

    /// The cursor or the selection, as it can be found again in a new version of the file.
    public struct Kept {
        fileprivate struct Spot { let kind: Row.Kind, line: Int32, column: Int }
        fileprivate let from: Spot, to: Spot, isJump: Bool
    }
    public func kept(for new: Document) -> Kept? {
        func spot(at index: Int) -> Kept.Spot? {
            let i = row(at: index), row = rows[i]
            return row.kind == .filler || row.kind == .gap ? nil : Kept.Spot(kind: row.isCurrent ? .same : .removed, line: row.isCurrent ? new.newLine(of: row.line) : row.line, column: index - characters(ofRow: i).lowerBound)
        }
        guard showsCursorLine, !rows.isEmpty, let from = spot(at: selection.lowerBound), let to = spot(at: selection.upperBound) else { return nil }
        return Kept(from: from, to: to, isJump: jumped != nil)
    }
    public func restore(_ kept: Kept) {
        func index(of s: Kept.Spot) -> Int? {
            guard let i = s.kind == .same ? row(ofLine: s.line) : rows.firstIndex(where: { $0.kind == .removed && $0.line == s.line }) else { return nil }
            let r = characters(ofRow: i)
            return r.lowerBound + min(s.column, r.count)
        }
        guard let from = index(of: kept.from), let to = index(of: kept.to) else { return }
        select(min(from, to)..<max(from, to))
        if kept.isJump { jumped = row(at: from) }
    }

    // MARK: Changes

    /// First row of each block of changed lines.
    public var hunks: [Int] {
        let all = document.marks
        return all.indices.filter { $0 == 0 || all[$0 - 1].rows.upperBound < all[$0].rows.lowerBound }.map { all[$0].rows.lowerBound }
    }
    /// The next or the previous change, if there are more in this file.
    /// - Parameters:
    ///   - visible: The rows on screen. After scrolling away by hand, these count instead of the last jump.
    ///   - place: The row at the height where changes are shown.
    public func nextChange(_ isForward: Bool, visible: Range<Int>, place: Int) -> Int? {
        let here = jumped.flatMap { visible.contains($0) ? $0 : nil } ?? place
        return isForward ? hunks.first { $0 > here } : hunks.last { $0 < here }
    }
    /// Goes to a row, and to some words on it if they are there. Gives what to point out.
    public func jump(to row: Int, words: String = "") -> (place: Range<Int>, isWords: Bool) {
        jumped = row
        let all = characters(ofRow: row), found = words.isEmpty ? nil : Self.matches(of: words, in: text.units, inside: all, most: 1).first
        select(found ?? all.lowerBound..<all.lowerBound)
        return (found ?? all, found != nil)
    }

    /// The changed row at the cursor, or the one that was jumped to last.
    public var changeAtCursor: Row? {
        guard let i = showsCursorLine ? row(at: selection.lowerBound) : jumped, rows.indices.contains(i) else { return nil }
        // Beside the earlier version, an empty row stands for the removed line next to it.
        if rows[i].kind == .filler { return document.oldRows.indices.contains(i) && document.oldRows[i].kind == .removed ? document.oldRows[i] : nil }
        return rows[i].isChange ? rows[i] : nil
    }

    /// Some lines as they are numbered in the current file, from 1. Removed ones have the number of the line above them.
    public typealias Lines = (first: Int, last: Int, code: String, removed: Bool)
    /// The selected lines, or the line with the cursor. Without a cursor, what counts is the first line on screen.
    /// The earlier version, beside the current one, gives the rows of that one: both have equally many.
    public func selectedLines(visible: Range<Int>, beside right: [Row]? = nil) -> Lines? {
        let rows = rows, s = selection
        guard !rows.isEmpty, document.message == nil else { return nil }
        let a = showsCursorLine ? row(at: s.lowerBound) : visible.first { rows[$0].isCurrent } ?? visible.lowerBound
        // Dragging to the start of the next line doesn't include that line.
        let b = s.isEmpty ? a : row(at: s.upperBound - 1)
        func nearest(_ rows: ArraySlice<Row>) -> Int { rows.last { $0.isCurrent }.map { Int($0.line) + 1 } ?? 1 }
        if let other = right {
            guard other.count == rows.count else { return nil }
            let some = (a...b).filter { rows[$0].kind != .filler && rows[$0].kind != .gap }
            if let first = some.first, let last = some.last, some.allSatisfy({ rows[$0].kind == .same }) { return (Int(other[first].line) + 1, Int(other[last].line) + 1, string(ofRows: some), false) }
            let near = nearest(other[...a])
            return some.isEmpty ? nil : (near, near, string(ofRows: some), true)
        }
        let current = (a...b).filter { rows[$0].isCurrent }
        if let first = current.first, let last = current.last { return (Int(rows[first].line) + 1, Int(rows[last].line) + 1, string(ofRows: (a...b).filter { rows[$0].isCurrent || rows[$0].kind == .gap }), false) }
        let removed = (a...b).filter { rows[$0].kind == .removed }
        if removed.isEmpty { return nil } // Only a row in place of hidden lines.
        let near = nearest(rows[..<a])
        return (near, near, string(ofRows: removed), true)
    }
    /// The same for lines that were chosen on a formatted page.
    public func lines(_ lines: ClosedRange<Int>) -> Lines? {
        guard document.message == nil, let a = row(ofLine: Int32(lines.lowerBound)) else { return nil }
        let shown = rows[a...].prefix { !$0.isCurrent || $0.line <= lines.upperBound }.indices.filter { rows[$0].isCurrent }
        return (lines.lowerBound + 1, lines.lowerBound + max(1, shown.count), string(ofRows: shown), false)
    }
}
