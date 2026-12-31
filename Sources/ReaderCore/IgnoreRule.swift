import Foundation

/// The plain folder entries of a .gitignore ("dist/", "/tmp", "a/b"). Wildcards and exceptions are
/// left out on purpose: showing a folder that git ignores is better than hiding one it doesn't.
struct IgnoreRule {
    let pattern: String
    let anchored: Bool

    func matches(path: String, name: String) -> Bool { anchored ? path == pattern : name == pattern }

    static func read(_ file: String) -> [IgnoreRule] {
        var st = stat()
        guard lstat(file, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size < 1_000_000,
              let data = FileManager.default.contents(atPath: file) else { return [] }
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let exceptions = lines.filter { $0.hasPrefix("!") }
        return lines.compactMap { line in
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("!"), !line.contains(where: { "*?[\\".contains($0) }) else { return nil }
            var p = line
            if p.hasPrefix("**/") { p.removeFirst(3) }
            while p.hasSuffix("/") { p.removeLast() }
            let anchored = p.contains("/")
            if p.hasPrefix("/") { p.removeFirst() }
            if p.isEmpty || exceptions.contains(where: { $0.contains(p) }) { return nil }
            return IgnoreRule(pattern: p, anchored: anchored)
        }
    }
}
