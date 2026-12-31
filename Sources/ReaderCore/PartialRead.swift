import Foundation

/// Accepting one change of a file while the rest stays unread. Line endings and encodings stay exactly as they are.
enum PartialRead {
    enum Result: Equatable {
        /// What was last read, with this one change in it.
        case rest(Data)
        /// That was the last change.
        case all
        case noChange
        /// The two versions can't be mixed.
        case impossible
    }

    /// - Parameters:
    ///   - line: A line of the change, starting at 0. In the old version if `isOld`, otherwise in the new one.
    static func accept(line: Int, isOld: Bool, old: Data, shown: Data, ignoringSpaces: Bool) -> Result {
        guard let a = SourceText(data: old), let b = SourceText(data: shown), let from = Raw(old, a), let to = Raw(shown, b), from.wide == to.wide || old.isEmpty else { return .impossible }
        let blocks = LineDiff.blocks(LineDiff.rows(old: a, new: b, ignoringSpaces: ignoringSpaces))
        guard let block = blocks.first(where: { (isOld ? $0.old : $0.new).contains(line) }) else { return .noChange }
        let pieces = from.lines[..<block.old.lowerBound] + to.lines[block.new] + from.lines[block.old.upperBound...]
        let end = to.lines.lazy.map(Raw.ending).first { !$0.isEmpty } ?? [10]
        var out = to.mark
        for (i, p) in pieces.enumerated() {
            out += p
            // The last line of a file may have no line ending, but it isn't the last one any more.
            if i + 1 < pieces.count, Raw.ending(p).isEmpty { out += end }
        }
        let mixed = to.data(out)
        guard let c = SourceText(data: mixed) else { return .impossible }
        if LineDiff.blocks(LineDiff.rows(old: c, new: b)).isEmpty { return .all }
        // Bytes in different encodings could turn into other letters once they are in one file.
        func lines(_ t: SourceText) -> [ArraySlice<UInt16>] { t.units.isEmpty ? [] : (0..<t.lineCount).map { t.units[t.lineRange($0)] } }
        var want = lines(a)
        want.replaceSubrange(block.old, with: lines(b)[block.new])
        return want == lines(c) ? .rest(mixed) : .impossible
    }

    /// A file as the units it is stored in: bytes, or pairs of bytes for UTF-16.
    private struct Raw {
        enum Wide { case no, small, big }
        let wide: Wide
        /// What some files start with to say how they are stored.
        let mark: [UInt16]
        /// Each with its line ending, and numbered like the lines of `SourceText`.
        private(set) var lines: [ArraySlice<UInt16>] = []

        init?(_ d: Data, _ text: SourceText) {
            let wide: Wide = d.starts(with: [0xFF, 0xFE]) ? .small : d.starts(with: [0xFE, 0xFF]) ? .big : .no
            self.wide = wide
            let bytes = [UInt8](d)
            var units: [UInt16]
            if wide == .no { units = bytes.map(UInt16.init) } else {
                if bytes.count % 2 != 0 { return nil }
                units = stride(from: 0, to: bytes.count, by: 2).map { let x = UInt16(bytes[$0]), y = UInt16(bytes[$0 + 1]); return wide == .small ? y << 8 | x : x << 8 | y }
            }
            mark = wide != .no ? [0xFEFF] : bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? [0xEF, 0xBB, 0xBF] : []
            units.removeFirst(mark.count)
            var start = 0
            for i in units.indices where units[i] == 10 || (units[i] == 13 && (i + 1 == units.count || units[i + 1] != 10)) { lines.append(units[start...i]); start = i + 1 }
            if start < units.count { lines.append(units[start...]) }
            if lines.count != (text.units.isEmpty ? 0 : text.lineCount) { return nil }
        }

        static func ending(_ line: ArraySlice<UInt16>) -> ArraySlice<UInt16> {
            if line.last == 10 { return line.suffix(line.dropLast().last == 13 ? 2 : 1) }
            return line.last == 13 ? line.suffix(1) : []
        }
        func data(_ units: [UInt16]) -> Data {
            switch wide {
            case .no: return Data(units.map { UInt8($0) })
            case .small: return Data(units.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] })
            case .big: return Data(units.flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] })
            }
        }
    }
}

extension Workspace {
    public enum PartRead { case marked, wholeFile, notPossible }

    /// Marks one change as read and leaves the others. Only the app's own copy of the file changes, never the file.
    public func markChangeRead(_ rel: String, line: Int, isOld: Bool, shown: Data, ignoringSpaces: Bool, _ done: @escaping (PartRead) -> Void) {
        replaceCopy(of: rel) { old in
            func answer(_ r: PartRead) { DispatchQueue.main.async { done(r) } }
            guard let old else { answer(.notPossible); return nil }
            switch PartialRead.accept(line: line, isOld: isOld, old: old, shown: shown, ignoringSpaces: ignoringSpaces) {
            case .rest(let data): answer(.marked); return data
            case .all: answer(.wholeFile); return nil
            case .noChange: answer(.marked); return nil
            case .impossible: answer(.notPossible); return nil
            }
        }
    }
}
