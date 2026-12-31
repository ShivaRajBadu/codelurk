import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The number of a version of the app: up to four numbers with dots between them, such as 0.10.2.
public struct Version: Comparable, CustomStringConvertible {
    public let description: String
    private let parts: [Int]

    /// Nil for anything else, such as "1.0-beta".
    public init?(_ text: String) {
        let all = text.split(separator: ".", omittingEmptySubsequences: false)
        guard all.count <= 4, all.allSatisfy({ (1...9).contains($0.count) && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        parts = all.map { Int($0)! } + Array(repeating: 0, count: 4 - all.count)
        description = text
    }
    /// 1.0 is the same as 1.
    public static func == (a: Version, b: Version) -> Bool { a.parts == b.parts }
    public static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

/// A finished version of the app, as told by a small file that is published with each one, for all systems.
///
/// The first line of that file signs all the rest. The key for it isn't on GitHub, so nobody who gets into the account
/// there, or between there and here, can pass something off as a new version.
public struct Release {
    /// What to get for one system.
    public struct Download {
        public let url: URL, size: Int, sha256: String
        /// Stands for all that is in it, see `sum(of:)`.
        public let contents: String
        /// The oldest version of the system that it runs on.
        public let needs: Version?

        /// Whether this is, byte for byte, what the release means.
        public func matches(_ data: Data) -> Bool { data.count == size && Release.sum(data) == sha256 }
    }
    public let version: Version
    /// Says what is new, and has the download for people.
    public let page: URL
    /// Nil if there is nothing for this system.
    public let download: Download?

    public enum Problem: Error { case notSigned, unclear }
    /// Asked this, the app only says yes and opens nothing. Every version has to know it, because the one before asks it
    /// before it makes room.
    public static let canYouStart = "--can-you-start"
    /// Far more than they will ever need.
    public static let maxFileSize = 65_536, maxDownloadSize = 100_000_000

    private struct Text: Decodable {
        struct File: Decodable { let url: String, size: Int, sha256: String, contents: String, needs: String? }
        let app: String, version: String, page: URL, files: [String: File]
    }

    /// - Parameters:
    ///   - address: Where the file came from. Links in it may start from there, and can't lead to another kind of place.
    ///   - system: Which of the downloads is wanted, such as "mac-arm64".
    ///   - app: The app that this has to be about, by its ID.
    ///   - keys: Any of these may have signed it, so that a new key can take over from an old one.
    public init(_ file: Data, from address: URL, for system: String, app: String, keys: [Data]) throws {
        guard file.count <= Self.maxFileSize, let end = file.firstIndex(of: 10), let signature = Data(base64Encoded: Data(file[..<end])) else { throw Problem.notSigned }
        let text = Data(file[(end + 1)...])
        guard keys.contains(where: { Self.isSigned(text, signature, by: $0) }) else { throw Problem.notSigned }
        guard let t = try? JSONDecoder().decode(Text.self, from: text), t.app == app, let version = Version(t.version), t.page.scheme == "https" else { throw Problem.unclear }
        var download: Download?
        if let f = t.files[system] {
            let needs = f.needs.flatMap(Version.init)
            guard let url = URL(string: f.url, relativeTo: address)?.absoluteURL, url.scheme == address.scheme, (1...Self.maxDownloadSize).contains(f.size), f.sha256.count == 64, f.contents.count == 64, needs != nil || f.needs == nil else { throw Problem.unclear }
            download = Download(url: url, size: f.size, sha256: f.sha256, contents: f.contents, needs: needs)
        }
        (self.version, page, self.download) = (version, t.page, download)
    }

    #if canImport(CryptoKit)
    private static func isSigned(_ text: Data, _ signature: Data, by key: Data) -> Bool {
        (try? Curve25519.Signing.PublicKey(rawRepresentation: key))?.isValidSignature(signature, for: text) ?? false
    }
    public static func sum(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Stands for a folder with everything in it: each name, what kind it is and whether it may run, and every byte.
    public static func sum(of folder: URL) -> String? {
        let files = FileManager.default
        var all = SHA256(), st = stat()
        guard let names = try? files.subpathsOfDirectory(atPath: folder.path), !names.isEmpty else { return nil }
        for name in names.sorted() {
            let path = folder.path + "/" + name
            guard lstat(path, &st) == 0 else { return nil }
            let kind = st.st_mode & S_IFMT, inside: Data?
            switch kind {
            case S_IFDIR: inside = Data()
            case S_IFREG: inside = files.contents(atPath: path)
            case S_IFLNK: inside = (try? files.destinationOfSymbolicLink(atPath: path)).map { Data($0.utf8) }
            default: inside = nil
            }
            guard let inside else { return nil }
            all.update(data: Data("\(name)\0\(kind) \(kind == S_IFREG && st.st_mode & 0o111 != 0) \(inside.count)\0".utf8))
            all.update(data: inside)
        }
        return all.finalize().map { String(format: "%02x", $0) }.joined()
    }
    #else
    // Nothing counts as signed on the other systems until their window is there.
    private static func isSigned(_ text: Data, _ signature: Data, by key: Data) -> Bool { false }
    static func sum(_ data: Data) -> String { "" }
    static func sum(of folder: URL) -> String? { nil }
    #endif
}
