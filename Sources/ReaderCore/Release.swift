#if canImport(CryptoKit)
import CryptoKit
import Foundation // The tool that signs new versions is built from this file alone.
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
/// there, or between there and here, can pass something off as a new version. The kind of signature is one that Windows
/// can check as well, without any help.
///
/// Each system has an entry of its own, and nobody reads those of others. So a release for only one of them is fine, and so
/// are entries that look different one day. Copies out there read this form for as long as they are used.
public struct Release {
    public let version: Version
    /// When it came out, such as "2027-01-31", and what is new in a few words. For people, so it also works without.
    public let date: String?, news: String?
    /// Says what is new, and has the download for people.
    public let page: URL
    public let url: URL, size: Int, sha256: String
    /// Stands for all that is in the download, see `sum(of:)`.
    public let contents: String
    /// The oldest version of the system that it runs on.
    public let needs: Version?
    /// Those who have an older one than this shouldn't wait, because something in theirs can do harm.
    public let urgentBefore: Version?

    /// Whether this is, byte for byte, the download that the release means.
    public func matches(_ data: Data) -> Bool { data.count == size && Self.sum(data) == sha256 }

    public enum Problem: Error {
        case notSigned, unclear
        /// It says nothing about this system.
        case notForThis
    }
    /// Asked this, the app only says yes and opens nothing. Every version has to know it, because the one before asks it
    /// before it makes room.
    public static let canYouStart = "--can-you-start"
    /// Far more than they will ever need.
    public static let maxFileSize = 65_536, maxDownloadSize = 100_000_000, maxNews = 160

    private struct Text: Decodable {
        struct Entry: Decodable { let version: String, date: String?, news: String?, page: URL, url: String, size: Int, sha256: String, contents: String, needs: String?, urgentBefore: String? }
        /// Nil if it can't be read, which is no problem as long as it is for another system.
        struct Maybe: Decodable { let entry: Entry?; init(from d: Decoder) { entry = try? Entry(from: d) } }
        let app: String, files: [String: Maybe]
    }

    /// - Parameters:
    ///   - address: Where the file came from. Links in it may start from there, and can't lead to another kind of place.
    ///   - system: Whose entry is wanted, such as "mac-arm64".
    ///   - app: The app that this has to be about, by its ID.
    ///   - keys: Any of these may have signed it, so that a new key can take over from an old one.
    public init(_ file: Data, from address: URL, for system: String, app: String, keys: [Data]) throws {
        guard file.count <= Self.maxFileSize, let end = file.firstIndex(of: 10), let signature = Data(base64Encoded: Data(file[..<end])) else { throw Problem.notSigned }
        let text = Data(file[(end + 1)...])
        guard keys.contains(where: { Self.isSigned(text, signature, by: $0) }) else { throw Problem.notSigned }
        guard let t = try? JSONDecoder().decode(Text.self, from: text), t.app == app else { throw Problem.unclear }
        guard let mine = t.files[system] else { throw Problem.notForThis }
        guard let e = mine.entry, let version = Version(e.version), e.page.scheme == "https", let url = URL(string: e.url, relativeTo: address)?.absoluteURL, url.scheme == address.scheme,
              (1...Self.maxDownloadSize).contains(e.size), e.sha256.count == 64, e.contents.count == 64 else { throw Problem.unclear }
        let needs = e.needs.flatMap(Version.init)
        if needs == nil, e.needs != nil { throw Problem.unclear }
        (self.version, page, self.url, size, sha256, contents, self.needs) = (version, e.page, url, e.size, e.sha256, e.contents, needs)
        urgentBefore = e.urgentBefore.flatMap(Version.init)
        date = e.date
        news = e.news.flatMap { $0.isEmpty ? nil : String($0.prefix(Self.maxNews)) }
    }

    #if canImport(CryptoKit)
    private static func isSigned(_ text: Data, _ signature: Data, by key: Data) -> Bool {
        guard let key = try? P256.Signing.PublicKey(rawRepresentation: key), let signature = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }
        return key.isValidSignature(signature, for: text)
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
