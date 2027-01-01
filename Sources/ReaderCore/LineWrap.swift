/// Decides where a long line continues on the next one.
///
/// Widths are estimates in quarters of a character, because signs outside the code font come from other fonts. They are
/// a little generous, so a wrapped line may end early but doesn't run out of the window.
public enum LineWrap {
    public static let unit = 4
    public static let tab = 4 * unit

    static func width(_ c: UInt16) -> Int {
        if c < 0x300 { return unit }
        switch c {
        case 0x300...0x36F, 0x200B...0x200F, 0x20D0...0x20FF, 0xFE00...0xFE0F, 0xDC00...0xDFFF: return 0 // Added to the sign before
        case 0xD800...0xDBFF: return 10 // The first half of an emoji, mostly
        case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F, 0xFF00...0xFF60, 0xFFE0...0xFFE6: return 7
        case 0x900...0xDFF: return isIndicMark(c) ? 2 : 5
        default: return 5
        }
    }
    /// Vowel signs and the like have the same places in each of these scripts.
    private static func isIndicMark(_ c: UInt16) -> Bool { let i = c & 0x7F; return i < 4 || (i >= 0x3C && i != 0x3D && i < 0x58) || i == 0x62 || i == 0x63 }

    /// The width of a whole line.
    public static func width(of units: ArraySlice<UInt16>) -> Int {
        var x = 0
        for c in units { x += c == 9 ? tab - x % tab : c < 0x300 ? unit : width(c) }
        return x
    }

    /// How far continued lines are moved in: as far as the line itself, and a bit more in code. In text, a list item continues
    /// below its own words.
    public static func indent(of units: ArraySlice<UInt16>, isProse: Bool, limit: Int) -> Int {
        var x = 0, i = units.startIndex
        while i < units.endIndex, units[i] == 32 || units[i] == 9 { x += units[i] == 9 ? tab - x % tab : unit; i += 1 }
        if isProse {
            var k = i
            while k < units.endIndex, k - i < 4, units[k] &- 48 < 10 { k += 1 }
            let isMark = k > i ? k < units.endIndex && (units[k] == 46 || units[k] == 41) : k < units.endIndex && [42, 43, 45, 62].contains(units[k])
            if isMark, k + 1 < units.endIndex, units[k + 1] == 32 { x += (k + 2 - i) * unit }
        } else { x += 2 * unit }
        return min(x, limit / 2 / unit * unit)
    }

    /// Where each further line starts, as places in `units`. Prefers to break behind a space, then behind a sign such as a
    /// comma, and cuts a word only if there is no other way.
    public static func breaks(_ units: ArraySlice<UInt16>, limit: Int, indent: Int) -> [Int] {
        var out: [Int] = [], start = units.startIndex, i = start, x = 0
        // The last good places to break.
        var space = (at: start, x: 0), sign = start
        while i < units.endIndex {
            let c = units[i], w = c == 9 ? tab - x % tab : width(c)
            if x + w > limit, c != 32, c != 9, i > start { // Spaces may hang over the edge, where nobody sees them.
                let best = space.x * 5 >= limit * 3 || space.at > sign ? space.at : sign
                start = whole(units, from: start, cut: best > start ? best : i)
                out.append(start)
                (i, x) = (start, indent) // What moved down is measured again, since tabs change their width.
                space = (start, 0)
                sign = start
                continue
            }
            x += w
            i += 1
            if c == 32 || c == 9 { space = (i, x) } else if w == 7 || (c < 128 && isSign[Int(c)]) { sign = i }
        }
        return out
    }
    /// Moves a cut to the front of the character it would split. Flags, families and letters with marks are made of several parts.
    private static func whole(_ units: ArraySlice<UInt16>, from start: Int, cut: Int) -> Int {
        if units[cut] < 0x300, units[cut - 1] < 0x300 { return cut }
        let from = max(start, cut - 2_000), near = String(decoding: units[from..<min(units.endIndex, cut + 50)], as: UTF16.self)
        let inside = near.utf16.index(near.startIndex, offsetBy: cut - from)
        let front = from + near.utf16.distance(from: near.startIndex, to: near.index(before: near.index(after: inside)))
        return front > start ? front : cut
    }
    private static let isSign: [Bool] = (0..<128).map { ",;:)]}>|/\\-?&=+".utf16.contains($0) }
}
