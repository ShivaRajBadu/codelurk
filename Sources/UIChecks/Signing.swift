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
    guard let raw, let main = try? P256.Signing.PrivateKey(rawRepresentation: raw) else { check(false, "a new key \(first)"); return }
    func half(_ k: P256.Signing.PrivateKey) -> String { k.publicKey.rawRepresentation.base64EncodedString() }
    check(first.isOk && first.text == half(main) + "\n" && (try! fm.attributesOfItem(atPath: home + "/a.key"))[.posixPermissions] as? Int == 0o600, "a new key goes into a file for its owner only, and what is printed is the public half")
    let again = said("'\(home)/new-key' '\(home)/a.key'"); check(again.isOk && again.text == "There was a key already. This is its public half:\n" + half(main) + "\n" && (try? String(contentsOfFile: home + "/a.key", encoding: .utf8)) == text, "one that is there is never replaced, and tells its public half again")
    write("signing/words.txt", "no key\n"); check(!said("'\(home)/new-key' '\(home)/words.txt'").isOk && (try? String(contentsOfFile: home + "/words.txt", encoding: .utf8)) == "no key\n", "nor is anything else"); check(["oops.key", "docs/oops.key", "./oops.key", "\(repo)/oops.key"].allSatisfy { !said("'\(home)/new-key' '\($0)'").isOk && !fm.fileExists(atPath: repo + "/oops.key") && !fm.fileExists(atPath: repo + "/docs/oops.key") }, "nor does one land in the repository")

    // Signing
    let spare = P256.Signing.PrivateKey(), other = P256.Signing.PrivateKey(), out = home + "/update.txt"; var kept = ""
    func sign(_ version: String = "0.4.0", keys: [String]? = nil, by key: P256.Signing.PrivateKey? = nil, last: String = "", program: String = "both", looks: String = "https://github.com/ShivaRajBadu/codelurk/releases/latest/download/update.txt", address: String? = nil, news: String = "Reads minds.", then change: String = ":") -> (isOk: Bool, text: String) {
        let app = home + "/new/CodeLurk.app", list = keys ?? [half(main), half(spare)]; try? fm.removeItem(atPath: home + "/new"); try? fm.removeItem(atPath: out); try! fm.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleIdentifier": "test.app", "CFBundleShortVersionString": version, "CFBundleExecutable": "Made", "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": "13.0"]; if !list.isEmpty { info["CodeLurkUpdates"] = ["address": looks, "keys": list] }
        try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: URL(fileURLWithPath: app + "/Contents/Info.plist")); try! fm.copyItem(atPath: home + "/" + program, toPath: app + "/Contents/MacOS/Made")
        run("/usr/bin/codesign", ["--force", "--sign", "-", app]); _ = said("cd '\(app)' && \(change)"); try? fm.removeItem(atPath: home + "/new.zip"); run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app, home + "/new.zip"])
        try! ((key ?? main).rawRepresentation.base64EncodedString() + "\n").write(toFile: home + "/with.key", atomically: true, encoding: .utf8); try! last.write(toFile: home + "/last.txt", atomically: true, encoding: .utf8)
        let s = said("'\(home)/sign-update' '\(home)/with.key' '\(home)/new.zip' '\(out)' '\(home)/last.txt' '\(news)' \(address ?? "")"); kept += s.text; return s
    }
    func read(for kind: String = "mac-arm64", _ keys: [P256.Signing.PrivateKey]) -> Release? { fm.contents(atPath: out).flatMap { try? Release($0, from: URL(string: "https://example.invalid/latest/update.txt")!, for: kind, app: "test.app", keys: keys.map(\.publicKey.rawRepresentation)) } }
    let good = sign(), r = read([main]), zip = fm.contents(atPath: home + "/new.zip")!
    check(good.isOk && r?.version == Version("0.4.0") && r?.matches(zip) == true && r?.contents == Release.sum(of: URL(fileURLWithPath: home + "/new/CodeLurk.app")) && r?.needs == Version("13") && r?.news == "Reads minds." && r?.date == ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: .withFullDate), "what it signs is what copies read \(good.text)")
    check(r?.url.absoluteString == "https://github.com/ShivaRajBadu/codelurk/releases/download/v0.4.0/new.zip" && r?.page.absoluteString == "https://github.com/ShivaRajBadu/codelurk/releases/tag/v0.4.0", "with the way to the release"); check(read(for: "mac-x64", [main])?.contents == r?.contents && read(for: "linux-x64", [main]) == nil && read([spare]) == nil, "for both kinds of Macs, and nothing else")
    check(r?.urgentBefore == nil && sign(news: "Reads minds.\n0.3.1").isOk && read([main])?.urgentBefore == Version("0.3.1") && read([main])?.news == "Reads minds.", "a third line in VERSION says for which copies it can’t wait")
    check(sign(by: spare).isOk && read([spare]) != nil && read([main]) == nil, "the spare key works as well")
    check(sign(program: "intel").isOk && read([main]) == nil && read(for: "mac-x64", [main]) != nil, "a Mac that the app has no program for isn’t offered it")

    // Mistakes
    func refuses(_ name: String, _ all: [(isOk: Bool, text: String)]) { check(all.allSatisfy { !$0.isOk && !$0.text.isEmpty } && !fm.fileExists(atPath: out), "\(name) (\(all.first!.text.split(separator: "\n").first ?? ""))") }
    refuses("a version that copies can’t read isn’t signed", ["0.4.0-beta", "v0.4.0", "0.4.0 ", "0.4.0\r", "", "0.4.O", "1.0.0.0.1"].map { sign($0) })
    refuses("nor one without a word about what is new", ["", String(repeating: "a", count: 161), "Two\nlines"].map { sign(news: $0) })
    refuses("nor one that can’t wait for copies that don’t exist yet", ["Mistake\n0.4.1", "Mistake\n0.3.1\n", "Mistake\n", "Mistake\nyes"].map { sign(news: $0) })
    let m = half(main), s = half(spare); refuses("nor a list of keys with something wrong in it", [[m], [m, m], [m, String(s.dropLast())], [m, s + "x"], [m, "\t" + s], [s, s], ["", m], [m, Data((0..<64).map { UInt8($0) }).base64EncodedString()]].map { sign(keys: $0) })
    let given = [main, spare, other].map { sign(keys: [m, $0.rawRepresentation.base64EncodedString()]) }; refuses("nor one that gives a private key away", given); check(given.allSatisfy { $0.text.contains("Make a new one") }, "and it says that this key is lost")
    let ours = try! String(contentsOfFile: repo + "/Resources/update-keys.txt", encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }; check(ours.count == 2 && ours.allSatisfy { Data(base64Encoded: String($0.prefix { $0 != " " }))?.count == 64 }, "ours has two public ones"); refuses("nor anything with a key that the app doesn’t know", [sign(by: other)]); refuses("nor an app that doesn’t update itself", [sign(keys: [])])
    /// Before anything is built.
    func early(_ list: String, last: String = "", by key: P256.Signing.PrivateKey) -> Bool { for (name, text) in [("with.key", key.rawRepresentation.base64EncodedString()), ("list.txt", list), ("last.txt", last)] { try! text.write(toFile: home + "/" + name, atomically: true, encoding: .utf8) }; let s = said("'\(home)/sign-update' '\(home)/with.key' '\(home)/list.txt' '\(home)/last.txt'"); kept += s.text; return s.isOk }
    check(early("# The keys\n\(m)\n\(s)\n", by: main) && early("\(m)\n\(s)", last: "\(s)\n\(m)", by: spare) && !early("\(m)\n\(s)\n", by: other) && !early(m, by: main) && !early("\(m)\n\(s)\n", last: "# The keys\n\(s)\n", by: main), "a key that doesn’t fit is noticed before anything is built")
    refuses("nor with one that only the new version knows", [sign(last: "# The keys\n\(half(other))\n\(s)\n")]); check(sign(last: "# The keys\n\(m) since 0.3.0\n\(s)\n").isOk, "one that the last release knew is fine")
    refuses("nor an app that doesn’t say that it can start", [sign(program: "broken")])
    let elsewhere = ["https://example.invalid/update.txt", "https://github.com/ShivaRajBadu/codelurk/releases/latest/download/Update.txt", ""]; refuses("nor one that looks for new versions in another place", elsewhere.map { sign(looks: $0) }); check(sign(looks: elsewhere[0], address: "file:///tmp/site").isOk, "unless it is only for trying out")
    refuses("nor an app that was changed after it was signed", ["echo x > Contents/more.txt", "echo x >> Contents/MacOS/Made", "rm -r Contents/_CodeSignature"].map { sign(then: $0) })
    try! "no zip".write(toFile: home + "/new.zip", atomically: true, encoding: .utf8); try? fm.removeItem(atPath: out); refuses("nor something else than an app", [said("'\(home)/sign-update' '\(home)/with.key' '\(home)/new.zip' '\(out)' '\(home)/last.txt' News")])
    let odd = said("CODELURK_KEY_FILE='\(text.trimmingCharacters(in: .whitespacesAndNewlines))' scripts/package.sh"); check(!odd.isOk && !odd.text.isEmpty && ![main, spare, other].contains { (kept + odd.text).contains($0.rawRepresentation.base64EncodedString()) }, "a private key is never printed, not even when it is given in the wrong place")
    check(!(try! fm.contentsOfDirectory(atPath: NSTemporaryDirectory())).contains { $0.hasPrefix("codelurk-sign-") }, "and nothing is left behind"); check(said("git check-ignore -q some.key").isOk, "git leaves keys alone")
    try? fm.removeItem(atPath: dir)
}
