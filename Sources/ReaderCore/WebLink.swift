import Foundation

/// Web addresses for lines of code, worked out from the address a repository was copied from. Nothing is contacted.
enum WebLink {
    private enum Service { case github, gitlab, gitea, bitbucket, bitbucketServer, azure }

    /// - Parameters:
    ///   - origin: Such as "git@github.com:owner/name.git". A user name, password or token in it is left out.
    ///   - path: From the top of the repository.
    ///   - lines: The first line is 1.
    ///   - hasFile: Whether something is at a path in the repository. Tells which service a server with a name of its own runs.
    /// - Returns: The address, and the server's name if its service had to be guessed.
    static func make(origin: String, commit: String, path: String, lines: ClosedRange<Int>?, hasFile: (String) -> Bool = { _ in false }) -> (url: String, unknown: String?)? {
        guard var (web, host, place) = address(origin) else { return nil }
        // Bitbucket on a server of its own has this in addresses that start with "https".
        if let scm = ("/" + place).range(of: "/scm/") {
            let all = "/" + place
            (web, place) = (web + all[..<scm.lowerBound], String(all[scm.upperBound...]))
            host = "bitbucket"
        }
        let known = service(host, place), service = known ?? guess(hasFile)
        let file = escaped(path), isPage = lines != nil && ["md", "markdown"].contains((path as NSString).pathExtension.lowercased())
        // Pages show Markdown formatted, without lines to go to, unless they are asked not to.
        func link(_ middle: String, _ first: String, _ to: String, plain: String = "") -> String {
            let mark = lines.map { first + "\($0.lowerBound)" + ($0.count > 1 ? to + "\($0.upperBound)" : "") } ?? ""
            return "\(web)/\(place)/\(middle)/\(commit)/\(file)" + (isPage ? plain : "") + mark
        }
        var url: String
        switch service {
        case .github: url = link("blob", "#L", "-L", plain: "?plain=1")
        case .gitlab: url = link("-/blob", "#L", "-", plain: "?plain=1")
        case .gitea: url = link("src/commit", "#L", "-L", plain: "?display=source")
        case .bitbucket: url = link("src", "#lines-", ":")
        case .bitbucketServer:
            let parts = place.split(separator: "/")
            guard parts.count == 2 else { return nil }
            url = "\(web)/" + (parts[0].hasPrefix("~") ? "users/\(parts[0].dropFirst())" : "projects/\(parts[0])") + "/repos/\(parts[1])/browse/\(file)?at=\(commit)"
            if let lines { url += "#\(lines.lowerBound)" + (lines.count > 1 ? "-\(lines.upperBound)" : "") }
        case .azure:
            // Over SSH the address is "v3/organisation/project/name", on a server that has no pages.
            let parts = place.split(separator: "/")
            if parts.first == "v3", parts.count == 4 { (web, place) = ("https://dev.azure.com", "\(parts[1])/\(parts[2])/_git/\(parts[3])") }
            url = "\(web)/\(place)?path=/\(file)&version=GC\(commit)"
            // The end is the start of the line after the last one.
            if let lines { url += "&line=\(lines.lowerBound)&lineEnd=\(lines.upperBound + 1)&lineStartColumn=1&lineEndColumn=1" }
            url += "&_a=contents"
        }
        return (url, known == nil ? host : nil)
    }

    private static func service(_ host: String, _ place: String) -> Service? {
        if host == "bitbucket.org" { return .bitbucket }
        if host.contains("bitbucket") { return .bitbucketServer }
        if host.hasSuffix("azure.com") || host.hasSuffix("visualstudio.com") || place.contains("_git/") { return .azure }
        if host.contains("gitlab") { return .gitlab }
        if host.contains("github") { return .github }
        return ["gitea", "forgejo", "codeberg"].contains(where: host.contains) ? .gitea : nil
    }
    /// Settings for a service, kept in the repository, give it away. GitLab also understands addresses made for GitHub.
    private static func guess(_ hasFile: (String) -> Bool) -> Service {
        if hasFile(".gitlab-ci.yml") { return .gitlab }
        return hasFile(".gitea") || hasFile(".forgejo") ? .gitea : .github
    }

