import Foundation
@testable import ReaderCore

/// Reading a file, comparing it, and the sheet it lies on. The quick ways are compared with slow and obvious ones on random texts.
func checkReading() {
    checkDecoding()
    checkComparing()
    checkDocuments()
    checkLines()
    checkCursor()
    checkFinding()
}

private func random(_ count: ClosedRange<Int>, of pieces: [String]) -> String { (0..<Int.random(in: count)).map { _ in pieces.randomElement()! }.joined() }

private func checkDecoding() {
    /// How it was done at first: by way of a text, one unit after the other.
    func slow(_ data: Data) -> (units: [UInt16], starts: [Int])? {
        let isWide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        var s = ""
        if isWide, let t = String(data: data, encoding: .utf16) { s = t } else {
            if data.prefix(8000).contains(0) { return nil }
            func repaired() -> String? {
                let s = String(decoding: data, as: UTF8.self), high = s.unicodeScalars.filter { $0.value > 127 }, damaged = high.filter { $0 == "\u{FFFD}" }.count
                return high.count - damaged >= damaged ? s : nil
            }
            s = String(validatingUTF8: data.map { CChar(bitPattern: $0) } + [0]) ?? repaired() ?? String(data: data, encoding: .isoLatin1)!
            if s.unicodeScalars.first == "\u{FEFF}" { s.unicodeScalars.removeFirst() }
        }
        var units: [UInt16] = [], last: UInt16 = 0
        for c in s.utf16 { if c != 10 || last != 13 { units.append(c == 13 ? 10 : c) }; last = c }
        var starts = [0] + units.indices.filter { units[$0] == 10 }.map { $0 + 1 }
        if starts.count > 1, starts.last == units.count { starts.removeLast() }
        return (units, starts)
    }
    let pieces = ["a", "let x = 1", "        ", "0123456789abcdef", "é", "ß", "न", "中文", "👩🏽‍💻", "\u{7FF}", "\u{800}", "\u{FFFF}", "\u{10000}", "\u{10FFFF}", "\u{D7FF}", "\u{E000}", "\u{FEFF}", "\u{FFFD}", "\t", "\n", "\n", "\n", "\n\n", "\r\n", "\r", "\n\r"]
    // Halves of characters, forms that are too long, and halves of pairs, which aren't UTF-8.
    let broken: [[UInt8]] = [[0x80], [0xC3], [0xC0, 0xAF], [0xC1, 0xBF], [0xE0, 0x80, 0xAF], [0xE2, 0x82], [0xED, 0xA0, 0x80], [0xF0, 0x80, 0x80, 0xAF], [0xF0, 0x9F, 0x98], [0xF4, 0x90, 0x80, 0x80], [0xF5, 0x80, 0x80, 0x80], [0xFF], [0xFE]]
    var wrong: Data?
    func test(_ d: Data) {
        let a = SourceText(data: d), b = slow(d)
        if a?.units != b?.units || a?.lineStarts != b?.starts { wrong = d }
    }
    let plain = pieces.filter { !$0.utf8.contains(13) }
    for n in 0..<8_000 where wrong == nil {
        var d = Data(random(0...12, of: n % 2 == 0 ? plain : pieces).utf8)
        if n % 5 == 0 { d.insert(contentsOf: broken.randomElement()!, at: Int.random(in: 0...d.count)) }
        if n % 50 == 1 { d = Data([0xFF, 0xFE]) + random(0...5, of: pieces).utf16.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] } }
        test(d)
        test(Data([1, 2, 3]) + d.dropFirst(0)) // Bytes that don't begin at the start of their storage
    }
    for p in pieces + [""] { test(Data(p.utf8)); test(Data((p + p).utf8)) }
    check(wrong == nil, "texts are read as they would be one letter at a time" + (wrong.map { " " + $0.map { UInt32($0).hex(2) }.joined(separator: " ") } ?? ""))
}

