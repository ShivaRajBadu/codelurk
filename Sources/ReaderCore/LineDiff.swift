import Foundation

public struct Row: Equatable {
    /// `filler` is an empty row that keeps two sides level. `gap` stands for unchanged lines that aren't shown.
    public enum Kind: UInt8 { case same, added, removed, filler, gap }
    public let kind: Kind
    /// 0-based line in the new text, or in the old text for removed rows.
    public let line: Int32
    /// Whether this row is a line of the current file.
    public var isCurrent: Bool { kind == .same || kind == .added }
    /// Whether this row belongs to a change. Beside the other version, an empty row does too.
    public var isChange: Bool { kind != .same && kind != .gap }
    public init(kind: Kind, line: Int32) { self.kind = kind; self.line = line }
}

public enum LineDiff {
    /// Past this many edits, a part is cut into smaller ones, or shown as one replaced block. Bounds time and memory.
    static let maxEdits = 1000

    /// - Parameter ignoringSpaces: Lines that differ only in spaces and tabs count as the same.
    public static func rows(old: SourceText, new: SourceText, ignoringSpaces: Bool = false) -> [Row] {
        var ids: [ArraySlice<UInt16>: Int32] = [:]
        func intern(_ t: SourceText) -> [Int32] {
            if t.units.isEmpty { return [] }
            return (0..<t.lineCount).map { i in
                var key = t.units[t.lineRange(i)]
                if ignoringSpaces, key.contains(where: { $0 == 32 || $0 == 9 }) { key = ArraySlice(key.filter { $0 != 32 && $0 != 9 }) }
                if let id = ids[key] { return id }
                let id = Int32(ids.count)
                ids[key] = id
                return id
            }
        }
        let a = intern(old), b = intern(new)
        var rows: [Row] = []
        rows.reserveCapacity(b.count + 16)
        compare(a[...], b[...], ids: ids.count, &rows)
        return rows
    }

    /// Adds the rows for one part of both texts. If the parts differ too much and `ids` says how many different lines there are, they are cut first.
    private static func compare(_ a: ArraySlice<Int32>, _ b: ArraySlice<Int32>, ids: Int?, _ rows: inout [Row]) {
        let most = min(a.count, b.count)
        var head = 0, tail = 0
        while head < most, a[a.startIndex + head] == b[b.startIndex + head] { head += 1 }
        while tail < most - head, a[a.endIndex - 1 - tail] == b[b.endIndex - 1 - tail] { tail += 1 }
        for i in b.indices.prefix(head) { rows.append(Row(kind: .same, line: Int32(i))) }
        middle(a.dropFirst(head).dropLast(tail), b.dropFirst(head).dropLast(tail), ids: ids, &rows)
        for i in b.indices.suffix(tail) { rows.append(Row(kind: .same, line: Int32(i))) }
    }

    private static func middle(_ a: ArraySlice<Int32>, _ b: ArraySlice<Int32>, ids: Int?, _ rows: inout [Row]) {
        if let found = edits(Array(a), Array(b), limit: maxEdits) {
            for r in found { rows.append(Row(kind: r.kind, line: r.line + Int32(r.kind == .removed ? a.startIndex : b.startIndex))) }
            return
        }
        var a = a, b = b
        let cuts = ids.map { anchors(a, b, ids: $0) } ?? []
        for (i, j) in cuts {
            compare(a[..<i], b[..<j], ids: nil, &rows)
            rows.append(Row(kind: .same, line: Int32(j)))
            a = a[(i + 1)...]
            b = b[(j + 1)...]
        }
        if !cuts.isEmpty { compare(a, b, ids: nil, &rows); return }
        for i in a.indices { rows.append(Row(kind: .removed, line: Int32(i))) }
        for i in b.indices { rows.append(Row(kind: .added, line: Int32(i))) }
    }

