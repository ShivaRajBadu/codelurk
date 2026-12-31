import Foundation

public struct FuzzyIndex {
    private struct Entry { let path: String; let lower: [UInt8]; let nameStart: Int }
    private let entries: [Entry]

    public init(_ paths: [String]) {
        entries = paths.map { p in
            let lower = Self.plain(p)
            return Entry(path: p, lower: lower, nameStart: (lower.lastIndex(of: 47) ?? -1) + 1)
        }
    }

    /// Without capitals and accents, however those are stored.
    private static func plain(_ s: String) -> [UInt8] {
        let ascii = s.utf8.allSatisfy { $0 < 128 }
        return Array((ascii ? s.lowercased() : s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)).utf8)
    }

    public func search(_ query: String, limit: Int = 50) -> [String] { indices(query, limit: limit).map { entries[$0].path } }

    /// Positions in the original list, best match first.
    public func indices(_ query: String, limit: Int = 50) -> [Int] {
        let q = Self.plain(query).filter { $0 != 32 }
        if q.isEmpty { return Array(entries.indices.prefix(limit)) }
        var hits: [(Int, Int)] = []
        for (i, e) in entries.enumerated() {
            // Prefer a match inside the file name; otherwise match the whole path.
            if let s = Self.score(q, e.lower, from: e.nameStart) { hits.append((s + 100 - e.lower.count / 8, i)) }
            else if let s = Self.score(q, e.lower, from: 0) { hits.append((s - e.lower.count / 8, i)) }
        }
        hits.sort { $0.0 != $1.0 ? $0.0 > $1.0 : entries[$0.1].path < entries[$1.1].path }
        return hits.prefix(limit).map(\.1)
    }

    private static func score(_ q: [UInt8], _ t: [UInt8], from: Int) -> Int? {
        var qi = 0, score = 0, last = -2
        var i = from
        while i < t.count, qi < q.count {
            if t[i] == q[qi] {
                if i == last + 1 { score += 8 }
                if i == from { score += 10 }
                else if [47, 95, 45, 46].contains(t[i - 1]) { score += 6 }
                last = i
                qi += 1
            }
            i += 1
        }
        return qi == q.count ? score : nil
    }
}