private func checkComparing() {
    /// How it was done at first: a number for each line, and then everything is compared.
    func slow(_ a: SourceText, _ b: SourceText, _ ignoringSpaces: Bool) -> [Row] {
        var ids: [[UInt16]: Int32] = [:]
        func numbers(_ t: SourceText) -> [Int32] {
            t.units.isEmpty ? [] : (0..<t.lineCount).map { i in
                let key = Array(t.units[t.lineRange(i)]).filter { !ignoringSpaces || $0 != 32 && $0 != 9 }
                if ids[key] == nil { ids[key] = Int32(ids.count) }
                return ids[key]!
            }
        }
        let x = numbers(a), y = numbers(b)
        var rows: [Row] = []
        LineDiff.compare(x[...], y[...], ids: ids.count, &rows)
        return rows
    }
    var wrong: (String, String)?, changes = 0
    func test(_ a: String, _ b: String, _ ignoringSpaces: Bool) {
        let x = SourceText(a), y = SourceText(b), rows = LineDiff.rows(old: x, new: y, ignoringSpaces: ignoringSpaces)
        changes += rows.filter(\.isChange).count
        if rows != slow(x, y, ignoringSpaces) { wrong = (a, b) }
    }
    let pieces = ["a\n", "b\n", "a b\n", "a  b\n", " ab\n", "\tab\n", "ab\n", "\n", " \n", "}\n", "a", "abcd", "abcde\n", "é\n", "    return\n"]
    for n in 0..<8_000 where wrong == nil {
        let head = random(0...4, of: pieces), tail = random(0...4, of: pieces)
        test(head + random(0...5, of: pieces) + tail, head + random(0...5, of: pieces) + tail, n % 2 == 0)
    }
    check(wrong == nil && changes > 1000, "small changes are found as they would be by looking at every line\(wrong.map { " \(String(reflecting: $0))" } ?? "")")
    // Long enough for the quick ways, with changes at the edges of what is looked at in one go, and with more of them than are followed up
    let long = (0..<3000).map { "line \($0 % 700) of a text\n" }
    for n in 0..<60 where wrong == nil {
        var new = long
        for _ in 0..<(n % 6 == 0 ? 1500 : Int.random(in: 0...3)) {
            let i = Int.random(in: 0..<new.count)
            switch Int.random(in: 0...2) { case 0: new[i] = "\(i) " + new[i]; case 1: new.insert("new \(i)\n", at: i); default: new.remove(at: i) }
        }
        let old = Array(long[(n % 7)...].dropLast(n % 5)).joined()
        test(n % 9 == 0 ? String(old.dropLast()) : old, new.joined(), n % 2 == 0)
    }
    check(wrong == nil, "and so are many changes in long texts")
}