    /// Lines that occur once in each part and come in the same order. These are safe places to cut.
    private static func anchors(_ a: ArraySlice<Int32>, _ b: ArraySlice<Int32>, ids: Int) -> [(old: Int, new: Int)] {
        /// Where each line is: -1 for nowhere, -2 for several places.
        func places(_ part: ArraySlice<Int32>) -> [Int] {
            var at = [Int](repeating: -1, count: ids)
            for i in part.indices { let line = Int(part[i]); at[line] = at[line] == -1 ? i : -2 }
            return at
        }
        let inOld = places(a), inNew = places(b)
        // The longest series that goes down in both parts. `ends` holds the best last pair for each length so far.
        var pairs: [(old: Int, new: Int)] = [], before: [Int] = [], ends: [Int] = []
        for j in b.indices where inNew[Int(b[j])] >= 0 && inOld[Int(b[j])] >= 0 {
            let i = inOld[Int(b[j])]
            var low = 0, high = ends.count
            while low < high { let mid = (low + high) / 2; if pairs[ends[mid]].old < i { low = mid + 1 } else { high = mid } }
            before.append(low > 0 ? ends[low - 1] : -1)
            if low == ends.count { ends.append(pairs.count) } else { ends[low] = pairs.count }
            pairs.append((i, j))
        }
        var series: [(old: Int, new: Int)] = [], k = ends.last ?? -1
        while k >= 0 { series.append(pairs[k]); k = before[k] }
        return series.reversed()
    }

    /// How many lines count as the same although they differ, because of ignored spaces.
    public static func differences(_ rows: [Row], old: SourceText, new: SourceText) -> Int {
        var line = 0, count = 0
        for r in rows where r.kind != .added {
            if r.kind == .same, old.units[old.lineRange(line)] != new.units[new.lineRange(Int(r.line))] { count += 1 }
            line += 1
        }
        return count
    }

    /// Leaves out unchanged lines far from any change.
    /// - Parameters:
    ///   - shown: Lines of the new version to keep all the same.
    ///   - kept: More of them, one by one.
    /// - Returns: Rows to replace by one row each, from top to bottom.
    public static func gaps(_ rows: [Row], around: Int = 3, shown: [ClosedRange<Int32>] = [], kept: Set<Int32> = []) -> [Range<Int>] {
        var keep = [Bool](repeating: false, count: rows.count)
        for i in rows.indices {
            if rows[i].kind != .same { for k in max(0, i - around)...min(rows.count - 1, i + around) { keep[k] = true } }
            else if kept.contains(rows[i].line) || shown.contains(where: { $0.contains(rows[i].line) }) { keep[i] = true }
        }
        var out: [Range<Int>] = [], i = 0
        while i < rows.count {
            if keep[i] { i += 1; continue }
            var end = i
            while end < rows.count, !keep[end] { end += 1 }
            if end - i > 3 { out.append(i..<end) } // A row that says so would hardly save space.
            i = end
        }
        return out
    }

    /// Lines next to each other that were removed, added or replaced. Each range says where they are, or would be, in that version.
    public struct Block: Equatable {
        public let old: Range<Int>, new: Range<Int>
        public init(old: Range<Int>, new: Range<Int>) { self.old = old; self.new = new }
    }

    /// The blocks of changes in inline rows, from top to bottom.
    public static func blocks(_ rows: [Row]) -> [Block] {
        var out: [Block] = [], old = 0, new = 0, i = 0
        while i < rows.count {
            if rows[i].kind == .same { old += 1; new += 1; i += 1; continue }
            let first = (old, new)
            while i < rows.count, rows[i].kind != .same { if rows[i].kind == .removed { old += 1 } else { new += 1 }; i += 1 }
            out.append(Block(old: first.0..<old, new: first.1..<new))
        }
        return out
    }

