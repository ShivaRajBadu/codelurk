extension Sheet {
    /// Where some words are, in order and never overlapping. Ignores case unless they have a capital letter.
    public static func matches(of words: String, in units: [UInt16], inside: Range<Int>? = nil, most: Int = Finding.most) -> [Range<Int>] {
        let matchCase = words.contains { $0.isUppercase }, wanted = matchCase ? Array(words.utf16) : words.utf16.map(small)
        guard let first = wanted.first else { return [] }
        return units.withUnsafeBufferPointer { units in
            var out: [Range<Int>] = [], i = inside?.lowerBound ?? 0
            let end = (inside?.upperBound ?? units.count) - wanted.count
            next: while i <= end, out.count < most {
                for k in wanted.indices where units[i + k] != wanted[k] && (matchCase || small(units[i + k]) != wanted[k]) { i += 1; continue next }
                out.append(i..<i + wanted.count)
                i += wanted.count
            }
            return out
        }
    }

    /// One form for all forms of a letter: the small one, if that takes no more room.
    static func small(_ c: UInt16) -> UInt16 {
        if c < 0x80 { return c &- 65 < 26 ? c | 32 : c }
        return c < 0x2000 ? letters[Int(c)] : 0x2E80...0xA4CF ~= c || 0xAC00...0xDFFF ~= c ? c : form(c)
    }
    private static let letters: [UInt16] = (0..<0x2000).map(form)
    private static func form(_ c: UInt16) -> UInt16 {
        func only(_ s: String) -> UInt16? { s.utf16.count == 1 ? s.utf16.first! : nil }
        guard c != 0x131, let s = Unicode.Scalar(c), s.properties.canonicalCombiningClass == .notReordered else { return c } // Without its dot, an i is another letter.
        // Through the capital form, because some letters have several small ones, such as the sigma at the end of words.
        let capital = only(s.properties.uppercaseMapping).flatMap(Unicode.Scalar.init) ?? s
        return only(capital.properties.lowercaseMapping) ?? c
    }
}

/// Looks for words in a sheet, and goes through the places where they are.
public final class Finding {
    public static let most = 50_000
    private let sheet: Sheet
    public private(set) var words = ""
    /// Where the search started, so typing more of a word doesn't move further down the file.
    private var origin = 0
    private var request = 0
    public init(_ sheet: Sheet) { self.sheet = sheet }

    /// Starts from the cursor. Gives the selected words, if there are some on one line.
    public func begin() -> String? {
        let s = sheet.selection, words = !s.isEmpty && s.count <= 200 ? sheet.string(s) : ""
        origin = s.lowerBound
        return words.isEmpty || words.contains(where: \.isNewline) ? nil : words
    }

    /// Looks again. Not on the window's thread, since a file can be large.
    /// - Parameter done: Gets the first place from where the search started.
    public func search(_ words: String, done: @escaping (_ first: Range<Int>?) -> Void) {
        request += 1
        self.words = words
        let id = request, units = sheet.text.units
        if words.isEmpty { sheet.matches = []; done(nil); return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = Sheet.matches(of: words, in: units)
            Answers.queue.async {
                guard let self, id == self.request else { return }
                self.sheet.matches = found
                done(found.first { $0.lowerBound >= self.origin } ?? found.first)
            }
        }
    }

    /// Goes on from the cursor, and from the other end after the last match.
    public func next(_ isForward: Bool) -> Range<Int>? {
        let here = sheet.selection, all = sheet.matches
        return isForward ? all.first { $0.lowerBound > here.lowerBound || ($0.lowerBound == here.lowerBound && here.isEmpty) } ?? all.first : all.last { $0.lowerBound < here.lowerBound } ?? all.last
    }
    public func end() {
        request += 1
        sheet.matches = []
    }

    /// Such as "2 of 7", or "7 matches" while none of them is selected.
    public var count: String {
        if words.isEmpty { return "" }
        let all = sheet.matches, total = all.count.forPeople + (all.count >= Self.most ? "+" : "")
        if all.isEmpty { return "No matches" }
        if let here = all.firstIndex(of: sheet.selection) { return "\((here + 1).forPeople) of \(total)" }
        return total + (all.count == 1 ? " match" : " matches")
    }
}