private func checkDocuments() {
    let fm = FileManager.default, dir = fm.temporaryDirectory.path + "/codelurk-reading-\(getpid())"
    try! fm.createDirectory(atPath: dir + "/folder", withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: dir) }
    func request(_ file: String, _ text: String? = nil, before: String? = nil) -> DocumentRequest {
        if let text { put(dir + "/" + file, text) }
        var r = DocumentRequest(root: dir, rel: file)
        if let before { r.earlier = .content(Data(before.utf8)); r.change = Change(kind: .modified, date: Date()) }
        return r
    }
    func shown(_ t: CodeText) -> [String] { String(decoding: t.units, as: UTF16.self).components(separatedBy: "\n") }

    // What can't be shown says why
    try! Data([1, 0, 2]).write(to: URL(fileURLWithPath: dir + "/binary"))
    check(Document.load(request("binary")).message?.contains("binary") == true && Document.load(request("none")).message?.contains("can’t be found") == true, "a binary file and a missing one are explained")
    mkfifo(dir + "/pipe", 0o600)
    check([request("pipe"), request("folder")].allSatisfy { Document.load($0).message == "This isn’t a regular file, so it can’t be shown." }, "a pipe isn’t read, and neither is a folder")
    _ = fm.createFile(atPath: dir + "/large", contents: nil); truncate(dir + "/large", 20_000_001)
    check(Document.load(request("large")).message == "This file is too large to show (20 MB).", "a file that is too large is only named")
    put(dir + "/locked", "a"); chmod(dir + "/locked", 0)
    check(getuid() == 0 || Document.load(request("locked")).message == "You don’t have permission to read this file.", "a file that nobody may read is explained")

    // Changes
    let new = "struct S {\n    let a = 1\n    let c = 3\n}\n", old = "struct S {\n    let a = 2\n}\n"
    var r = request("s.swift", new, before: old), d = Document.load(r)
    check(shown(d.text) == ["struct S {", "    let a = 2", "    let a = 1", "    let c = 3", "}"] && d.rows.map(\.kind) == [.same, .removed, .added, .added, .same] && (d.added, d.removed) == (2, 1), "a change shows both versions")
    check(d.text.words.map { String(decoding: d.text.units[$0], as: UTF16.self) } == ["2", "1"] && d.marks.map(\.rows) == [1..<2, 2..<4] && d.marks.map(\.kind) == [.removed, .added], "the word that changed is marked, and where the changes are")
    check(d.text.tokens.allSatisfy { k in d.rows.indices.contains { Int(d.text.starts[$0]) <= k.start && Int(k.start + k.length) <= ($0 + 1 < d.rows.count ? Int(d.text.starts[$0 + 1]) - 1 : d.text.units.count) } } && d.languageName == "Swift" && d.lineEnding == "LF", "colours stay inside their lines")
    r.sideBySide = true; d = Document.load(r)
    check(shown(d.oldText) == ["struct S {", "    let a = 2", "", "}"] && shown(d.text) == ["struct S {", "    let a = 1", "    let c = 3", "}"] && d.oldRows.map(\.kind) == [.same, .removed, .filler, .same], "side by side, both are level")
    var gone = DocumentRequest(root: dir, rel: "gone.swift"); gone.change = Change(kind: .deleted, date: Date()); gone.earlier = .content(Data(old.utf8)); d = Document.load(gone)
    check(shown(d.text) == ["struct S {", "    let a = 2", "}"] && d.removed == 3 && !d.text.tokens.isEmpty, "a deleted file shows what it was")

    // Hidden lines
    let long = (0..<60).map { "line \($0)" }
    r = request("long.txt", (long[..<30] + ["new"] + long[30...]).joined(separator: "\n") + "\n", before: long.joined(separator: "\n") + "\n"); r.onlyChanges = true; d = Document.load(r)
    check(shown(d.text) == ["⋯  27 unchanged lines", "line 27", "line 28", "line 29", "new", "line 30", "line 31", "line 32", "⋯  27 unchanged lines"] && d.gaps == [0...26, 34...60], "only what changed is shown, and how much isn’t \(shown(d.text))")
    r.parts = [10...11]; d = Document.load(r); check(d.gaps == [0...9, 12...26, 34...60], "lines can be asked back")
    for (lines, title) in [(1, "⋯  1 line"), (3, "⋯  3 lines")] {
        r = request("fold.swift", "func a() {\n" + String(repeating: "    b()\n", count: lines) + "}\nlet c = 1\n"); d = Document.load(r)
        r.folds = Set(d.folding!.parts.map(\.fold)); d = Document.load(r)
        check(shown(d.text) == ["func a() {", title, "}", "let c = 1"] && d.rows.map(\.kind) == [.same, .gap, .same, .same], "a function with \(lines) \(lines == 1 ? "line" : "lines") inside can be collapsed \(shown(d.text))")
    }

    // After an edit
    r = request("long.txt", (["first"] + long[..<20] + long[25...]).joined(separator: "\n")); r.shown = Data(long.joined(separator: "\n").utf8); d = Document.load(r)
    check(d.newLine(of: 0) == 1 && d.newLine(of: 19) == 20 && d.newLine(of: 22) == 21 && d.newLine(of: 59) == 55, "it is known where each line has gone")

    // Large files
    d = Document.load(request("wide.txt", String(repeating: "x", count: 20_010) + "\nx" + String(repeating: "😀", count: 10_001)))
    check(shown(d.text)[0].hasSuffix("x  … 10 more characters") && shown(d.text)[1] == "x" + String(repeating: "😀", count: 9_999) + "  … 4 more characters", "very long lines are cut, but no character is")
    for count in [1_000, 60_000, 490_000] {
        let lines = (0..<count).map { "\($0 * 7919 % 1_000_003)\n" }
        var now = lines
        now[count / 2] = "changed\n"; now.insert("new\n", at: count / 3); now.remove(at: count * 3 / 4)
        d = Document.load(request("numbers", now.joined(), before: lines.joined()))
        check(d.rows.count == count + 2 && (d.added, d.removed) == (2, 2) && d.marks.count == 4 && d.text.units.count == lines.joined().utf16.count + "new\n".utf16.count + "changed\n".utf16.count - 1, "a file of \(count.forPeople) lines shows its changes")
    }
    d = Document.load(request("numbers", String(repeating: "a\n", count: 500_002)))
    check(d.rows.count == 500_001 && d.isCut && shown(d.text).last == "… 2 more lines aren’t shown", "what is beyond the limit is counted")
}