    /// Splits inline rows into two columns of equal length. Rows on the left are numbered in the old text.
    /// Pairs, from `WordDiff`, are lines that became each other and so sit beside each other.
    public static func sideBySide(_ rows: [Row], pairs: [(old: Int, new: Int)] = []) -> (old: [Row], new: [Row]) {
        var left: [Row] = [], right: [Row] = [], i = 0, oldLine: Int32 = 0, pair = 0
        left.reserveCapacity(rows.count)
        right.reserveCapacity(rows.count)
        func place(_ removed: ArraySlice<Row>, _ added: ArraySlice<Row>) {
            for k in 0..<max(removed.count, added.count) {
                left.append(k < removed.count ? removed[removed.startIndex + k] : Row(kind: .filler, line: 0))
                right.append(k < added.count ? added[added.startIndex + k] : Row(kind: .filler, line: 0))
            }
        }
        while i < rows.count {
            if rows[i].kind == .same {
                left.append(Row(kind: .same, line: oldLine))
                right.append(rows[i])
                oldLine += 1
                i += 1
                continue
            }
            var removed: [Row] = [], added: [Row] = []
            while i < rows.count, rows[i].kind != .same { if rows[i].kind == .removed { removed.append(rows[i]) } else { added.append(rows[i]) }; i += 1 }
            oldLine += Int32(removed.count)
            var r = 0, a = 0
            while pair < pairs.count, pairs[pair].old < Int(oldLine), let firstRemoved = removed.first, let firstAdded = added.first {
                let nextR = pairs[pair].old - Int(firstRemoved.line), nextA = pairs[pair].new - Int(firstAdded.line)
                guard nextR < removed.count, nextA < added.count else { break } // The rest of a very long file was left out.
                place(removed[r..<nextR], added[a..<nextA])
                place(removed[nextR...nextR], added[nextA...nextA])
                r = nextR + 1
                a = nextA + 1
                pair += 1
            }
            place(removed[r...], added[a...])
        }
        return (left, right)
    }

    /// Where some lines of the new text were in the old one. Lines that weren't there are left out.
    static func oldLines(_ lines: ClosedRange<Int>, _ rows: [Row]) -> [Int] {
        var out: [Int] = [], old = 0
        for row in rows {
            if row.kind == .same, lines.contains(Int(row.line)) { out.append(old) }
            if row.kind != .added { old += 1 }
        }
        return out
    }

    /// The fewest removals and additions that turn one list into the other. Nil if there are more than the limit.
    static func edits(_ a: [Int32], _ b: [Int32], limit: Int) -> [Row]? {
        let n = a.count, m = b.count
        func removed(_ i: Int) -> Row { Row(kind: .removed, line: Int32(i)) }
        func added(_ i: Int) -> Row { Row(kind: .added, line: Int32(i)) }
        if n == 0 || m == 0 { return (0..<n).map(removed) + (0..<m).map(added) }

        // Myers' greedy diff, keeping only the live part of each step for backtracking.
        let limit = min(n + m, limit)
        let mid = limit + 1
        var v = [Int32](repeating: 0, count: 2 * limit + 3)
        var trace: [[Int32]] = []
        var found = false
        search: for d in 0...limit {
            trace.append(Array(v[(mid - d - 1)...(mid + d + 1)]))
            for k in stride(from: -d, through: d, by: 2) {
                var x = k == -d || (k != d && v[mid + k - 1] < v[mid + k + 1]) ? Int(v[mid + k + 1]) : Int(v[mid + k - 1]) + 1
                var y = x - k
                while x < n, y < m, x >= 0, y >= 0, a[x] == b[y] { x += 1; y += 1 }
                v[mid + k] = Int32(x)
                if x >= n, y >= m { found = true; break search }
            }
        }
        guard found else { return nil }

        var reversed: [Row] = []
        var x = n, y = m
        for d in stride(from: trace.count - 1, through: 0, by: -1) {
            let step = trace[d], c = d + 1, k = x - y
            let prevK = k == -d || (k != d && step[c + k - 1] < step[c + k + 1]) ? k + 1 : k - 1
            let prevX = d == 0 ? 0 : Int(step[c + prevK])
            let prevY = d == 0 ? 0 : prevX - prevK
            while x > prevX, y > prevY { x -= 1; y -= 1; reversed.append(Row(kind: .same, line: Int32(y))) }
            if d == 0 { break }
            if x == prevX { y -= 1; reversed.append(added(y)) } else { x -= 1; reversed.append(removed(x)) }
        }
        return reversed.reversed()
    }
}
