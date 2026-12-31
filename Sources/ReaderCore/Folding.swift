import Foundation

/// A function, class or section that is collapsed to its first line. Remembered by name as well as by line, because the
/// lines above it may change.
public struct Fold: Hashable {
    public let name: String, line: Int32
    public init(name: String, line: Int32) { self.name = name; self.line = line }
}

/// What can be collapsed in a file.
public struct Folding {
    public struct Part: Equatable {
        public let fold: Fold
        /// The lines that go away. The first line stays, and so does a last line that only closes the part.
        public let lines: ClosedRange<Int32>
        /// Whether this mostly holds other parts, like a class. “Collapse All” leaves those open, so what is inside can be seen.
        public let isContainer: Bool
    }
    /// In the order of their first lines.
    public let parts: [Part]

    private static let containers: Set<String> = ["class", "struct", "enum", "interface", "protocol", "trait", "extension", "impl", "namespace", "module", "object", "actor", "record", "union", "heading", "section"]

    public init(_ symbols: [Symbol], _ text: SourceText) {
        var out: [Part] = [], open: [(part: Int, last: Int32)] = [], holds: Set<Int> = []
        for s in symbols {
            var last = s.lastLine
            if s.kind != "heading", Self.closes(text, Int(last)) { last -= 1 }
            guard last > s.line, out.last?.fold.line != s.line else { continue }
            while let o = open.last, o.last < s.line { open.removeLast() }
            for o in open { holds.insert(o.part) }
            open.append((out.count, last))
            out.append(Part(fold: Fold(name: s.name, line: s.line), lines: s.line + 1...last, isContainer: Self.containers.contains(s.kind)))
        }
        parts = out.enumerated().map { i, p in Part(fold: p.fold, lines: p.lines, isContainer: p.isContainer && holds.contains(i)) }
    }

    private static func closes(_ text: SourceText, _ line: Int) -> Bool {
        let words = text.units[text.lineRange(line)].drop { $0 == 32 || $0 == 9 }
        guard let c = words.first else { return false }
        return c == 125 || c == 41 || c == 93 || String(decoding: words.prefix(4), as: UTF16.self).lowercased().trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("end")
    }

    /// Everything “Collapse All” collapses.
    public var all: Set<Fold> { Set(parts.lazy.filter { !$0.isContainer }.map(\.fold)) }

    /// The smallest open part around a line, or the one that begins there.
    public func around(_ line: Int32, except closed: Set<Fold> = []) -> Part? {
        parts.last { $0.fold.line <= line && line <= $0.lines.upperBound + 1 && !closed.contains($0.fold) && ($0.fold.line == line || $0.lines.contains(line) || $0.lines.upperBound + 1 == line) }
    }

    /// The same parts after an edit: the one with that name closest to where it was. Parts that are gone are forgotten.
    public func find(_ folds: Set<Fold>, line: (Int32) -> Int32) -> Set<Fold> {
        if folds.isEmpty { return [] }
        let byName = Dictionary(grouping: parts, by: \.fold.name)
        return Set(folds.compactMap { f in
            let place = line(f.line)
            return byName[f.name]?.min { abs($0.fold.line - place) < abs($1.fold.line - place) }?.fold
        })
    }

    /// The rows that go away, from top to bottom and never touching each other.
    /// - Parameter kept: Lines to leave on screen all the same.
    public func rows(_ rows: [Row], _ folds: Set<Fold>, kept: Set<Int32> = []) -> [Range<Int>] {
        let closed = parts.filter { folds.contains($0.fold) }
        guard let top = closed.map(\.lines.upperBound).max() else { return [] }
        var place = [Int](repeating: -1, count: Int(top) + 3), out: [Range<Int>] = []
        for (i, r) in rows.enumerated() where r.isCurrent && Int(r.line) < place.count { place[Int(r.line)] = i }
        for p in closed {
            let first = place[Int(p.fold.line)]
            if first < 0 || first < out.last?.upperBound ?? 0 { continue } // Cut off, or inside one that is collapsed.
            // Up to the line after, so removed lines at the end go along.
            let after = place[Int(p.lines.upperBound) + 1], last = place[Int(p.lines.upperBound)]
            var start = first + 1
            let end = after > 0 ? after : last >= 0 ? last + 1 : rows.count
            for i in start..<max(start, end) where rows[i].isCurrent && kept.contains(rows[i].line) {
                if i > start { out.append(start..<i) }
                start = i + 1
            }
            if end > start { out.append(start..<end) }
        }
        return out
    }
}