private func sheet(_ text: String, prose: Bool = false, _ kinds: [Row.Kind]? = nil) -> Sheet {
    let t = SourceText(text), s = Sheet()
    var d = Document()
    var units = t.units
    if units.last == 10 { units.removeLast() }
    d.rows = t.lineStarts.indices.map { Row(kind: kinds?[$0] ?? .same, line: Int32($0)) }
    d.text = CodeText(units: units, tokens: [], starts: t.lineStarts.map(Int32.init))
    d.isProse = prose
    s.show(d)
    return s
}

private func checkLines() {
    let pieces = ["word ", "a", "longer, ", "(x)", "\t", " ", "中文", "👩🏽‍💻", "é", "verylongnamewithoutspaces", "\n", "\n", "- "]
    var wrong = ""
    for n in 0..<400 where wrong.isEmpty {
        let text = random(0...60, of: pieces), s = sheet(text, prose: n % 2 == 0), all = s.text.units
        for width in [nil, 20 * LineWrap.unit, 33 * LineWrap.unit] {
            s.layOut(width)
            var line = 0
            for row in s.rows.indices {
                let r = s.characters(ofRow: row), pieces = s.pieces(ofRow: row)
                if s.line(ofRow: row) != line || s.lineCount(ofRow: row) != pieces.count || (width == nil && pieces.count != 1) { wrong = "lines of row \(row)" }
                if pieces.first!.start != r.lowerBound || pieces.last!.end != r.upperBound || zip(pieces, pieces.dropFirst()).contains(where: { $0.end != $1.start }) { wrong = "pieces of row \(row)" }
                if let width, pieces.contains(where: { p in LineWrap.width(of: s.text.shown[p.start..<p.end].reversed().drop { $0 == 32 || $0 == 9 }.reversed()[...]) + p.indent > width + LineWrap.tab }) { wrong = "a line that is too wide in row \(row)" }
                for l in line..<line + pieces.count where s.row(atLine: l) != row { wrong = "row at line \(l)" }
                for i in r.lowerBound...r.upperBound where s.row(at: i) != row { wrong = "row at character \(i)" }
                line += pieces.count
            }
            if s.lineCount != line || s.line(ofRow: s.rows.count) != line || s.row(atLine: line + 5) != s.rows.count - 1 { wrong = "the end" }
        }
        if !wrong.isEmpty { wrong += " in \(String(reflecting: text)), \(all.count)" }
    }
    check(wrong.isEmpty, "every row has its lines, every line its row, and nothing is lost in between \(wrong)")

    // Two versions beside each other
    let a = sheet("short\n" + String(repeating: "word ", count: 30) + "\nend"), b = sheet(String(repeating: "word ", count: 20) + "\nshort\nend")
    a.partner = b; b.partner = a
    a.layOut(80); b.layOut(80)
    check(b.movesPartner && !a.isLevel, "rows of both versions wait for each other"); a.followPartner()
    check(a.isLevel && (0..<3).allSatisfy { a.lineCount(ofRow: $0) == max(a.pieces(ofRow: $0).count, b.pieces(ofRow: $0).count) } && a.lineCount > 10, "and are level then, with room for both")

    // Lines that show how code is indented
    var d = Document()
    d.rows = (0..<5).map { Row(kind: $0 == 2 ? .filler : .same, line: Int32($0)) }
    let code = SourceText("a\n  b\n\n\n    c")
    d.text = CodeText(units: code.units, tokens: [], starts: code.lineStarts.map(Int32.init))
    d.indentation = Indentation(code)
    let s = Sheet(); s.show(d)
    check(s.guides == 2 && (0..<5).map(s.guideColumns) == [[], [0], [], [0], [0, 2]], "empty rows continue the lines around them \((0..<5).map(s.guideColumns))")
}
private extension Sheet { var isLevel: Bool { partner.map { p in (0...rows.count).allSatisfy { line(ofRow: $0) == p.line(ofRow: $0) } } ?? true } }

