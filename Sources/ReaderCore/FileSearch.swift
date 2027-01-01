public struct SearchMatch: Equatable {
    public let path: String
    /// 0-based, counted the same way the viewer counts lines.
    public let line: Int32
    public let preview: String
    /// Where the match sits in `preview`.
    public let highlight: Range<Int>
}

/// Finds plain text in many files. Ignores case unless the query contains a capital letter.
/// Reports the first match on each line.
public final class FileSearch {
    public static let maxMatches = 5_000
    static let maxFileSize = 20_000_000

    private let lock = Lock()
    private var cancelled = false
    public init() {}
    public func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    private var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    /// Finds text. With `wholeWord`, "id" does not match "width", and case always matters.
    public func start(root: String, files: [String], query: String, wholeWord: Bool = false, update: @escaping (_ matches: [SearchMatch], _ done: Bool) -> Void) {
        let needle = Array(query.utf8)
        let matchCase = wholeWord || query.contains { $0.isUppercase }
        run(files: needle.isEmpty ? [] : files, update: update) { Self.matches(root: root, path: $0, needle: needle, matchCase: matchCase, wholeWord: wholeWord) }
    }

    /// Finds where a name is declared.
    public func definitions(root: String, files: [String], name: String, update: @escaping (_ matches: [SearchMatch], _ done: Bool) -> Void) {
        let needle = Array(name.utf8)
        run(files: needle.isEmpty ? [] : files, update: update) { path in
            let file = path.lastPart
            var data: Data?
            Self.withContents(root: root, path: path, atLeast: needle.count) { text, count in
                if memmem(text, count, needle, needle.count) != nil { data = Data(bytes: text, count: count) }
            }
            guard let data, let source = SourceText(data: data), source.units.count <= 1_500_000, let language = Language.forFile(file, text: source) else { return [] }
            // Tables and resources can have the name of what they belong to in front: "public.users".
            return Symbol.list(source, language).filter { $0.isDefinition && ($0.name == name || $0.name.hasSuffix("." + name)) }.map { s in
                let line = String(decoding: source.units[source.lineRange(Int(s.line))].prefix(200), as: UTF16.self).trimmed()
                let place = line.find(name).map { line.utf16.distance(from: line.startIndex, to: $0.lowerBound)..<line.utf16.distance(from: line.startIndex, to: $0.upperBound) }
                return SearchMatch(path: path, line: s.line, preview: line, highlight: place ?? 0..<0)
            }
        }
    }

