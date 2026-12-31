/// How deep brackets are inside each other, so that pairs can have the same colour.
public enum Brackets {
    /// 1 for a bracket that opens, −1 for one that closes, 0 for anything else.
    @inline(__always) public static func step(_ c: UInt16) -> Int {
        switch c {
        case 40, 91, 123: return 1
        case 41, 93, 125: return -1
        default: return 0
        }
    }
    /// Brackets in these are only text.
    public static func isText(_ kind: TokenKind) -> Bool { kind == .string || kind == .comment }

    /// How many brackets are open where each line starts.
    public static func depths(_ text: SourceText, _ tokens: [Token]) -> [Int16] {
        var out = [Int16](repeating: 0, count: text.lineCount)
        let starts = text.lineStarts
        text.units.withUnsafeBufferPointer { units in
            var depth = 0, line = 0, i = 0
            func read(to end: Int) {
                while i < end {
                    while line < starts.count, starts[line] <= i { out[line] = Int16(min(depth, 30_000)); line += 1 }
                    let next = line < starts.count ? min(end, starts[line]) : end
                    while i < next { depth = max(0, depth + step(units[i])); i += 1 }
                }
            }
            for t in tokens where isText(t.kind) && Int(t.start) >= i {
                read(to: min(Int(t.start), units.count))
                i = min(Int(t.start + t.length), units.count)
                while line < starts.count, starts[line] <= i { out[line] = Int16(min(depth, 30_000)); line += 1 }
            }
            read(to: units.count)
        }
        return out
    }
}

/// How the lines of a file are indented.
public struct Indentation: Equatable {
    public let usesTabs: Bool
    /// The columns of one step.
    public let width: Int
    public static let tab = LineWrap.tab / LineWrap.unit

    /// The columns before the first word. Nil for a line without any.
    public static func columns(_ units: ArraySlice<UInt16>) -> Int? {
        var n = 0
        for c in units {
            if c == 32 { n += 1 } else if c == 9 { n = (n / tab + 1) * tab } else { return c == 10 ? nil : n }
        }
        return nil
    }

    /// The step that is seen most often in the first lines. Nil if nothing is indented.
    public init?(_ text: SourceText) {
        var steps = [Int](repeating: 0, count: 9), tabs = 0, spaces = 0, last = 0
        for line in 0..<min(text.lineCount, 3000) {
            let r = text.lineRange(line)
            guard let n = Self.columns(text.units[r]) else { continue }
            if n > 0 { if text.units[r.lowerBound] == 9 { tabs += 1 } else { spaces += 1 } }
            if n - last > 1, n - last <= 8 { steps[n - last] += 1 }
            last = n
        }
        if tabs + spaces == 0 { return nil }
        usesTabs = tabs > spaces
        let most = steps.max()!
        width = usesTabs || most == 0 ? Self.tab : steps.firstIndex(of: most)!
    }
}