private func checkCursor() {
    let s = sheet("let some_name = 42 // é👩🏽‍💻x\n\n  second(line)\n")
    func at(_ part: String) -> Int { let all = Array(s.text.units), p = Array(part.utf16); return all.indices.first { all[$0...].starts(with: p) }! }
    func chosen() -> String { s.string(s.selection) }
    var moved = 0
    s.onMove = { moved += 1 }
    check(s.name(at: at("some") + 3) == "some_name" && s.name(at: at(" = 42")) == "some_name" && s.name(at: at("42") + 1) == nil && s.name(at: at("//")) == nil, "a name is found around a place and just behind it, but a number is none")
    s.press(at: at("some") + 2, by: .word); check(chosen() == "some_name" && s.showsCursorLine, "a double click takes the whole name")
    s.drag(to: at("42")); check(chosen() == "some_name = 42", "dragging on adds whole words")
    s.drag(to: 1); check(chosen() == "let some_name" && s.head == 0, "and so does dragging back")
    s.press(at: at("second"), by: .row); check(chosen() == "  second(line)", "a triple click takes the row"); s.drag(to: 0); check(s.selection == 0..<s.text.units.count, "and then whole rows")
    s.press(at: 4, by: .character); s.press(at: 8, by: .character, extends: true); check(chosen() == "some", "with Shift, the selection reaches from the cursor to the click")
    s.press(at: 0, by: .character, extends: true); check(chosen() == "let ", "also to the other side")
    func go(_ step: Sheet.Step, _ isForward: Bool = true, extends: Bool = false) { let to = s.place(step, isForward: isForward, extends: extends); s.select(from: extends ? s.anchor : to, to: to) }
    s.select(4..<8); go(.character); check(s.selection == 8..<8, "an arrow lets go of the selection on its side"); s.select(4..<8); go(.character, false); check(s.selection == 4..<4, "on either side")
    s.select(at("é")..<at("é")); go(.character); go(.character); check(s.head == at("x"), "an emoji made of several parts is one step"); go(.character, false); check(s.head == at("👩"), "and one step back")
    s.select(0..<0); go(.word); check(s.head == 3, "to the end of a word"); go(.word); check(s.head == at(" = 42"), "and of the next"); go(.word, false); check(s.head == 4, "and back to where it starts")
    go(.rowEdge); check(s.head == at("x") + 1, "to the end of a line"); go(.character); check(s.head == at("x") + 2, "and over it"); go(.rowEdge, false, extends: true); check(s.selection.isEmpty, "an empty line has one place")
    go(.text, extends: true); check(s.selection.upperBound == s.text.units.count && s.row(at: s.head) == 2, "to the end of the text"); go(.character); go(.character); check(s.head == s.text.units.count, "and no further")
    check(moved > 20, "every move is told")
    for (_, t) in [("nothing", sheet("")), ("one line end", sheet("\n"))] {
        for step in [Sheet.Step.character, .word, .rowEdge, .text] { for f in [true, false] { let to = t.place(step, isForward: f, extends: false); t.select(from: to, to: to) } }
        t.press(at: 0, by: .word); t.drag(to: 0); t.press(at: 0, by: .row)
        check(t.selection == 0..<0 && t.name(at: 0) == nil && t.nextHidden() == nil && t.noteOnHidden(at: 0) == nil, "an empty file can be clicked")
    }

    // Hidden characters
    let h = sheet("a\u{200B}b\n\u{202E}c")
    check(h.noteOnHidden(at: 1) == "Hidden: zero-width space" && h.noteOnHidden(at: 2) == "Hidden: zero-width space" && h.noteOnHidden(at: 0) == nil, "what can’t be seen is named")
    var seen: [Range<Int>] = []; for _ in 0..<3 { let next = h.nextHidden()!; h.select(next); seen.append(next) }
    check(seen == [1..<2, 4..<5, 1..<2], "and gone through from one to the next")

    // Staying with the same words while the file changes, against looking them up
    var wrong = ""
    for _ in 0..<2_000 where wrong.isEmpty {
        let old = (0..<Int.random(in: 1...20)).map { "line \($0) with words" }
        var new = old
        for _ in 0..<Int.random(in: 0...4) where !new.isEmpty { if Bool.random() { new.remove(at: Int.random(in: 0..<new.count)) } else { new.insert("new", at: Int.random(in: 0...new.count)) } }
        let s = sheet(old.joined(separator: "\n")), row = Int.random(in: 0..<old.count), from = s.characters(ofRow: row).lowerBound + 5
        s.select(from..<from + 4)
        let words = s.string(s.selection)
        var d = Document(), t = SourceText(new.joined(separator: "\n"))
        if new.isEmpty { t = SourceText("") }
        d.rows = t.lineStarts.indices.map { Row(kind: .same, line: Int32($0)) }
        d.text = CodeText(units: t.units, tokens: [], starts: t.lineStarts.map(Int32.init))
        var next: Int32 = 0
        for r in LineDiff.rows(old: SourceText(old.joined(separator: "\n")), new: t) { if r.kind != .added { d.moved.append(next) }; if r.kind != .removed { next += 1 } }
        let kept = s.kept(for: d)
        s.show(d)
        if let kept { s.restore(kept) }
        if new.contains(old[row]), s.string(s.selection) != words { wrong = "\(words) became \(s.string(s.selection)) in \(new)" }
    }
    check(wrong.isEmpty, "the selection stays on its words while lines come and go around it \(wrong)")

    // Changes and lines for comments
    let c = sheet("one\ntwo\nold\nthree\nnew\nfour\n", [.same, .same, .removed, .same, .added, .same])
    var d = c.document
    d.rows = [Row(kind: .same, line: 0), Row(kind: .same, line: 1), Row(kind: .removed, line: 2), Row(kind: .same, line: 2), Row(kind: .added, line: 3), Row(kind: .same, line: 4)]
    c.show(d)
    func lines(_ a: String, _ b: String, visible: Range<Int> = 0..<6) -> String {
        let all = c.string(0..<c.text.units.count), from = all.find(a)!.lowerBound, to = all.find(b)!.upperBound
        c.select(all.utf16.distance(from: all.startIndex, to: from)..<all.utf16.distance(from: all.startIndex, to: to))
        return c.selectedLines(visible: visible).map { "\($0.first)-\($0.last) \($0.removed ? "removed " : "")\($0.code.split(separator: "\n").joined(separator: "|"))" } ?? "none"
    }
    check(lines("two", "three") == "2-3 two|three" && lines("old", "old") == "2-2 removed old" && lines("new\n", "new\n") == "4-4 new", "lines for a comment are numbered as in the file, and removed ones are told apart")
    c.select(c.characters(ofRow: 2)); check(c.changeAtCursor == Row(kind: .removed, line: 2), "the change at the cursor"); c.select(0..<0); check(c.changeAtCursor == nil, "and none beside it")
    let fresh = Sheet(); fresh.show(d); check(fresh.selectedLines(visible: 3..<6)?.first == 3 && fresh.selectedLines(visible: 2..<6)?.first == 3, "without a cursor, it is the first line on screen")
}

