import Foundation

/// Finds files that were renamed or moved: one that is gone, and a new one with the same or nearly the same text.
enum MovedFiles {
    /// Files past these limits stay listed as deleted and new: how many, how large each, and how large together.
    static let maxFiles = 1_000, maxSize = 2_000_000, maxTotal = 100_000_000
    /// How many lines to compare in all, looking for files that are nearly the same.
    static let maxWork = 30_000_000

    /// - Parameters:
    ///   - old: Reads a file that is gone, as it was. Nil if it can't be compared.
    ///   - now: Reads a new file.
    /// - Returns: The old path for each new one.
    static func find(gone: [String], new: [String], old: (String) -> Data?, now: (String) -> Data?) -> [String: String] {
        if gone.isEmpty || new.isEmpty { return [:] }
        var before = contents(gone, old), after = contents(new, now)
        // Every empty file is the same, so those only count as moved when they kept their name.
        let empty = Content(Data()).whole
        var pairs = match(gone: before.mapValues(\.whole), new: after.mapValues(\.whole)) { $0 == empty }
        for (path, from) in pairs { after[path] = nil; before[from] = nil }
        for (path, from) in similar(before, after) { pairs[path] = from }
        return pairs
    }

    private static func contents(_ paths: [String], _ read: (String) -> Data?) -> [String: Content] {
        var out: [String: Content] = [:], total = 0
        for path in paths.sorted().prefix(maxFiles) where total < maxTotal {
            guard let data = read(path) else { continue }
            total += data.count
            out[path] = Content(data)
        }
        return out
    }

    /// Reads an ordinary file that isn't too large. Links aren't followed, and opening a pipe doesn't wait.
    static func read(_ path: String) -> Data? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size <= maxSize else { return nil }
        return try? file.read(upToCount: maxSize) ?? Data()
    }

    /// Pairs files with equal keys. When several are equal, the paths with the most in common at their end go together:
    /// moving a folder must not mix up equal files in it.
    static func match<Key: Hashable>(gone: [String: Key], new: [String: Key], needsSameName: (Key) -> Bool = { _ in false }) -> [String: String] {
        let before = Dictionary(grouping: gone.keys) { gone[$0]! }
        var pairs: [String: String] = [:]
        for (key, paths) in Dictionary(grouping: new.keys, by: { new[$0]! }) {
            guard var old = before[key]?.sorted() else { continue }
            var left = paths.sorted()
            let least = needsSameName(key) ? 1 : 0, most = (old + left).map { $0.split(separator: "/").count }.max()!
            for length in stride(from: old.count + left.count == 2 ? least : most, through: least, by: -1) where !old.isEmpty && !left.isEmpty {
                func end(_ path: String) -> [Substring] { path.split(separator: "/").suffix(length) }
                var waiting = Dictionary(grouping: old.reversed(), by: end), used: Set<String> = []
                left.removeAll { path in
                    guard let from = waiting[end(path)]?.popLast() else { return false }
                    pairs[path] = from
                    used.insert(from)
                    return true
                }
                old.removeAll(where: used.contains)
            }
        }
        return pairs
    }

    /// Pairs files that have at least half of their lines in common, the most alike first.
    private static func similar(_ gone: [String: Content], _ new: [String: Content]) -> [String: String] {
        typealias File = (path: String, name: String, content: Content)
        func files(_ d: [String: Content]) -> [File] { d.filter { !$0.value.lines.isEmpty }.map { ($0.key, ($0.key as NSString).lastPathComponent, $0.value) }.sorted { $0.path < $1.path } }
        let old = files(gone), now = files(new)
        var likely: [(likeness: Double, sameName: Bool, from: String, path: String)] = [], work = maxWork
        // Files that kept their name come first, in case the work has to stop.
        for sameName in [true, false] {
            for b in now {
                for a in old where (a.name == b.name) == sameName {
                    let few = min(a.content.lines.count, b.content.lines.count), many = max(a.content.lines.count, b.content.lines.count)
                    if few * 2 < many || work < 0 { continue }
                    work -= few + many
                    let likeness = a.content.likeness(to: b.content)
                    if likeness >= 0.5 { likely.append((likeness, sameName, a.path, b.path)) }
                }
            }
        }
        // Of equally good ones, files that kept their name are still first.
        likely.sort { a, b in a.likeness != b.likeness ? a.likeness > b.likeness : a.sameName != b.sameName ? a.sameName : (a.path, a.from) < (b.path, b.from) }
        var pairs: [String: String] = [:], used: Set<String> = []
        for l in likely where pairs[l.path] == nil && used.insert(l.from).inserted { pairs[l.path] = l.from }
        return pairs
    }

    /// What is compared of a file. Line endings don't count.
    struct Content {
        /// Stands for the whole file.
        let whole: Int
        /// A number for each line that isn't blank, sorted. None for files that aren't text.
        let lines: [Int]

        init(_ data: Data) {
            var all = Hasher(), numbers: [Int] = []
            data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                guard let start = bytes.baseAddress else { return }
                if memchr(start, 0, min(bytes.count, 8000)) != nil { all.combine(bytes: bytes); return }
                var at = 0
                while at < bytes.count {
                    let end = memchr(start + at, 10, bytes.count - at).map { UnsafeRawPointer($0) - start } ?? bytes.count
                    let line = UnsafeRawBufferPointer(rebasing: bytes[at..<(end > at && bytes[end - 1] == 13 ? end - 1 : end)])
                    all.combine(line.count)
                    all.combine(bytes: line)
                    if line.contains(where: { $0 != 32 && $0 != 9 }) {
                        var one = Hasher()
                        one.combine(bytes: line)
                        numbers.append(one.finalize())
                    }
                    at = end + 1
                }
            }
            whole = all.finalize()
            lines = numbers.sorted()
        }

        /// The part of the lines that both have, from 0 to 1.
        func likeness(to other: Content) -> Double {
            var i = 0, j = 0, same = 0
            while i < lines.count, j < other.lines.count {
                if lines[i] == other.lines[j] { same += 1; i += 1; j += 1 } else if lines[i] < other.lines[j] { i += 1 } else { j += 1 }
            }
            return Double(same) / Double(max(lines.count, other.lines.count))
        }
    }
}
