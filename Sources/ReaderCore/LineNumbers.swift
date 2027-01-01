/// Gives equal lines the same number. Much faster than a dictionary of texts.
struct LineNumbers {
    private typealias First = (start: UnsafePointer<UInt16>, count: Int, hash: UInt64)
    private let ignoresSpaces: Bool
    private var firsts: [First] = [], slots: [Int32]
    /// How many different lines there are.
    var count: Int { firsts.count }

    init(room: Int, ignoresSpaces: Bool) {
        self.ignoresSpaces = ignoresSpaces
        slots = [Int32](repeating: -1, count: 1 << (Int.bitWidth - (2 * room + 1).leadingZeroBitCount))
    }

    /// The text has to stay where it is as long as this is used.
    mutating func number(_ start: UnsafePointer<UInt16>, _ count: Int) -> Int32 {
        let hash = hash(start, count)
        var i = Int(truncatingIfNeeded: hash) & (slots.count - 1)
        while slots[i] >= 0 {
            let f = firsts[Int(slots[i])]
            if f.hash == hash, isSame(f.start, f.count, start, count) { return slots[i] }
            i = (i + 1) & (slots.count - 1)
        }
        slots[i] = Int32(firsts.count)
        firsts.append((start, count, hash))
        return slots[i]
    }

    func isSame(_ a: UnsafePointer<UInt16>, _ n: Int, _ b: UnsafePointer<UInt16>, _ m: Int) -> Bool {
        if n == m, memcmp(a, b, 2 * n) == 0 { return true }
        if !ignoresSpaces { return false }
        var i = 0, j = 0
        while true {
            while i < n, a[i] == 32 || a[i] == 9 { i += 1 }
            while j < m, b[j] == 32 || b[j] == 9 { j += 1 }
            if i == n || j == m { return i == n && j == m }
            if a[i] != b[j] { return false }
            i += 1
            j += 1
        }
    }

    /// Different each time the app runs, so that nobody can prepare a file whose lines all land in the same place.
    private static let seed = UInt64.random(in: 1 ... .max)
    private func hash(_ p: UnsafePointer<UInt16>, _ count: Int) -> UInt64 {
        var h = Self.seed, i = 0
        func mix(_ word: UInt64) { let r = (h ^ word).multipliedFullWidth(by: 0x9E37_79B9_7F4A_7C15); h = r.high ^ r.low }
        if !ignoresSpaces {
            let raw = UnsafeRawPointer(p)
            while i + 4 <= count { mix(raw.loadUnaligned(fromByteOffset: 2 * i, as: UInt64.self)); i += 4 }
        }
        var rest: UInt64 = 1
        while i < count {
            if !ignoresSpaces || p[i] != 32 && p[i] != 9 { if rest >> 48 != 0 { mix(rest); rest = 1 }; rest = rest << 16 | UInt64(p[i]) }
            i += 1
        }
        mix(rest)
        return h
    }
}
