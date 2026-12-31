import Foundation
@testable import ReaderCore

/// Marking changes as read one at a time, and files that nobody reads.
func checkPartialRead() {
    func utf16(_ s: String, big: Bool = false) -> Data { Data([big ? 0xFE : 0xFF, big ? 0xFF : 0xFE] + s.utf16.flatMap { big ? [UInt8($0 >> 8), UInt8($0 & 255)] : [UInt8($0 & 255), UInt8($0 >> 8)] }) }
    func blocks(_ a: Data, _ b: Data, _ spaces: Bool = false) -> [LineDiff.Block] { LineDiff.blocks(LineDiff.rows(old: SourceText(data: a)!, new: SourceText(data: b)!, ignoringSpaces: spaces)) }
    /// Marks every change, in a random order. Returns what went wrong.
    func markAll(_ old: Data, _ new: Data, spaces: Bool = false) -> String? {
        var copy = old
        while true {
            let left = blocks(copy, new, spaces)
            guard let b = left.randomElement() else { return spaces || copy == new ? nil : "nothing is left, but the bytes differ" }
            let isOld = !b.old.isEmpty && (b.new.isEmpty || Bool.random())
            switch PartialRead.accept(line: (isOld ? b.old : b.new).randomElement()!, isOld: isOld, old: copy, shown: new, ignoringSpaces: spaces) {
            case .all: return nil
            case .rest(let d):
                let now = blocks(d, new, spaces)
                // Among repeated lines the rest may be grouped in another way, but there must be less of it.
                func size(_ b: [LineDiff.Block]) -> Int { b.reduce(0) { $0 + $1.old.count + $1.new.count } }
                if size(now) >= size(left) { return "\(left) became \(now)" }
                copy = d
                if spaces, now.isEmpty { return nil }
            case let r: return "\(r)"
            }
        }
    }
    var wrong: [String] = []
    for i in 0..<3000 {
        let ends = [["\n"], ["\r\n"], ["\n", "\r\n", "\r"]].randomElement()!
        func file(_ from: [String]?) -> [String] {
            var l = from ?? (0..<Int.random(in: 0...12)).map { _ in "l\(Int.random(in: 0...6)) नेपाल" }
            if from != nil { for _ in 0..<Int.random(in: 1...4) { let at = Int.random(in: 0...l.count); switch Int.random(in: 0...2) { case 0: l.insert("new \(Int.random(in: 0...3)) 👩‍👩‍👧", at: at); case 1: if at < l.count { l.remove(at: at) }; default: if at < l.count { l[at] = "  " + l[at] } } } }
            return l
        }
        let a = file(nil), b = file(a)
        func text(_ l: [String]) -> String { l.enumerated().map { $1 + ($0 + 1 == l.count && Bool.random() ? "" : ends.randomElement()!) }.joined() }
        func data(_ s: String) -> Data { switch i % 4 { case 0: return utf16(s); case 1: return utf16(s, big: true); case 2: return Data([0xEF, 0xBB, 0xBF] + Array(s.utf8)); default: return Data(s.utf8) } }
        let old = data(text(a)), new = data(text(b))
        if let w = markAll(old, new, spaces: i % 5 == 0), blocks(old, new).count > 0 { wrong.append("\(w): \(a) → \(b)") }
    }
    check(wrong.isEmpty, "3,000 random files can be marked change by change (\(wrong.count) \(wrong.first ?? ""))")
    let old = Data("a\nb\nc".utf8), new = Data("A\nb\nc\nd\n".utf8)
    check(PartialRead.accept(line: 3, isOld: false, old: old, shown: new, ignoringSpaces: false) == .rest(Data("a\nb\nc\nd\n".utf8)), "a line without an ending gets one when something follows it")
    check(PartialRead.accept(line: 1, isOld: false, old: old, shown: new, ignoringSpaces: false) == .noChange, "a line that hasn’t changed")
    check(PartialRead.accept(line: 0, isOld: false, old: utf16("a\nb"), shown: Data("A\nb".utf8), ignoringSpaces: false) == .impossible, "two encodings are never mixed")
    check(PartialRead.accept(line: 0, isOld: false, old: Data("a\n  b\n".utf8), shown: Data("A\nb\n".utf8), ignoringSpaces: true) == .rest(Data("A\n  b\n".utf8)), "a hidden change of spaces stays unread")

    let files = GeneratedFiles(attributes: "# x\n*.gen.ts linguist-generated\napi/** linguist-generated=true -diff\napi/hand.ts -linguist-generated\n/top.txt linguist-generated\n**/out/*.js linguist-generated\nyarn.lock linguist-generated=false\n")
    for (path, want) in [("package-lock.json", true), ("web/Cargo.lock", true), ("a.min.js", true), ("a/b.pb.go", true), ("x_generated.go", true), ("src/a.gen.ts", true), ("api/v1/x.ts", true), ("api/hand.ts", false), ("top.txt", true), ("a/top.txt", false),
                         ("out/a.js", true), ("x/out/a.js", true), ("yarn.lock", false), ("lock.ts", false), ("package.json", false), ("admin.js", false), ("map.ts", false)] { if files.contains(path) != want { check(false, "\(path) is \(want ? "" : "not ")generated") } }
    check(GeneratedFiles().contains("go.sum") && !GeneratedFiles().contains("go.mod"), "files that nobody reads are known")
}