    /// Calls `update` with all matches so far, in file order. Never called after `cancel()`.
    private func run(files: [String], update: @escaping ([SearchMatch], Bool) -> Void, scan: @escaping (String) -> [SearchMatch]) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            func send(_ m: [SearchMatch], _ done: Bool) { Answers.queue.async { if !self.isCancelled { update(m, done) } } }
            var all: [SearchMatch] = []
            var lastSent = Date(), sentCount = 0
            var next = 0
            // Blocks of files run in parallel, but results are joined in order so the list never reshuffles.
            while next < files.count, all.count < Self.maxMatches {
                if isCancelled { return }
                let block = Array(files[next..<min(next + 256, files.count)])
                next += block.count
                var found = [[SearchMatch]](repeating: [], count: block.count)
                found.withUnsafeMutableBufferPointer { out in
                    let base = UncheckedPointer(out.baseAddress!)
                    DispatchQueue.concurrentPerform(iterations: block.count) { i in
                        if !self.isCancelled { base.pointer[i] = scan(block[i]) }
                    }
                }
                for f in found { all += f }
                if all.count > sentCount, Date().timeIntervalSince(lastSent) > 0.1 {
                    send(Array(all.prefix(Self.maxMatches)), false)
                    lastSent = Date()
                    sentCount = all.count
                }
            }
            send(Array(all.prefix(Self.maxMatches)), true)
        }
    }

    /// Each iteration writes only its own slot.
    private struct UncheckedPointer: @unchecked Sendable {
        let pointer: UnsafeMutablePointer<[SearchMatch]>
        init(_ p: UnsafeMutablePointer<[SearchMatch]>) { pointer = p }
    }

    /// Calls `body` with the bytes of a regular text file, and does nothing for anything else.
    private static func withContents(root: String, path: String, atLeast minimum: Int, _ body: (UnsafeMutablePointer<UInt8>, Int) -> Void) {
        // Links are skipped, so nothing is reported twice. Non-blocking, so a pipe can't hang the search.
        let fd = open(root + "/" + path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size >= max(1, minimum), st.st_size <= maxFileSize else { return }
        let size = Int(st.st_size)
        let text = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { text.deallocate() }
        var count = 0
        while count < size {
            let n = read(fd, text + count, size - count)
            if n <= 0 { break }
            count += n
        }
        if count >= minimum, memchr(text, 0, min(count, 8000)) == nil { body(text, count) }
    }

    static func matches(root: String, path: String, needle: [UInt8], matchCase: Bool, wholeWord: Bool) -> [SearchMatch] {
        var out: [SearchMatch] = []
        withContents(root: root, path: path, atLeast: needle.count) { out = matches(path, $0, $1, needle, matchCase, wholeWord) }
        return out
    }

    /// The small form of every letter that takes two bytes, which covers accented Latin, Greek and Cyrillic. The length never changes.
    private static let small: [UInt16] = (0..<0x800).map { v in
        guard v >= 0x80, let c = UnicodeScalar(v) else { return UInt16(v) }
        let l = c.properties.lowercaseMapping.unicodeScalars
        return l.count == 1 && (0x80..<0x800).contains(l.first!.value) ? UInt16(l.first!.value) : UInt16(v)
    }
    private static func lowerAccented(_ t: UnsafeMutablePointer<UInt8>, _ count: Int) {
        small.withUnsafeBufferPointer { small in
            var i = 0
            while i + 1 < count {
                guard t[i] & 0xE0 == 0xC0, t[i + 1] & 0xC0 == 0x80 else { i += 1; continue }
                let v = small[Int(t[i] & 0x1F) << 6 | Int(t[i + 1] & 0x3F)]
                t[i] = 0xC0 | UInt8(v >> 6)
                t[i + 1] = 0x80 | UInt8(v & 0x3F)
                i += 2
            }
        }
    }

    private static func isWord(_ c: UInt8) -> Bool { (c | 32) &- 97 < 26 || c &- 48 < 10 || c == 95 || c == 36 || c > 127 }

    private static func matches(_ path: String, _ text: UnsafeMutablePointer<UInt8>, _ count: Int, _ needle: [UInt8], _ matchCase: Bool, _ wholeWord: Bool) -> [SearchMatch] {
        var haystack = UnsafePointer(text), folded: UnsafeMutablePointer<UInt8>?
        defer { folded?.deallocate() }
        if !matchCase {
            let f = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
            for i in 0..<count { let c = text[i]; f[i] = c &- 65 < 26 ? c | 32 : c }
            if needle.contains(where: { $0 > 127 }) { lowerAccented(f, count) }
            folded = f
            haystack = UnsafePointer(f)
        }
        var target = matchCase ? needle : needle.map { $0 &- 65 < 26 ? $0 | 32 : $0 }
        if !matchCase { target.withUnsafeMutableBufferPointer { lowerAccented($0.baseAddress!, $0.count) } }

        var out: [SearchMatch] = []
        var from = 0, line: Int32 = 0, lineStart = 0, counted = 0
        while from < count, let hit = memmem(haystack + from, count - from, target, target.count) {
            let at = UnsafeRawPointer(hit) - UnsafeRawPointer(haystack)
            if wholeWord, (at > 0 && isWord(text[at - 1])) || (at + target.count < count && isWord(text[at + target.count])) { from = at + 1; continue }
            while counted < at {
                if text[counted] == 10 || (text[counted] == 13 && (counted + 1 >= count || text[counted + 1] != 10)) { line += 1; lineStart = counted + 1 }
                counted += 1
            }
            var end = at
            while end < count, text[end] != 10, text[end] != 13 { end += 1 }
            out.append(match(path, text, line, lineStart, at, target.count, end))
            if out.count >= maxMatches { break }
            from = max(end, at + 1)
        }
        return out
    }

    private static func match(_ path: String, _ text: UnsafePointer<UInt8>, _ line: Int32, _ lineStart: Int, _ at: Int, _ length: Int, _ lineEnd: Int) -> SearchMatch {
        func isMiddle(_ i: Int) -> Bool { text[i] & 0xC0 == 0x80 } // Don't cut a character in half.
        var start = lineStart
        while start < at, text[start] == 32 || text[start] == 9 { start += 1 }
        let shortened = at - start > 20
        if shortened { start = at - 12; while start < at, isMiddle(start) { start += 1 } }
        var end = lineEnd
        if end > at + length + 160 { end = at + length + 160; while end > at + length, isMiddle(end) { end -= 1 } }
        func string(_ a: Int, _ b: Int) -> String { String(decoding: UnsafeBufferPointer(start: text + a, count: max(0, b - a)), as: UTF8.self) }
        let before = (shortened ? "…" : "") + string(start, at), found = string(at, min(at + length, end)), place = before.utf16.count
        return SearchMatch(path: path, line: line, preview: before + found + string(at + length, end),
                           highlight: place..<(place + found.utf16.count))
    }
}
