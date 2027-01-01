// What the engine would take from Foundation for texts, but the small version of it for the other systems doesn't have.
// CoreChecks compares all of this with Foundation itself.

extension StringProtocol {
    /// Without the spaces at both ends, and if wanted without the line ends there.
    func trimmed(lineEnds: Bool = false) -> String { trimmed { $0.isSpace || lineEnds && $0.isLineEnd } }
    /// Without any of these signs at both ends.
    func trimmed(_ signs: String) -> String { trimmed(signs.unicodeScalars.contains) }
    private func trimmed(_ isLoose: (Unicode.Scalar) -> Bool) -> String {
        let all = unicodeScalars
        guard let first = all.firstIndex(where: { !isLoose($0) }), let last = all.lastIndex(where: { !isLoose($0) }) else { return "" }
        return String(self[first..<all.index(after: last)])
    }
}

private extension Unicode.Scalar {
    var isSpace: Bool {
        switch value {
        case 9, 32, 0xA0, 0x1680, 0x2000...0x200B, 0x202F, 0x205F, 0x3000: return true
        default: return false
        }
    }
    var isLineEnd: Bool { (10...13).contains(value) || [0x85, 0x2028, 0x2029].contains(value) }
}

extension UInt32 {
    /// At least so many digits, such as "0A".
    func hex(_ digits: Int) -> String {
        let s = String(self, radix: 16, uppercase: true)
        return String(repeating: "0", count: Swift.max(0, digits - s.count)) + s
    }
}

extension String {
    /// Where a part of it stands first, from some place on. It has to be stored in the same way.
    func find(_ part: String, from start: Index? = nil) -> Range<Index>? {
        var rest = self[(start ?? startIndex)...], part = part
        let place: Int? = rest.withUTF8 { all in
            part.withUTF8 { p in
                guard let start = all.baseAddress, let first = p.baseAddress else { return nil }
                return memmem(start, all.count, first, p.count).map { UnsafeRawPointer($0) - UnsafeRawPointer(start) }
            }
        }
        guard let place else { return nil }
        let at = utf8.index(rest.startIndex, offsetBy: place)
        return at..<utf8.index(at, offsetBy: part.utf8.count)
    }

    /// As it has to be written in a web address, such as "a%20b".
    var percentEncoded: String {
        var out = ""
        for b in utf8 {
            let c = Unicode.Scalar(b), isPlain = (b | 32) &- 97 < 26 || b &- 48 < 10 || "-._~".utf8.contains(b)
            if isPlain { out.unicodeScalars.append(c) } else { out += "%" + c.value.hex(2) }
        }
        return out
    }
    /// The other way around. Nil if it isn't written like that.
    var percentDecoded: String? {
        var bytes: [UInt8] = [], rest = utf8[...]
        func digit() -> Int? { rest.popFirst().flatMap { Character(Unicode.Scalar($0)).hexDigitValue } }
        while let b = rest.popFirst() {
            if b != 37 { bytes.append(b); continue }
            guard let high = digit(), let low = digit() else { return nil }
            bytes.append(UInt8(high << 4 | low))
        }
        return String(bytes: bytes, encoding: .utf8)
    }

