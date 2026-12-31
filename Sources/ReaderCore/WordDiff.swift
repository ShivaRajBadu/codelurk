import Foundation

/// Finds which added line each removed line became, and which words differ between the two.
public enum WordDiff {
    public struct Marks {
        /// Lines that became each other, from top to bottom.
        public internal(set) var pairs: [(old: Int, new: Int)] = []
        /// The parts that differ, as places in each text, in order.
        public internal(set) var old: [Range<Int>] = [], new: [Range<Int>] = []
        public init() {}
    }

    /// Two lines belong together when at least this percentage of their text is the same.
    static let minLikeness = 40
    /// Longer lines are left plain, in UTF-16 units.
    static let maxLine = 2_000
    /// Every line is compared with every other in blocks up to this size (removed × added lines). In bigger ones, only lines at the same place are.
    static let maxBlock = 10_000
    /// How much of one file is looked at, in characters and compared words. The rest is left plain.
    static let maxWork = 20_000_000

    public static func marks(_ blocks: [LineDiff.Block], old: SourceText, new: SourceText) -> Marks {
        var out = Marks(), words = Words()
        for block in blocks where words.work < maxWork {
            let before = block.old, after = block.new
            if before.count * after.count <= maxBlock {
                let a = before.map { words.cut(old, $0) }, b = after.map { words.cut(new, $0) }
                for (i, j) in pair(a.count, b.count, { words.likeness(a[$0], b[$1]) }) { words.mark(a[i], b[j], &out) }
            } else if before.count == after.count {
                for (i, j) in zip(before, after) where words.work < maxWork {
                    let a = words.cut(old, i), b = words.cut(new, j)
                    if words.likeness(a, b) >= minLikeness { words.mark(a, b, &out) }
                }
            }
        }
        return out
    }

    /// The pairs that are most alike in total. Both sides stay in order, and the first of several equal choices wins.
    static func pair(_ n: Int, _ m: Int, _ likeness: (Int, Int) -> Int) -> [(Int, Int)] {
        // How good the best choice is from each pair of lines to the end.
        var best = [Int](repeating: 0, count: (n + 1) * (m + 1)), gain = [Int](repeating: 0, count: n * m)
        for i in (0..<n).reversed() {
            for j in (0..<m).reversed() {
                // Counts from the minimum, so one good pair beats two poor ones.
                gain[i * m + j] = likeness(i, j) - minLikeness + 1
                best[i * (m + 1) + j] = max(best[(i + 1) * (m + 1) + j], best[i * (m + 1) + j + 1], gain[i * m + j] + (gain[i * m + j] > 0 ? best[(i + 1) * (m + 1) + j + 1] : 0))
            }
        }
        var out: [(Int, Int)] = [], i = 0, j = 0
        while i < n, j < m, best[i * (m + 1) + j] > 0 {
            if gain[i * m + j] > 0, best[i * (m + 1) + j] == gain[i * m + j] + best[(i + 1) * (m + 1) + j + 1] { out.append((i, j)); i += 1; j += 1 }
            else if best[i * (m + 1) + j] == best[i * (m + 1) + j + 1] { j += 1 }
            else { i += 1 }
        }
        return out
    }

    /// A line cut into words, numbers, runs of spaces and single signs.
    struct Line {
        let number: Int
        /// Each part as a number that is the same for equal parts, and the same numbers in order of size.
        var ids: [Int32] = [], sorted: [Int32] = []
        /// Where each part starts in the text, and where the last one ends.
        var starts: [Int]
        /// How much text there is, not counting spaces. Nil for a line that is too long.
        var weight: Int? = 0
    }

    struct Words {
        private var ids: [ArraySlice<UInt16>: Int32] = [:]
        /// For each part: how much text it is, and whether it is only a space or one sign.
        private var weights: [Int] = [], isSmall: [Bool] = []
        private(set) var work = 0

        private enum Kind { case space, letter, digit, point, sign, whole }

