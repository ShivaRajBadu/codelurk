/// Where to scroll, and what to point out there. Heights are counted in lines, and each window knows how high one of them is.
extension Sheet {
    /// Where to go in a file when it is shown.
    public enum Position {
        case top, firstChange, lastChange, keep, match(line: Int32, text: String), restore(line: Int32)
        /// A heading that a link leads to, by its name.
        case part(String)
    }

    /// The part of the text that can be seen. With some room above the text, it begins before line 0 at the very top.
    public struct Screen {
        public var top: Double, height: Double
        public init(top: Double, height: Double) { (self.top, self.height) = (top, height) }
    }
    public func rows(on s: Screen) -> Range<Int> {
        if rows.isEmpty || s.top + s.height <= 0 { return 0..<0 }
        if s.top >= Double(lineCount) { return rows.count..<rows.count }
        return row(atLine: Int(max(0, s.top)))..<row(atLine: Int((s.top + s.height).nextDown)) + 1
    }

    /// A line of the file, and how far below the top of the screen it is.
    public typealias Anchor = (line: Int32, offset: Double)
    /// The first line of the file on screen, so that lines added above it don't move what is being read. Nil at the very top.
    public func anchor(on s: Screen) -> Anchor? {
        s.top < 0 ? nil : rows(on: s).first { rows[$0].isCurrent }.map { (rows[$0].line, Double(line(ofRow: $0)) - s.top) }
    }

    /// What stays in place when a new version of the open file is shown.
    public struct Held {
        fileprivate let anchor: Anchor?, cursor: Kept?
        public var line: Int32? { anchor?.line }
    }
    /// Notes that while the old version is still here.
    /// - Parameter anchor: Another line that has to be at a certain height, instead of the first one on screen.
    public func held(for new: Document, on s: Screen, anchor: Anchor? = nil) -> Held {
        Held(anchor: (anchor ?? self.anchor(on: s)).map { (new.newLine(of: $0.line), $0.offset) }, cursor: kept(for: new))
    }

    public struct Arrival {
        /// This row has to be so far below the top of the screen. Row 0 at the top means all the way up.
        public let row: Int, offset: Double
        /// The text stays as far to the side as it was.
        public fileprivate(set) var keepsSide = false
        /// What to point out. Words may be far to the right, so the window has to see to it that they are on screen.
        public fileprivate(set) var place: Range<Int>?, isWords = false
    }
    /// Where the text has to be scrolled, once it lies there. Nil if it stays where it is.
    public func arrival(at position: Position, height: Double, held: Held? = nil) -> Arrival? {
        switch position {
        case .top, .part: return Arrival(row: 0, offset: 0)
        case .firstChange, .lastChange:
            var row = hunks.first
            if case .lastChange = position { row = hunks.last }
            jumped = row
            return Arrival(row: row ?? 0, offset: row == nil ? 0 : height / 4)
        // The file may have been edited since the search, so the line can be gone.
        case .match(let line, let words): return (row(ofLine: line) ?? rows.indices.last).map { jump(to: $0, words: words, height: height) }
        case .restore(let line): return row(ofLine: line).map { Arrival(row: $0, offset: 0) }
        case .keep:
            if let cursor = held?.cursor { restore(cursor) }
            return held?.anchor.flatMap { a in row(ofLine: a.line).map { Arrival(row: $0, offset: a.offset, keepsSide: true) } }
        }
    }

    /// Goes to a row, and to some words on it if they are there.
    public func jump(to row: Int, words: String = "", height: Double) -> Arrival {
        let found = jump(to: row, words: words)
        return Arrival(row: row, offset: height / 4, place: found.place, isWords: found.isWords)
    }
    /// Goes to the next or the previous change. Nil if there are no more in this file.
    public func jumpToChange(_ isForward: Bool, from s: Screen) -> Arrival? {
        if rows.isEmpty { return nil }
        return nextChange(isForward, visible: rows(on: s), place: row(atLine: Int(max(0, s.top + s.height / 4)))).map { jump(to: $0, height: s.height) }
    }
}
