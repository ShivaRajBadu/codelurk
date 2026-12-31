import Foundation

/// Rows of a CSV or TSV file. Handles quoted cells, line breaks inside quotes, and ";" or tab separators.
public struct CSVTable {
    public private(set) var rows: [[String]] = []
    public private(set) var columnCount = 0
    /// True when the file has more rows or columns than are kept.
    public private(set) var isPartial = false
    public static let maxRows = 100_000
    public static let maxColumns = 200

    public init(_ text: SourceText, isTSV: Bool = false) {
        let s = text.units
        let separator = isTSV ? 9 : Self.separator(s)
        var row: [String] = [], cell: [UInt16] = [], quoted = false, i = 0
        func endCell() {
            if row.count < Self.maxColumns { row.append(String(decoding: cell, as: UTF16.self)) } else { isPartial = true }
            cell.removeAll(keepingCapacity: true)
        }
        func endRow() {
            endCell()
            if row.count > 1 || !row[0].isEmpty { rows.append(row); columnCount = max(columnCount, row.count) }
            row = []
        }
        while i < s.count {
            let c = s[i]
            if quoted {
                if c == 34 { if i + 1 < s.count, s[i + 1] == 34 { cell.append(34); i += 1 } else { quoted = false } } else { cell.append(c) }
            } else if c == 34, cell.isEmpty { quoted = true }
            else if c == separator { endCell() }
            else if c == 10 {
                endRow()
                if rows.count >= Self.maxRows { isPartial = isPartial || i + 1 < s.count; return }
            } else { cell.append(c) }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty { endRow() }
    }

    private static func separator(_ s: [UInt16]) -> UInt16 {
        var counts: [UInt16: Int] = [44: 0, 59: 0, 9: 0], quoted = false
        for c in s.prefix(20_000) {
            if c == 34 { quoted.toggle() } else if c == 10, !quoted { break } else if !quoted, let n = counts[c] { counts[c] = n + 1 }
        }
        return [44, 59, 9].max { counts[$0]! < counts[$1]! || (counts[$0]! == counts[$1]! && $1 == 44) }!
    }
}
