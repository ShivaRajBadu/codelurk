/// File contents as UTF-16 (what AppKit uses), with "\n" as the only line separator.
public struct SourceText {
    public let units: [UInt16]
    public let lineStarts: [Int]
    public var lineCount: Int { lineStarts.count }

    public init(_ string: String) {
        var string = string
        self = string.withUTF8 { Self($0)! }
    }

    /// Returns nil for binary data.
    public init?(data: Data) {
        let utf16BOM = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        if utf16BOM, let s = String(data: data, encoding: .utf16) {
            self.init(s)
            return
        }
        if data.prefix(8000).contains(0) { return nil }
        let isMark = data.starts(with: [0xEF, 0xBB, 0xBF])
        if let text = data.withUnsafeBytes({ Self(UnsafeBufferPointer(rebasing: $0.bindMemory(to: UInt8.self)[(isMark ? 3 : 0)...])) }) { self = text; return }
        // Video in a file ending in .ts: packets of 188 bytes that each start with a G.
        if data.count > 564, (0..<4).allSatisfy({ data[data.startIndex + $0 * 188] == 0x47 }) { return nil }
        var s = Self.repaired(data) ?? String(data: data, encoding: .isoLatin1) ?? ""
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

    /// Reads UTF-8. Nil if it isn't.
    private init?(_ bytes: UnsafeBufferPointer<UInt8>) {
        var starts = [0], isText = true
        let count = bytes.count, hasReturns = count > 0 && memchr(bytes.baseAddress!, 13, count) != nil
        // No character takes more units than it has bytes.
        let all = [UInt16](unsafeUninitializedCapacity: count) { out, n in
            guard let p = bytes.baseAddress, let to = out.baseAddress else { return }
            let raw = UnsafeRawPointer(p)
            var i = 0
            func next(_ k: Int) -> UInt32? { i + k < count && p[i + k] & 0xC0 == 0x80 ? UInt32(p[i + k] & 0x3F) : nil }
            while i < count {
                let end = hasReturns ? count : memchr(p + i, 10, count - i).map { UnsafeRawPointer($0) - raw } ?? count
                while i < end {
                    // Mostly plain letters, eight at once.
                    if !hasReturns { while i + 8 <= end, raw.loadUnaligned(fromByteOffset: i, as: UInt64.self) & 0x8080_8080_8080_8080 == 0 { for k in 0..<8 { to[n + k] = UInt16(p[i + k]) }; i += 8; n += 8 } }
                    if i >= end { break }
                    let b = p[i]
                    if b < 0x80 {
                        if b == 13 { if i + 1 < count, p[i + 1] == 10 { i += 1 } }
                        to[n] = b == 13 ? 10 : UInt16(b)
                        n += 1
                        i += 1
                        if b == 13 || b == 10 { starts.append(n) }
                    } else if b >= 0xC2, b < 0xE0, let c = next(1) {
                        to[n] = UInt16(b & 0x1F) << 6 | UInt16(c)
                        n += 1
                        i += 2
                    } else if b >= 0xE0, b < 0xF0, let c = next(1), let d = next(2) {
                        let v = UInt32(b & 0xF) << 12 | c << 6 | d
                        if v < 0x800 || v & 0xF800 == 0xD800 { isText = false; return }
                        to[n] = UInt16(v)
                        n += 1
                        i += 3
                    } else if b >= 0xF0, b < 0xF5, let c = next(1), let d = next(2), let e = next(3) {
                        let v = UInt32(b & 7) << 18 | c << 12 | d << 6 | e
                        if v < 0x10000 || v > 0x10FFFF { isText = false; return }
                        to[n] = UInt16(0xD7C0 + v >> 10)
                        to[n + 1] = UInt16(0xDC00 | v & 0x3FF)
                        n += 2
                        i += 4
                    } else { isText = false; return }
                }
                if !hasReturns, end < count { to[n] = 10; n += 1; i = end + 1; starts.append(n) }
            }
        }
        guard isText else { return nil }
        // A trailing newline ends the last line; it does not start another.
        if starts.count > 1, starts.last == all.count { starts.removeLast() }
        units = all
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