    /// For comparing: without capitals, and without the accents on Latin, Greek and Cyrillic letters, however those are stored.
    var plain: [UInt8] {
        var out = Array(utf8), i = 0
        while i < out.count, out[i] < 128 { if out[i] &- 65 < 26 { out[i] |= 32 }; i += 1 }
        if i == out.count { return out } // Nearly all paths
        out.removeSubrange(i...)
        let usual = Self.usual
        for c in unicodeScalars[utf8.index(startIndex, offsetBy: i)...] {
            var left = c.value < usual.count ? usual[Int(c.value)] : Self.rest(of: c)
            // The marks of other scripts only go behind a letter before U+0500, whose first byte is a low one.
            if left == Self.accent || left == Self.mark && out.last(where: { $0 & 0xC0 != 0x80 }) ?? 255 < 0xD4 { continue }
            if left == Self.mark { left = Self.packed(c.utf8) }
            repeat { out.append(UInt8(truncatingIfNeeded: left)); left >>= 8 } while left != 0
        }
        return out
    }
    /// What is left of a character: the small letter without an accent, as up to four bytes of UTF-8, the first one lowest.
    private static func rest(of c: Unicode.Scalar) -> UInt32 {
        if 0x3400...0xA4CF ~= c.value || 0xAC00...0xD7A3 ~= c.value { return packed(c.utf8) } // Chinese and Korean
        if c.properties.isGraphemeExtend { return c.value < 0x510 ? accent : mark }
        let small = c.properties.changesWhenLowercased ? c.properties.lowercaseMapping.unicodeScalars.first! : c
        return bare[small] ?? packed(small.utf8)
    }
    private static let accent: UInt32 = 0x80, mark: UInt32 = 0x81 // No character starts with these bytes.
    private static func packed(_ bytes: some BidirectionalCollection<UInt8>) -> UInt32 { bytes.reversed().reduce(0) { $0 << 8 | UInt32($1) } }
    /// For everything before the Chinese characters, because looking it up takes ten times as long.
    private static let usual: [UInt32] = (0..<0x3400).map { rest(of: Unicode.Scalar($0)!) }
    /// Letters with accents, and a few others that are only another way to write a letter.
    private static let bare: [Unicode.Scalar: UInt32] = {
        var out: [Unicode.Scalar: UInt32] = [:]
        for group in letters.unicodeScalars.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
            let end = group.lastIndex(of: ":")!
            for c in group[group.index(after: end)...] { out[c] = packed(String(group[..<end]).utf8) }
        }
        return out
    }()
    private static let letters = """
        a:àáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ aʾ:ẚ b:ḃḅḇ c:çćĉċčḉ d:ďḋḍḏḑḓ e:èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ f:ḟ ff:ﬀ fi:ﬁ fl:ﬂ ffi:ﬃ ffl:ﬄ g:ĝğġģǧǵḡ h:ĥȟḣḥḧḩḫẖ
        i:ìíîïĩīĭįǐȉȋḭḯỉị j:ĵǰ k:ķǩḱḳḵ l:ĺļľḷḹḻḽ m:ḿṁṃ n:ñńņňǹṅṇṉṋ o:òóôõöōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợ p:ṕṗ r:ŕŗřȑȓṙṛṝṟ s:śŝşšſșṡṣṥṧṩẛ ss:ß st:ﬅﬆ t:ţťțṫṭṯṱẗ
        u:ùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự v:ṽṿ w:ŵẁẃẅẇẉẘ x:ẋẍ y:ýÿŷȳẏẙỳỵỷỹ z:źżžẑẓẕ ;:; <:≮ =:≠ >:≯ `:` ¨:΅῁῭΅ ´:´ ·:· æ:ǣǽ ø:ǿ ʼn:ŉ ʒ:ǯ ʹ:ʹ
        α:άἀἁἂἃἄἅἆἇὰάᾀᾁᾂᾃᾄᾅᾆᾇᾰᾱᾲᾳᾴᾶᾷ β:ϐ ε:έϵἐἑἒἓἔἕὲέ η:ήἠἡἢἣἤἥἦἧὴήᾐᾑᾒᾓᾔᾕᾖᾗῂῃῄῆῇ θ:ϑ ι:ΐίϊἰἱἲἳἴἵἶἷὶίιῐῑῒΐῖῗ κ:ϰ μ:µ ο:όὀὁὂὃὄὅὸό π:ϖ ρ:ϱῤῥ σ:ς
        υ:ΰϋύὐὑὒὓὔὕὖὗὺύῠῡῢΰῦῧ φ:ϕ ω:ώὠὡὢὣὤὥὦὧὼώᾠᾡᾢᾣᾤᾥᾦᾧῲῳῴῶῷ ϒ:ϓϔ а:ӑӓ г:ѓ е:ѐёӗ ж:ӂӝ з:ӟ и:йѝӣӥ к:ќ о:ӧ у:ўӯӱӳ ч:ӵ ы:ӹ э:ӭ і:ї ѵ:ѷ ә:ӛ ө:ӫ եւ:և մն:ﬓ մե:ﬔ մի:ﬕ
        մխ:ﬗ վն:ﬖ
        """
}
