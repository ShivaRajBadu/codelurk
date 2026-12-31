import Foundation

/// File contents as UTF-16 (what AppKit uses), with "\n" as the only line separator.
public struct SourceText {
    public let units: [UInt16]
    public let lineStarts: [Int]
    public var lineCount: Int { lineStarts.count }

    public init(_ string: String) { self.init(raw: Array(string.utf16)) }

    /// Returns nil for binary data.
    public init?(data: Data) {
        let utf16BOM = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        if utf16BOM, let s = String(data: data, encoding: .utf16) {
            self.init(s)
            return
        }
        if data.prefix(8000).contains(0) { return nil }
        // Video in a file ending in .ts: packets of 188 bytes that each start with a G.
        if data.count > 564, (0..<4).allSatisfy({ data[data.startIndex + $0 * 188] == 0x47 }), String(data: data, encoding: .utf8) == nil { return nil }
        var s = String(data: data, encoding: .utf8) ?? Self.repaired(data) ?? String(data: data, encoding: .isoLatin1) ?? ""
        if s.unicodeScalars.first == "\u{FEFF}" { s.unicodeScalars.removeFirst() }
        self.init(s)
    }

    /// Reads UTF-8 with a few damaged bytes, such as a log cut in the middle of a character. Nil if it looks like something else.
    private static func repaired(_ data: Data) -> String? {
        let s = String(decoding: data, as: UTF8.self)
        var good = 0, damaged = 0
        for c in s.unicodeScalars where c.value > 127 { if c == "\u{FFFD}" { damaged += 1 } else { good += 1 } }
        return good >= damaged ? s : nil
    }

    private init(raw: [UInt16]) {
        var out: [UInt16] = []
        out.reserveCapacity(raw.count)
        var starts = [0]
        var i = 0
        while i < raw.count {
            var c = raw[i]
            if c == 13 {
                if i + 1 < raw.count, raw[i + 1] == 10 { i += 1 }
                c = 10
            }
            out.append(c)
            if c == 10 { starts.append(out.count) }
            i += 1
        }
        // A trailing newline ends the last line; it does not start another.
        if starts.count > 1, starts.last == out.count { starts.removeLast() }
        units = out
        lineStarts = starts
    }

    /// Range of a line, without its newline.
    public func lineRange(_ line: Int) -> Range<Int> {
        let start = lineStarts[line]
        var end = line + 1 < lineStarts.count ? lineStarts[line + 1] : units.count
        if end > start, units[end - 1] == 10 { end -= 1 }
        return start..<end
    }
}
