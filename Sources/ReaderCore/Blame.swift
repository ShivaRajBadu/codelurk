import Foundation

/// Who changed a line last.
public struct Blame {
    /// Nil when the line isn't committed yet.
    public let commit: Commit?
    /// The file's name in that commit. Nil when it was outside the opened folder.
    public var path: String?
    /// Which line it was there. The first line is 0.
    public var line: Int32 = 0
    /// The history is cut off at this commit, so the line may be older.
    public var isCutOff = false
}

extension Git {
    /// Finds the commit that last changed a line. Nil when git has no answer, for example outside a repository.
    /// - Parameters:
    ///   - names: The file's path, and an earlier one if it was moved and that isn't committed.
    ///   - line: As the viewer counts them. The first line is 0.
    ///   - text: What is on screen. The file on disk may have changed since, and then its lines are others.
    ///   - shown: The commit the text comes from, if it doesn't come from the disk.
    public static func blame(root: String, _ names: [String], line: Int32, of text: Data, in shown: Commit? = nil, job: Job? = nil) -> Blame? {
        guard let prefix = prefix(root, job) else { return nil }
        guard let commit = shown?.hash ?? oneLine(run(root, ["rev-parse", "--verify", "--quiet", "HEAD"], job: job)),
              let (name, file) = names.lazy.compactMap({ n in file(root, n, in: commit, job).map { (n, $0) } }).first else { return Blame(commit: nil) }
        // Links and repositories inside this one have no lines of their own.
        if !file.stored.mode.hasPrefix("100") { return nil }
        let number = lineNumber(Int(line), in: text)
        func ask(_ settings: [String]) -> Data? {
            let what = settings + ["blame", "--porcelain", "-L", "\(number),\(number)", "--no-textconv"]
            return shown == nil ? run(root, what + ["--contents", "-", "--", name], readsFiles: true, input: text, job: job) : run(root, what + [commit, "--", name], job: job)
        }
        // Commits that only tidied up can be on a list to skip. Git gives up if a person's settings name one that isn't here.
        guard let answer = ask([]) ?? ask(["-c", "blame.ignoreRevsFile="]) else { return nil }
        // "<commit> <line there> <line here> 1", then details, and the text of the line after a tab
        let lines = String(decoding: answer, as: UTF8.self).components(separatedBy: "\n"), first = lines[0].split(separator: " ").map(String.init), label = "filename "
        guard first.count >= 3, isHash(first[0]), let there = Int32(first[1]) else { return nil }
        if first[0].allSatisfy({ $0 == "0" }) { return Blame(commit: nil) }
        guard let found = Git.commit(root: root, first[0], job: job), let path = lines.first(where: { $0.hasPrefix(label) }).map({ unquoted(String($0.dropFirst(label.count))) }) else { return nil }
        return Blame(commit: found, path: path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil, line: there - 1, isCutOff: found.parent == nil && hasParent(root, found.hash, job))
    }

    /// Git ends a line only at "\n". The viewer also ends one at a lone "\r", which very old files use. Git starts at 1.
    static func lineNumber(_ line: Int, in data: Data) -> Int {
        let bytes = [UInt8](data), isBig = bytes.starts(with: [0xFE, 0xFF]), width = isBig || bytes.starts(with: [0xFF, 0xFE]) ? 2 : 1
        func character(_ i: Int) -> Int { width == 1 ? Int(bytes[i]) : Int(bytes[isBig ? i : i + 1]) << 8 | Int(bytes[isBig ? i + 1 : i]) }
        var number = 1, passed = 0, i = 0
        while passed < line, i + width <= bytes.count {
            let c = character(i), next = i + 2 * width <= bytes.count ? character(i + width) : 0
            if c == 10 || (c == 13 && next != 10) { passed += 1 }
            for b in bytes[i..<(i + width)] where b == 10 { number += 1 }
            i += width
        }
        return number
    }

    /// Git puts names with odd characters in quotes, and writes those characters with a backslash.
    static func unquoted(_ name: String) -> String {
        guard name.count > 1, name.hasPrefix("\""), name.hasSuffix("\"") else { return name }
        let short: [UInt8: UInt8] = [97: 7, 98: 8, 116: 9, 110: 10, 118: 11, 102: 12, 114: 13] // a b t n v f r
        let s = Array(name.utf8.dropFirst().dropLast())
        var out: [UInt8] = [], i = 0
        while i < s.count {
            if s[i] != 92 || i + 1 == s.count { out.append(s[i]); i += 1; continue }
            if i + 3 < s.count, let byte = UInt8(String(decoding: s[(i + 1)...(i + 3)], as: UTF8.self), radix: 8) { out.append(byte); i += 4; continue }
            out.append(short[s[i + 1]] ?? s[i + 1])
            i += 2
        }
        return String(decoding: out, as: UTF8.self)
    }
}
