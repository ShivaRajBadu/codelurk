import CryptoKit
import Foundation
import ReaderCore

/// The tools that make keys and sign new versions, with the mistakes that a person can make. They must never sign something
/// that installed copies can't use, for nobody would notice until it is too late.
func checkSigning() {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, home = dir + "/signing"
    try! fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    DispatchQueue.concurrentPerform(iterations: 3) { i in
        if i == 0 { run("/usr/bin/swiftc", ["-o", home + "/sign-update", repo + "/scripts/sign-update/main.swift", repo + "/Sources/ReaderCore/Release.swift"]) }
        if i == 1 { run("/usr/bin/swiftc", ["-o", home + "/new-key", repo + "/scripts/new-key.swift"]) }
        if i == 2 { try! "int main(int n, char **a) { return n > 1 && !BROKEN ? 0 : 7; }\n".write(toFile: home + "/program.c", atomically: true, encoding: .utf8); for (name, chips, broken) in [("both", ["arm64", "x86_64"], "0"), ("intel", ["x86_64"], "0"), ("broken", ["arm64", "x86_64"], "1")] { run("/usr/bin/cc", chips.flatMap { ["-arch", $0] } + ["-DBROKEN=" + broken, "-o", home + "/" + name, home + "/program.c"]) } }
    }
    func said(_ command: String) -> (isOk: Bool, text: String) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "cd '\(repo)' && " + command + " 2>&1"]; let out = String(decoding: try! p.output(), as: UTF8.self); return (p.terminationStatus == 0, out) }

    // Keys
    let first = said("'\(home)/new-key' '\(home)/a.key'"), text = (try? String(contentsOfFile: home + "/a.key", encoding: .utf8)) ?? "", raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines))
    guard let raw, let main = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { check(false, "a new key \(first)"); return }
    func half(_ k: Curve25519.Signing.PrivateKey) -> String { k.publicKey.rawRepresentation.base64EncodedString() }
    check(first.isOk && first.text == half(main) + "\n" && (try! fm.attributesOfItem(atPath: home + "/a.key"))[.posixPermissions] as? Int == 0o600, "a new key goes into a file for its owner only, and what is printed is the public half")
    check(!said("'\(home)/new-key' '\(home)/a.key'").isOk && (try? String(contentsOfFile: home + "/a.key", encoding: .utf8)) == text, "one that is there is never replaced"); check(["oops.key", "docs/oops.key", "./oops.key", "\(repo)/oops.key"].allSatisfy { !said("'\(home)/new-key' '\($0)'").isOk && !fm.fileExists(atPath: repo + "/oops.key") && !fm.fileExists(atPath: repo + "/docs/oops.key") }, "nor does one land in the repository")

    // Signing
    let spare = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey(), out = home + "/update.txt"; var kept = ""
    func sign(_ version: String = "0.4.0", keys: [String]? = nil, by key: Curve25519.Signing.PrivateKey? = nil, last: String = "", program: String = "both", address: String? = nil, then change: String = ":") -> (isOk: Bool, text: String) {
        let app = home + "/new/CodeLurk.app", list = keys ?? [half(main), half(spare)]; try? fm.removeItem(atPath: home + "/new"); try? fm.removeItem(atPath: out); try! fm.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleIdentifier": "test.app", "CFBundleShortVersionString": version, "CFBundleExecutable": "Made", "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": "13.0"]; if !list.isEmpty { info["CodeLurkUpdates"] = ["address": "https://example.invalid/update.txt", "keys": list] }
        try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: URL(fileURLWithPath: app + "/Contents/Info.plist")); try! fm.copyItem(atPath: home + "/" + program, toPath: app + "/Contents/MacOS/Made")
        run("/usr/bin/codesign", ["--force", "--sign", "-", app]); _ = said("cd '\(app)' && \(change)"); try? fm.removeItem(atPath: home + "/new.zip"); run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app, home + "/new.zip"])
        try! ((key ?? main).rawRepresentation.base64EncodedString() + "\n").write(toFile: home + "/with.key", atomically: true, encoding: .utf8); try! last.write(toFile: home + "/last.txt", atomically: true, encoding: .utf8)
        let s = said("'\(home)/sign-update' '\(home)/with.key' '\(home)/new.zip' '\(out)' '\(home)/last.txt' \(address ?? "")"); kept += s.text; return s
    }
    func read(for kind: String = "mac-arm64", _ keys: [Curve25519.Signing.PrivateKey]) -> Release? { fm.contents(atPath: out).flatMap { try? Release($0, from: URL(string: "https://example.invalid/latest/update.txt")!, for: kind, app: "test.app", keys: keys.map(\.publicKey.rawRepresentation)) } }
    let good = sign(), r = read([main]), zip = fm.contents(atPath: home + "/new.zip")!
    check(good.isOk && r?.version == Version("0.4.0") && r?.download?.matches(zip) == true && r?.download?.contents == Release.sum(of: URL(fileURLWithPath: home + "/new/CodeLurk.app")) && r?.download?.needs == Version("13"), "what it signs is what copies read \(good.text)")
    check(r?.download?.url.absoluteString == "https://github.com/ShivaRajBadu/codelurk/releases/download/v0.4.0/new.zip" && r?.page.absoluteString == "https://github.com/ShivaRajBadu/codelurk/releases/tag/v0.4.0", "with the way to the release"); check(read(for: "mac-x64", [main])?.download?.contents == r?.download?.contents && read(for: "linux-x64", [main])?.download == nil && read([spare]) == nil, "for both kinds of Macs, and nothing else")
    check(sign(by: spare).isOk && read([spare]) != nil && read([main]) == nil, "the spare key works as well")
    check(sign(program: "intel").isOk && read([main])?.download == nil && read(for: "mac-x64", [main])?.download != nil, "a Mac that the app has no program for isn’t offered it")

    // Mistakes
    func refuses(_ name: String, _ all: [(isOk: Bool, text: String)]) { check(all.allSatisfy { !$0.isOk && !$0.text.isEmpty } && !fm.fileExists(atPath: out), "\(name) (\(all.first!.text.split(separator: "\n").first ?? ""))") }
    refuses("a version that copies can’t read isn’t signed", ["0.4.0-beta", "v0.4.0", "0.4.0 ", "0.4.0\r", "", "0.4.O", "1.0.0.0.1"].map { sign($0) })
    let m = half(main), s = half(spare); refuses("nor a list of keys with something wrong in it", [[m], [m, m], [m, String(s.dropLast())], [m, s + "x"], [m, "\t" + s], [s, s], ["", m]].map { sign(keys: $0) })
    refuses("nor one that gives a private key away", [sign(keys: [m, s, main.rawRepresentation.base64EncodedString()])]); refuses("nor anything with a key that the app doesn’t know", [sign(by: other)]); refuses("nor an app that doesn’t update itself", [sign(keys: [])])
    refuses("nor with one that only the new version knows", [sign(last: "# The keys\n\(half(other))\n\(s)\n")]); check(sign(last: "# The keys\n\(m) since 0.3.0\n\(s)\n").isOk, "one that the last release knew is fine")
    refuses("nor an app that doesn’t say that it can start", [sign(program: "broken")])
    refuses("nor an app that was changed after it was signed", ["echo x > Contents/more.txt", "echo x >> Contents/MacOS/Made", "rm -r Contents/_CodeSignature"].map { sign(then: $0) })
    try! "no zip".write(toFile: home + "/new.zip", atomically: true, encoding: .utf8); try? fm.removeItem(atPath: out); refuses("nor something else than an app", [said("'\(home)/sign-update' '\(home)/with.key' '\(home)/new.zip' '\(out)' '\(home)/last.txt'")])
    let odd = said("CODELURK_KEY_FILE='\(text.trimmingCharacters(in: .whitespacesAndNewlines))' scripts/package.sh"); check(!odd.isOk && !odd.text.isEmpty && ![main, spare, other].contains { (kept + odd.text).contains($0.rawRepresentation.base64EncodedString()) }, "a private key is never printed, not even when it is given in the wrong place")
    check(!(try! fm.contentsOfDirectory(atPath: NSTemporaryDirectory())).contains { $0.hasPrefix("codelurk-sign-") }, "and nothing is left behind"); check(said("git check-ignore -q some.key").isOk, "git leaves keys alone")
    try? fm.removeItem(atPath: home)
}
