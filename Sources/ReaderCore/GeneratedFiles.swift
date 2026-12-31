import Foundation

/// Files that a program writes and nobody reads, such as lock files.
public struct GeneratedFiles {
    private static let names: Set<String> = [
        "package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb", "deno.lock", "cargo.lock", "gemfile.lock", "podfile.lock",
        "composer.lock", "poetry.lock", "pipfile.lock", "pdm.lock", "uv.lock", "go.sum", "package.resolved", "pubspec.lock", "mix.lock", "flake.lock", "packages.lock.json", "gradle.lockfile",
    ]
    private static let endings = [
        ".min.js", ".min.css", ".js.map", ".css.map", ".mjs.map", ".snap", ".pb.go", ".pb.cc", ".pb.h", ".pb.swift", "_pb2.py", "_pb2.pyi", "_pb2_grpc.py", "_pb.js", "_pb.ts", "_pb.d.ts",
        ".g.dart", ".freezed.dart", ".designer.cs", ".g.cs", ".tsbuildinfo",
    ]
    /// From .gitattributes, in order. The last one that fits counts.
    private var rules: [(pattern: String, isGenerated: Bool)] = []

    public init(attributes text: String = "") {
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let pattern = parts.first, !pattern.hasPrefix("#") else { continue }
            for a in parts.dropFirst() {
                if ["linguist-generated", "linguist-generated=true"].contains(a) { rules.append((pattern, true)) }
                if ["-linguist-generated", "!linguist-generated", "linguist-generated=false"].contains(a) { rules.append((pattern, false)) }
            }
        }
    }
    /// Reads the settings of the opened folder.
    public init(root: String) {
        var st = stat()
        let path = root + "/.gitattributes"
        let isUsable = lstat(path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG && st.st_size < 1_000_000
        self.init(attributes: isUsable ? FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) } ?? "" : "")
    }

    public func contains(_ rel: String) -> Bool {
        if let rule = rules.last(where: { Self.fits($0.pattern, rel) }) { return rule.isGenerated }
        let name = (rel as NSString).lastPathComponent.lowercased(), stem = (name as NSString).deletingPathExtension
        return Self.names.contains(name) || Self.endings.contains(where: name.hasSuffix) || stem.hasSuffix("_generated") || stem.hasSuffix(".generated")
    }

    private static func fits(_ pattern: String, _ rel: String) -> Bool {
        if !pattern.contains("/") { return fnmatch(pattern, (rel as NSString).lastPathComponent, 0) == 0 }
        let p = pattern.hasPrefix("/") ? String(pattern.dropFirst()) : pattern
        if !p.contains("**") { return fnmatch(p, rel, FNM_PATHNAME) == 0 }
        // "**/" also stands for no folder at all.
        return fnmatch(p.replacingOccurrences(of: "**", with: "*"), rel, 0) == 0 || (p.contains("**/") && fnmatch(p.replacingOccurrences(of: "**/", with: "").replacingOccurrences(of: "**", with: "*"), rel, 0) == 0)
    }
}
