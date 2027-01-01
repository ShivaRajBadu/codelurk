import Foundation
@testable import ReaderCore
#if canImport(CryptoKit)
import CryptoKit
#endif

// New versions of the app: their numbers, and the signed file that tells about them. Run only these with: CoreChecks --releases

func checkReleases() {
    func v(_ s: String) -> Version { Version(s)! }
    check(v("0.10.0") > v("0.9.9") && v("0.3.0") > v("0.2.9") && v("1.0.0.1") > v("1") && v("2") > v("1.99.99"), "versions count up, number by number")
    check(v("1.0") == v("1") && !(v("0.3.0") > v("0.3")) && "\(v("0.10.2"))" == "0.10.2", "zeros at the end make no difference")
    let odd = ["", ".", "1.", ".1", "1..2", "1.0-beta", "v1", " 1", "1 ", "1\n", "+1", "-1", "1,2", "0x1", "1.2.3.4.5", "1234567890", "١.٢", "1\u{301}"]
    check(odd.allSatisfy { Version($0) == nil }, "anything else isn’t a version \(odd.filter { Version($0) != nil })")

    #if canImport(CryptoKit)
    let mine = P256.Signing.PrivateKey(), other = P256.Signing.PrivateKey(), body = Data("the new app".utf8), hash = Release.sum(body)
    check(Release.sum(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "the sum of a file is the usual one")
    /// - Parameter words: What is only for people.
    func text(app: String = "test.app", version: String = "0.4.0", page: String = "https://example.invalid/new", url: String = "https://example.invalid/a.zip", size: Int = body.count, sha256: String = hash, contents: String = hash, needs: String = "13.0", words: String = #""date":"2027-01-31","news":"Reads minds.","#, other: String = #"{"version":"9","url":7}"#) -> String {
        #"{"app":"\#(app)","later":{"more":[1,2]},"files":{"mac":{\#(words)"version":"\#(version)","page":"\#(page)","url":"\#(url)","size":\#(size),"sha256":"\#(sha256)","contents":"\#(contents)","needs":"\#(needs)","extra":true},"else":\#(other)}}"#
    }
    func file(_ text: String, by key: P256.Signing.PrivateKey) -> Data { Data((try! key.signature(for: Data(text.utf8)).rawRepresentation.base64EncodedString() + "\n" + text).utf8) }
    func read(_ f: Data, from address: String = "https://example.invalid/latest/latest.txt", keys: [P256.Signing.PrivateKey]? = nil, for system: String = "mac") -> Result<Release, Error> {
        Result { try Release(f, from: URL(string: address)!, for: system, app: "test.app", keys: (keys ?? [mine]).map(\.publicKey.rawRepresentation)) }
    }
    func problem(_ r: Result<Release, Error>) -> Release.Problem? { if case .failure(let e) = r { return e as? Release.Problem }; return nil }

    let good = file(text(), by: mine), release = try? read(good).get()
    check(release?.version == v("0.4.0") && release?.page.absoluteString == "https://example.invalid/new" && release?.url.absoluteString == "https://example.invalid/a.zip" && release?.needs == v("13") && release?.date == "2027-01-31" && release?.news == "Reads minds.", "a signed file is read, whatever else it says")
    check([#"{}"#, "null", "[1,2]", #""https://example.invalid/b""#, "7", #"{"version":"0.5.0"}"#].allSatisfy { (try? read(file(text(other: $0), by: mine)).get())?.version == v("0.4.0") }, "what it says about other systems makes no difference, in any form")
    check(problem(read(good, for: "windows")) == .notForThis && problem(read(good, for: "else")) == .unclear, "a system that isn’t mentioned has nothing new")
    check((try? read(file(text(words: ""), by: mine)).get()).map { $0.date == nil && $0.news == nil } == true && (try? read(file(text(words: #""news":"","#), by: mine)).get())?.news == nil && (try? read(file(text(words: #""news":"\#(String(repeating: "a", count: 999))","#), by: mine)).get())?.news?.count == Release.maxNews, "words for people can be missing, and never fill the window")
    func urgent(_ more: String) -> Version?? { (try? read(file(text(words: more), by: mine)).get()).map(\.urgentBefore) }
    check(urgent(#""urgentBefore":"0.3.5","#) == .some(v("0.3.5")) && urgent("") == .some(nil) && urgent(#""urgentBefore":"now","#) == .some(nil), "it can say who shouldn’t wait")
    check(problem(read(file(text(), by: other))) == .notSigned, "another key doesn’t count")
    check((try? read(file(text(), by: other), keys: [mine, other]).get()) != nil, "unless it was added, so a new key can take over")
    check(problem(read(good, keys: [])) == .notSigned && (try? Release(good, from: URL(string: "https://example.invalid/")!, for: "mac", app: "test.app", keys: [Data(), Data([1, 2, 3])])) == nil, "without a proper key nothing counts")
    let start = good.firstIndex(of: 10)! + 1
    let slipped = (start..<good.count).filter { i in (0..<8).contains { bit in var f = good; f[i] ^= 1 << bit; return problem(read(f)) != .notSigned } }
    check(slipped.isEmpty, "not one bit can be changed \(slipped)")
    check((0..<80).allSatisfy { i in var f = good; f[i] = f[i] == 65 ? 66 : 65; return problem(read(f)) == .notSigned }, "nor the signature")
    check(problem(read(good + Data("\n".utf8))) == .notSigned && problem(read(good.dropLast())) == .notSigned, "nothing can be added or cut off")
    let junk = ["", "\n", "\n\n", "<!DOCTYPE html>\n<html>Not Found</html>", text(), "AAAA\n" + text(), String(repeating: "A", count: 88) + "\n" + text()]
    check(junk.allSatisfy { problem(read(Data($0.utf8))) == .notSigned }, "an error page, or a file without a signature, isn’t a release")
    check(problem(read(file(text() + String(repeating: " ", count: 70_000), by: mine))) == .notSigned, "nor is a huge one")

    // Mistakes of our own, which are signed
    let wrong = [text(app: "another.app"), text(version: "0.4.0-beta"), text(page: "http://example.invalid/new"), text(url: "http://example.invalid/a.zip"), text(url: "file:///tmp/a.zip"), text(size: 0), text(size: -1), text(size: 100_000_001), text(sha256: "abc"), text(contents: "abc"), text(needs: "new"), "{}", "[]", ""]
    check(wrong.allSatisfy { problem(read(file($0, by: mine))) == .unclear }, "what makes no sense is refused, even when it is signed \(wrong.filter { problem(read(file($0, by: mine))) != .unclear })")
    func link(_ url: String, from address: String) -> String? { (try? read(file(text(url: url), by: mine), from: address).get())?.url.absoluteString }
    check(link("new.zip", from: "https://example.invalid/latest/latest.txt") == "https://example.invalid/latest/new.zip" && link("../v2/new.zip", from: "https://example.invalid/latest/latest.txt") == "https://example.invalid/v2/new.zip", "a link can start from the file itself")
    check(link("new.zip", from: "file:///tmp/a/latest.txt") == "file:///tmp/a/new.zip" && link("file:///tmp/new.zip", from: "https://example.invalid/latest.txt") == nil && link("//other.invalid/new.zip", from: "https://example.invalid/latest.txt") == "https://other.invalid/new.zip", "but it stays on the same kind of connection")
    let d = release!
    check(d.matches(body) && !d.matches(body.dropLast()) && !d.matches(body + Data([0])) && !d.matches(Data(body.reversed())) && !d.matches(Data()), "only the very file that was meant is taken")

    // What stands for an app with everything in it
    let files = FileManager.default, home = NSTemporaryDirectory() + "codelurk-sum-\(getpid())", app = home + "/Test.app"; defer { try? files.removeItem(atPath: home) }
    try! files.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true); try! files.createDirectory(atPath: app + "/Contents/Empty", withIntermediateDirectories: true)
    try! "run".write(toFile: app + "/Contents/MacOS/Test", atomically: true, encoding: .utf8); chmod(app + "/Contents/MacOS/Test", 0o755); try! "words".write(toFile: app + "/Contents/a.txt", atomically: true, encoding: .utf8); symlink("a.txt", app + "/Contents/link")
    func sum(_ change: String = ":") -> String? { let copy = home + "/copy"; try? files.removeItem(atPath: copy); sh("/", "cp -R '\(app)' '\(copy)' && cd '\(copy)/Contents' && \(change)"); return Release.sum(of: URL(fileURLWithPath: copy)) }
    let whole = Release.sum(of: URL(fileURLWithPath: app)); check(whole?.count == 64 && sum() == whole && sum("touch a.txt && chmod 600 a.txt && chmod 700 MacOS/Test && xattr -w test yes a.txt") == whole, "a copy of an app has the same sum, whatever its dates are")
    check(whole == "d7eb4322720063f8511e4540c9a7f44cc5f0a710fdedefccac50a8e6298c41de", "counted the way every copy out there counts it (\(whole ?? "none"))")
    let changes = ["printf worda > a.txt", "printf words2 > a.txt", ": > new.txt", "mkdir new", "ln -s a.txt new", "rm a.txt", "rmdir Empty", "mv a.txt b.txt", "mv a.txt MacOS/", "mv a.txt A.TXT", "chmod +x a.txt", "chmod -x MacOS/Test", "ln -sf MacOS link", "rm link && cp a.txt link", "rm link && printf a.txt > link", "rmdir Empty && : > Empty"]
    let same = changes.filter { let s = sum($0); return s == nil || s == whole }; check(same.isEmpty, "but any change in it gives another one \(same)")
    check(Set(changes.map { sum($0)! }).count == changes.count, "each of them its own"); check(sum("mkfifo pipe") == nil && sum("chmod 0 a.txt") == nil && Release.sum(of: URL(fileURLWithPath: home + "/none")) == nil && Release.sum(of: URL(fileURLWithPath: app + "/Contents/a.txt")) == nil, "what can’t be read, or isn’t a folder, has none")
    #endif
}
