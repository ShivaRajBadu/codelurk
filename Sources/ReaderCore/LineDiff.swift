import Foundation

public struct Row: Equatable {
    /// `filler` is an empty row that keeps two sides level.
    public enum Kind: UInt8 { case same, added, removed, filler }
    public let kind: Kind
    /// 0-based line in the new text, or in the old text for removed rows.
    public let line: Int32
    /// Whether this row is a line of the current file.
    public var isCurrent: Bool { kind == .same || kind == .added }
    public init(kind: Kind, line: Int32) { self.kind = kind; self.line = line }
}

public enum LineDiff {
    /// Past this many edits, show the changed region as one replaced block. Bounds time and memory.
    static let maxEdits = 1000

    public static func rows(old: SourceText, new: SourceText) -> [Row] {
        var ids: [ArraySlice<UInt16>: Int32] = [:]
        func intern(_ t: SourceText) -> [Int32] {
            if t.units.isEmpty { return [] }
            return (0..<t.lineCount).map { i in
                let key = t.units[t.lineRange(i)]
                if let id = ids[key] { return id }
                let id = Int32(ids.count)
                ids[key] = id
                return id
            }
        }
        let a = intern(old), b = intern(new)
        var head = 0
        while head < a.count, head < b.count, a[head] == b[head] { head += 1 }
        var tail = 0
        while tail < a.count - head, tail < b.count - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }

        var rows: [Row] = []
        rows.reserveCapacity(b.count + 16)
        for i in 0..<head { rows.append(Row(kind: .same, line: Int32(i))) }
        rows += middle(Array(a[head..<(a.count - tail)]), Array(b[head..<(b.count - tail)]), offset: head)
        for i in (b.count - tail)..<b.count { rows.append(Row(kind: .same, line: Int32(i))) }
        return rows
    }

    /// Splits inline rows into two columns of equal length. Rows on the left are numbered in the old text.
    public static func sideBySide(_ rows: [Row]) -> (old: [Row], new: [Row]) {
        var left: [Row] = [], right: [Row] = [], i = 0, oldLine: Int32 = 0
        left.reserveCapacity(rows.count)
        right.reserveCapacity(rows.count)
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
            for k in 0..<max(removed.count, added.count) {
                left.append(k < removed.count ? removed[k] : Row(kind: .filler, line: 0))
                right.append(k < added.count ? added[k] : Row(kind: .filler, line: 0))
            }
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

    private static func middle(_ a: [Int32], _ b: [Int32], offset: Int) -> [Row] {
        let n = a.count, m = b.count
        func removed(_ i: Int) -> Row { Row(kind: .removed, line: Int32(i + offset)) }
        func added(_ i: Int) -> Row { Row(kind: .added, line: Int32(i + offset)) }
        let replaced = { (0..<n).map(removed) + (0..<m).map(added) }
        if n == 0 || m == 0 { return replaced() }

        // Myers' greedy diff, keeping only the live part of each step for backtracking.
        let limit = min(n + m, maxEdits)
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
        guard found else { return replaced() }

        var reversed: [Row] = []
        var x = n, y = m
        for d in stride(from: trace.count - 1, through: 0, by: -1) {
            let step = trace[d], c = d + 1, k = x - y
            let prevK = k == -d || (k != d && step[c + k - 1] < step[c + k + 1]) ? k + 1 : k - 1
            let prevX = d == 0 ? 0 : Int(step[c + prevK])
            let prevY = d == 0 ? 0 : prevX - prevK
            while x > prevX, y > prevY { x -= 1; y -= 1; reversed.append(Row(kind: .same, line: Int32(y + offset))) }
            if d == 0 { break }
            if x == prevX { y -= 1; reversed.append(added(y)) } else { x -= 1; reversed.append(removed(x)) }
        }
        return reversed.reversed()
    }
}