private func checkFinding() {
    let units = Array("Straße, STRASSE, straße; Ελλάς ΕΛΛΆΣ, नेपाल नि, éÉe\u{301} aaaa".utf16)
    func found(_ s: String) -> [String] { Sheet.matches(of: s, in: units).map { String(decoding: units[$0], as: UTF16.self) } }
    check(found("straße") == ["Straße", "straße"] && found("Straße") == ["Straße"] && found("ελλάς") == ["Ελλάς", "ΕΛΛΆΣ"] && found("é") == ["é", "É"] && found("aa") == ["aa", "aa"] && found("न") == ["न", "न"] && found("") == [], "words are found in any case, unless they have a capital letter")
    check(Sheet.matches(of: "aa", in: units, inside: 0..<units.count - 1, most: 9).count == 1 && Sheet.matches(of: "aa", in: units, most: 1).count == 1 && Sheet.matches(of: "longer than all of it", in: Array("a".utf16)).isEmpty, "inside a part, and not more than asked for")

    let s = sheet((1...300).map { "line \($0) Needle needle" }.joined(separator: "\n")), f = Finding(s)
    func look(_ words: String) -> Range<Int>? { var first: Range<Int>?, isDone = false; f.search(words) { first = $0; isDone = true }; until { isDone }; return first }
    s.select(s.characters(ofRow: 10).prefix(4)); check(f.begin() == "line", "finding starts from the selected words")
    if let first = look("needle") { s.select(first) }
    check(s.matches.count == 600 && f.count == "21 of 600" && s.row(at: s.head) == 10, "and from where they are (\(f.count))")
    if let next = f.next(true) { s.select(next) }; check(f.count == "22 of 600", "on to the next"); for _ in 0..<22 { if let p = f.next(false) { s.select(p) } }; check(f.count == "600 of 600", "around the start to the last one (\(f.count))")
    _ = look("nothing like it"); check(f.count == "No matches" && f.next(true) == nil, "nothing found"); _ = look("300 Needle"); s.select(0..<0); check(f.count == "1 match", "one match"); _ = look(""); check(f.count == "" && s.matches.isEmpty, "nothing to look for")
    var late = 0; f.search("line") { _ in late += 1 }; f.search("needle") { _ in late += 10 }; until { late > 0 }; settle(0.05); check(late == 10 && s.matches.count == 600, "only the last search answers"); f.search("line") { _ in late += 1 }; f.end(); settle(0.05); check(late == 10 && s.matches.isEmpty, "and none after the end")
}