    /// Splits an address into the web server, its bare name, and the repository's place there.
    private static func address(_ origin: String) -> (web: String, host: String, place: String)? {
        var rest = origin, scheme = "ssh"
        if let end = origin.range(of: "://") { (scheme, rest) = (origin[..<end.lowerBound].lowercased(), String(origin[end.upperBound...])) }
        else if let colon = rest.firstIndex(of: ":"), !rest[..<colon].contains("/") { rest.replaceSubrange(colon...colon, with: "/") } // git@host:owner/name
        else { return nil }
        guard ["https", "http", "ssh", "git", "git+ssh", "ssh+git"].contains(scheme), let slash = rest.firstIndex(of: "/") else { return nil }
        // Everything up to the last "@" is who signs in. After the name there can be a port, which only matters for pages.
        let server = rest[..<slash].split(separator: "@", omittingEmptySubsequences: false).last!.split(separator: ":", omittingEmptySubsequences: false)
        guard var host = server.first?.lowercased() else { return nil }
        var place = String(rest[slash...].prefix { !"?#".contains($0) }).trimmingCharacters(in: ["/"])
        if place.hasSuffix(".git") { place.removeLast(4) }
        // Anything odd that is left could be part of a password.
        let isPlain = host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-_".contains($0)) }
        guard host.count > 1, isPlain, !place.isEmpty, !place.contains("@"), !place.contains(":"), host != "gist.github.com" else { return nil }
        // Other names for the same servers: where the usual way in is blocked, and as people call them in their SSH settings.
        for known in ["github.com", "gitlab.com", "bitbucket.org", "codeberg.org"] where ["ssh." + known, "altssh." + known].contains(host) || host.hasPrefix(known + "-") { host = known }
        let port = scheme.hasPrefix("http") && server.count == 2 && Int(server[1]) != nil ? ":\(server[1])" : ""
        return ((scheme == "http" ? "http://" : "https://") + host + port, host, escaped(place.removingPercentEncoding ?? place))
    }

    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    private static func escaped(_ path: String) -> String {
        path.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: plain)! }.joined(separator: "/")
    }
}

extension Git {
    public enum Link {
        /// - Parameter unknown: The server's name, if its kind had to be guessed.
        case found(String, isPushed: Bool, unknown: String?)
        case notCommitted, noCommits, noAddress, noRepository
    }

    /// A web address for some lines of a file, as they are in the current commit.
    /// - Parameters:
    ///   - names: The file's path, and an earlier one if it was moved and that isn't committed.
    ///   - lines: As the viewer counts them, starting at 0. Nil for the whole file.
    ///   - text: What is on screen.
    ///   - shown: The commit the text comes from, if it doesn't come from the disk.
    public static func link(root: String, _ names: [String], lines: ClosedRange<Int>?, of text: SourceText?, in shown: Commit? = nil, job: Job? = nil) -> Link {
        guard let top = oneLine(run(root, ["rev-parse", "--show-toplevel"], job: job)) else { return .noRepository }
        guard let commit = shown?.hash ?? oneLine(run(root, ["rev-parse", "--verify", "--quiet", "HEAD"], job: job)), isHash(commit) else { return .noCommits }
        guard let origin = oneLine(run(root, ["remote", "get-url", "origin"], job: job)) else { return .noAddress }
        guard let file = names.lazy.compactMap({ file(root, $0, in: commit, job) }).first else { return .notCommitted }
        var numbers: ClosedRange<Int>?
        if let lines, let text, file.stored.mode.hasPrefix("100") {
            guard let data = run(root, ["cat-file", "blob", file.stored.id], most: maxFileSize, job: job), let old = SourceText(data: data) else { return .notCommitted }
            let there = LineDiff.oldLines(lines, LineDiff.rows(old: old, new: text))
            guard let first = there.first, let last = there.last else { return .notCommitted }
            numbers = lineNumber(first, in: data)...lineNumber(last, in: data)
        }
        guard let link = WebLink.make(origin: origin, commit: commit, path: file.path, lines: numbers, hasFile: { access(top + "/" + $0, F_OK) == 0 }) else { return .noAddress }
        // Answers with the commit if no branch of another computer, as far as git knows them, leads to it.
        let isPushed = run(root, ["rev-list", "--max-count=1", commit, "--not", "--remotes"], job: job)?.isEmpty == true
        return .found(link.url, isPushed: isPushed, unknown: link.unknown)
    }
}
