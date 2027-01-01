import Foundation
@testable import ReaderCore

/// What the engine does with texts on its own, against Foundation, which isn't there on every system. On random texts, so what
/// fails is printed.
func checkTexts() {
    /// Ordinary letters in many scripts, and whatever somebody somewhere treats in a special way.
    let pieces = ["a", "Z", "abc", "é", "e\u{301}", "É", "ñ", "ß", "ẞ", "ﬁ", "ŉ", "İ", "ı", "K", "ſ", "Å", "ǆ", "ế", "o\u{302}\u{323}", "Σ", "ς", "ώ", "ᾷ", "й", "И\u{306}", "Ё", "ї", "ನಿ", "नेपाल", "क्षि", "か\u{3099}", "が", "한", "中",
                  "العربية", "עִברית", "👩🏽‍💻", "🇳🇵", "1️⃣", "0", "9", " ", "  ", "\t", "\n", "\r\n", "\r", "\u{B}", "\u{C}", "\u{85}", "\u{A0}", "\u{1680}", "\u{2003}", "\u{200B}", "\u{200D}", "\u{2028}", "\u{202F}", "\u{3000}", "\u{FEFF}", "\0", "\u{202E}", "\u{FFFD}",
                  "%", "%20", "%C3%A9", "%zz", "%+1", "/", ".", "-", "_", "~", "#", "=", "*", "[", "]", "<", ">", "@", ":", "+", "&", "?", "\"", "\\"]
    func random(_ count: ClosedRange<Int> = 0...9, of pieces: [String]) -> String { (0..<Int.random(in: count)).map { _ in pieces.randomElement()! }.joined() }
    func units(_ s: String?) -> [UInt16]? { s.map { Array($0.utf16) } } // Two texts are equal if they only look the same.
    func agree<T, U: Equatable>(_ name: String, rounds: Int = 10_000, _ make: () -> T, _ ours: (T) -> U, _ theirs: (T) -> U) {
        for _ in 0..<rounds {
            let t = make(), a = ours(t), b = theirs(t)
            if a != b { print("    \(String(reflecting: t)) gives \(a), and Foundation says \(b)"); return check(false, name) }
        }
        check(true, name)
    }
    let all = (0...0x10FFFF as ClosedRange<UInt32>).lazy.compactMap(Unicode.Scalar.init)

    // Trimming
    let text = { random(of: pieces) }
    agree("spaces at both ends go", text, { units($0.trimmed()) }, { units($0.trimmingCharacters(in: .whitespaces)) })
    agree("and line ends, if asked", text, { units($0.trimmed(lineEnds: true)) }, { units($0.trimmingCharacters(in: .whitespacesAndNewlines)) })
    for signs in ["#= \t", "* ", "[] ", "/"] { agree("or any of “\(signs)”", text, { units($0.trimmed(signs)) }, { units($0.trimmingCharacters(in: CharacterSet(charactersIn: signs))) }) }
    check(all.allSatisfy { String($0).trimmed().isEmpty == CharacterSet.whitespaces.contains($0) && String($0).trimmed(lineEnds: true).isEmpty == CharacterSet.whitespacesAndNewlines.contains($0) }, "every character that exists is a space for both, or for none")

    // Finding
    agree("the first place of a part", { (random(of: pieces), random(1...2, of: pieces)) }, { s, part in s.find(part).map { NSRange($0, in: s) } ?? NSRange(location: NSNotFound, length: 0) }, { ($0 as NSString).range(of: $1, options: .literal) })

    // Addresses
    let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    agree("a part of a web address", text, { $0.percentEncoded }, { $0.addingPercentEncoding(withAllowedCharacters: plain)! })
    // Bytes that are no text have no answer here. Foundation puts a U+FFFD in the place of some. It also loses a U+FEFF at the start.
    let sound = pieces.filter { !["\u{FFFD}", "\u{FEFF}"].contains($0) }
    agree("and back", { random(of: sound) }, { units($0.percentDecoded) }, { s in units(s.removingPercentEncoding).flatMap { $0.contains(0xFFFD) ? nil : $0 } })
    agree("digits of bytes and characters", { UInt32.random(in: 0...(Bool.random() ? 0xFF : 0x10FFFF)) }, { $0.hex(2) + $0.hex(4) }, { String(format: "%02X%04X", $0, $0) })

    // Without capitals and accents, for finding files
    func folded(_ s: String) -> [UInt8] { Array(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).utf8) }
    // Not the newest characters and the marks that take room, because Foundation and the standard library can be of different age.
    // Behind a letter, Foundation also drops the skin tones of emoji, and the standard library some signs that only Apple's fonts have.
    let known = all.filter { c in (c.properties.age?.major ?? 99) < 16 && c.properties.generalCategory != .spacingMark && !(0x1F3FB...0x1F3FF).contains(c.value) && !(0xF870...0xF89F).contains(c.value) }
    let differ = Array(known.filter { ("a" + String($0)).plain != folded("a" + String($0)) }.map { $0.value.hex(4) })
    check(differ.isEmpty, "every character loses its capital form and its accent \(differ.count) \(differ.prefix(60))")
    agree("and so do texts", text, { $0.plain }, folded)

    // Paths. One letter alone isn't tried, because Foundation ends the program for some of them on Linux.
    let names = ["ab", "main.ts", ".env", "a b", "ä.é", "..x", "नेपाल", "x.", "👀.txt", "-", "con:", "e\u{301}.md"].filter { $0.count > 1 }
    agree("the last part of a path, and the folder", { (Bool.random() ? "/" : "") + (0...Int.random(in: 0...5)).map { _ in names.randomElement()! }.joined(separator: "/") }, { [$0.lastPart, $0.parentFolder.isEmpty && $0.hasPrefix("/") ? "/" : $0.parentFolder] }, { [($0 as NSString).lastPathComponent, ($0 as NSString).deletingLastPathComponent] })
    agree("names of generated files", { "x" + random(0...4, of: ["a", "B2", "_generated", ".generated", "Generated", ".go", ".Dart", "-", "é"]) }, { GeneratedFiles().contains($0) }, { let stem = ($0.lowercased() as NSString).deletingPathExtension; return stem.hasSuffix("_generated") || stem.hasSuffix(".generated") })

    agree("the ending of a name", { random(1...3, of: ["a", "B2", ".ts", ".TSX", ".d", "é", "-", ".é"]) }, { $0.fileEnding }, { ($0 as NSString).pathExtension.lowercased() })

    // Numbers
    let english = Locale(identifier: "en_US")
    agree("a number for people", { Int.random(in: 0...[9, 999, 9_999, 123_456_789].randomElement()!) * (Bool.random() ? 1 : -1) }, { $0.plainNumber }, { $0.formatted(.number.locale(english)) })
    let sizes = [0, 1, 999, 1000, 999_499, 999_500, 1_050_000, 999_949_999, 999_950_000, 1_005_000_000, 999_994_999_999]
    #if canImport(Darwin) // Elsewhere Foundation rounds differently, and ours has to be like the Mac's.
    agree("a size for people", { max(0, sizes.randomElement()! + Int.random(in: -2...2) * Int.random(in: 0...[1, 999, 99_999_999].randomElement()!)) }, { $0.plainSize }, {
        ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file).replacingOccurrences(of: "\u{A0}", with: " ").replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
    })
    #endif
    let some = [(0, "Zero KB"), (1, "1 byte"), (999, "999 bytes"), (1000, "1 KB"), (1_499, "1 KB"), (999_500, "1 MB"), (1_050_000, "1.1 MB"), (1_250_000, "1.3 MB"), (999_950_000, "1 GB"), (1_005_000_000, "1.01 GB"), (1_234_567_890_123, "1.23 TB")]
    check(some.allSatisfy { $0.plainSize == $1 }, "some sizes as the Mac writes them")

    // Finding in a file. What macOS does more is to find letters that only match two others, such as ß in SS. What it doesn't do is to find vowel signs alone. It also passes over characters that can't be seen, and takes one kind of space for another.
    func inFile(_ words: String, _ text: String) -> [NSRange] {
        let options: NSString.CompareOptions = words.contains { $0.isUppercase } ? [.literal] : [.literal, .caseInsensitive]
        var out: [NSRange] = [], from = 0
        while true {
            let r = (text as NSString).range(of: words, options: options, range: NSRange(location: from, length: text.utf16.count - from))
            if r.length == 0 { return out }
            out.append(r)
            from = NSMaxRange(r)
        }
    }
    let single = known.filter { $0.value < 0x10000 && ($0.properties.isAlphabetic || $0.properties.isCased) && $0.properties.generalCategory != .nonspacingMark && !(0x1C80...0x1C88).contains($0.value) }
    var forms: [UInt16: [Unicode.Scalar]] = [:]
    for c in single { forms[Sheet.small(UInt16(c.value)), default: []].append(c) }
    let missed = single.filter { c in
        let others = forms[Sheet.small(UInt16(c.value))]! + [c.properties.lowercaseMapping, c.properties.uppercaseMapping].filter { $0.utf16.count == 1 }.flatMap { Array($0.unicodeScalars) }
        // Not the newest forms, as above.
        return others.contains { o in (o.properties.age?.major ?? 99) < 16 && { let text = "x\(o)x"; return Sheet.matches(of: String(c), in: Array(text.utf16)).map { NSRange($0) } != inFile(String(c), text) }() }
    }
    check(missed.isEmpty, "every letter is found in all its forms\(missed.isEmpty ? "" : ", but not \(Array(missed.prefix(30)).map { String($0.value, radix: 16) })")")
    let letters = pieces.filter { !["ß", "ẞ", "ﬁ", "ŉ", "İ", "ᾷ", "\0"].contains($0) && $0.unicodeScalars.allSatisfy { $0.properties.generalCategory != .nonspacingMark && $0.properties.generalCategory != .spacingMark && !$0.properties.isDefaultIgnorableCodePoint && ($0 == " " || $0.properties.generalCategory != .spaceSeparator) } }
    agree("and so are words", { (random(of: letters), random(1...2, of: letters)) }, { text, words in Sheet.matches(of: words, in: Array(text.utf16)).map { NSRange($0) } }, { inFile($1, $0) })

    // Who signed a commit
    let signs: [(String, NSRegularExpression)] = [("Claude", #"<(noreply|claude)@anthropic\.com>|\bclaude\[bot\]|^claude( code)?$"#), ("Copilot", #"\bcopilot\b"#), ("Cursor", #"cursoragent|^cursor( agent)?$"#), ("Codex", #"^[^<]*\bcodex\b|<(codex|noreply)@openai\.com>"#),
                 ("Gemini", #"^[^<]*\bgemini\b|<gemini[^@>]*@google\.com>"#), ("Devin", #"devin-ai|^devin ai\b"#), ("Aider", #"\baider\b"#), ("Jules", #"google-labs-jules"#)].map { ($0, try! NSRegularExpression(pattern: $1, options: .caseInsensitive)) }
    let parts = ["Claude", "claude code", "claude[bot] ", "<noreply@anthropic.com>", "<claude@", "anthropic.com>", "Copilot", "Cursor", "cursor agent", "cursoragent", "CODEX", "<codex@openai.com>", "noreply@openai.com", "Gemini", "<gemini", "@google.com>", "Devin AI", "devin-ai", "aider", "google-labs-jules",
                 "<", ">", "@", " ", " ", " ", "-", "_", ".", "’", "x", "7", "٣", "é", "\u{301}", "नि", "K", "‿", "Ann", "\u{A0}", "👀", "[bot] "]
    agree("who signed a commit", rounds: 60_000, { (random(1...4, of: parts), random(0...5, of: parts)) }, { Agent.name(author: $0, message: "fix\n\nCo-Authored-By: " + $1 + "\n") ?? "nobody" }) { author, line in
        let people = [author, line.trimmingCharacters(in: .whitespaces)].filter { !$0.isEmpty }
        return people.lazy.compactMap { p in signs.first { $1.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)) != nil }?.0 }.first ?? "nobody"
    }
}