/// An edit must not take much longer than colouring the file, in any build.
func checkReadingSpeed() {
    let fm = FileManager.default, dir = fm.temporaryDirectory.path + "/codelurk-speed-\(getpid())"
    try! fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: dir) }
    var lines: [String] = []
    while lines.count < 20_000 { let i = lines.count; lines += ["/// Adds \(i), and says so.", "func step\(i)(_ value: Int, name: String = \"n\") -> Int {", "    let next = value * \(i) + [1, 2].count // a remark", "    if next > 9 { print(\"more \\(name)\") }", "    return next", "}", ""] }
    let before = lines.joined(separator: "\n")
    lines[lines.count / 2] += " // edited"; let shown = lines.joined(separator: "\n"); lines[lines.count / 3] += " // again"
    let now = lines.joined(separator: "\n")
    put(dir + "/a.swift", now)
    var r = DocumentRequest(root: dir, rel: "a.swift")
    (r.change, r.earlier, r.shown) = (Change(kind: .modified, date: Date()), .content(Data(before.utf8)), Data(shown.utf8))
    let text = SourceText(now), language = Language.forFile("a.swift")!
    func best(_ body: () -> Void) -> Double { (0..<4).map { _ in let t = awake; body(); return awake - t }.min()! }
    var rows = 0
    let colours = best { _ = Highlighter.tokens(text, language) }, all = best { rows = Document.load(r).rows.count }
    check(rows == text.lineCount + 2 && all < colours * 6, "an edit in \(text.lineCount.forPeople) coloured lines takes \(Int(all * 1000)) ms, \((all / colours * 10).rounded() / 10) times as long as the colours")
}