        mutating func cut(_ text: SourceText, _ number: Int) -> Line {
            let r = text.lineRange(number)
            var line = Line(number: number, starts: [r.lowerBound])
            guard r.count <= maxLine else { line.weight = nil; return line }
            work += r.count
            let (characters, sizes) = Self.characters(text.units[r])
            var i = 0, start = r.lowerBound
            while i < characters.count {
                let first = characters[i]
                var end = start + sizes[i], isNext = true
                i += 1
                while isNext, i < characters.count {
                    switch (first, characters[i]) {
                    case (.space, .space), (.letter, .letter), (.letter, .digit), (.digit, .letter), (.digit, .digit): break
                    case (.digit, .point): isNext = i + 1 < characters.count && characters[i + 1] == .digit // 1.5 is one number.
                    default: isNext = false
                    }
                    if isNext { end += sizes[i]; i += 1 }
                }
                let part = text.units[start..<end]
                let id = ids[part] ?? Int32(ids.count)
                if Int(id) == ids.count {
                    ids[part] = id
                    weights.append(first == .space ? 0 : part.count)
                    isSmall.append(first == .space || first == .sign || first == .point)
                }
                line.ids.append(id)
                line.starts.append(end)
                line.weight! += weights[Int(id)]
                start = end
            }
            line.sorted = line.ids.sorted()
            return line
        }

        /// What kind each character is, and how many units it takes. An emoji or a letter with its accents counts as one.
        private static func characters(_ units: ArraySlice<UInt16>) -> ([Kind], sizes: [Int]) {
            if units.allSatisfy({ $0 < 128 }) {
                return (units.map { c in
                    c == 32 || c == 9 ? .space : (c | 32) &- 97 < 26 || c == 95 || c == 36 ? .letter : c &- 48 < 10 ? .digit : c == 46 ? .point : .sign
                }, [Int](repeating: 1, count: units.count))
            }
            let characters = Array(String(decoding: units, as: UTF16.self))
            return (characters.map { c in
                let first = c.unicodeScalars.first!.value
                // These are written without spaces between words, so each character is compared by itself.
                if [0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF].contains(where: { $0.contains(first) }) { return .whole }
                return c.isWhitespace ? .space : c.isLetter || first == 95 || first == 36 ? .letter : c.isNumber ? .digit : c == "." ? .point : .sign
            }, characters.map(\.utf16.count))
        }

        /// How much of the text of two lines is the same, in percent. The order of the words doesn't matter yet.
        mutating func likeness(_ a: Line, _ b: Line) -> Int {
            guard let whole = a.weight, let other = b.weight else { return 0 }
            if min(whole, other) * 200 < minLikeness * (whole + other) { return 0 }
            work += a.sorted.count + b.sorted.count
            var i = 0, j = 0, same = 0
            while i < a.sorted.count, j < b.sorted.count {
                if a.sorted[i] == b.sorted[j] { same += weights[Int(a.sorted[i])]; i += 1; j += 1 } else if a.sorted[i] < b.sorted[j] { i += 1 } else { j += 1 }
            }
            return whole + other == 0 ? 100 : 200 * same / (whole + other)
        }

        /// Adds the pair and the parts that differ, unless too little stays unmarked for that to help.
        mutating func mark(_ a: Line, _ b: Line, _ out: inout Marks) {
            guard let rows = LineDiff.edits(a.ids, b.ids, limit: 400), let whole = a.weight, let other = b.weight else { return }
            work += rows.count * 10
            var old: [Range<Int>] = [], new: [Range<Int>] = [], i = 0, j = 0, same = 0
            func add(_ part: Range<Int>, _ marks: inout [Range<Int>]) {
                if let last = marks.last, last.upperBound == part.lowerBound { marks[marks.count - 1] = last.lowerBound..<part.upperBound } else { marks.append(part) }
            }
            for (k, row) in rows.enumerated() {
                // A space or a sign between two marks is marked too, or the line would look torn.
                let isBetween = row.kind == .same && isSmall[Int(b.ids[j])] && k > 0 && k + 1 < rows.count && rows[k - 1].kind != .same && rows[k + 1].kind != .same
                if row.kind == .same, !isBetween { same += weights[Int(b.ids[j])] }
                if row.kind == .removed || isBetween { add(a.starts[i]..<a.starts[i + 1], &old) }
                if row.kind == .added || isBetween { add(b.starts[j]..<b.starts[j + 1], &new) }
                if row.kind != .added { i += 1 }
                if row.kind != .removed { j += 1 }
            }
            guard whole + other == 0 || 200 * same >= minLikeness * (whole + other) else { return }
            out.pairs.append((a.number, b.number))
            out.old += old
            out.new += new
        }
    }
}
