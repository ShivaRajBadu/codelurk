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
    let mine = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey(), body = Data("the new app".utf8), hash = Release.sum(body)
    check(Release.sum(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "the sum of a file is the usual one")
    func text(app: String = "test.app", version: String = "0.4.0", page: String = "https://example.invalid/new", url: String = "https://example.invalid/a.zip", size: Int = body.count, sha256: String = hash, needs: String = "13.0", system: String = "mac") -> String {
        #"{"app":"\#(app)","version":"\#(version)","page":"\#(page)","later":{"more":[1,2]},"files":{"\#(system)":{"url":"\#(url)","size":\#(size),"sha256":"\#(sha256)","needs":"\#(needs)","extra":true},"else":{"url":"https://example.invalid/b","size":1,"sha256":"\#(hash)"}}}"#
    }
    func file(_ text: String, by key: Curve25519.Signing.PrivateKey) -> Data { Data((try! key.signature(for: Data(text.utf8)).base64EncodedString() + "\n" + text).utf8) }
    func read(_ f: Data, from address: String = "https://example.invalid/latest/latest.txt", keys: [Curve25519.Signing.PrivateKey]? = nil, for system: String = "mac") -> Result<Release, Error> {
        Result { try Release(f, from: URL(string: address)!, for: system, app: "test.app", keys: (keys ?? [mine]).map(\.publicKey.rawRepresentation)) }
    }
    func problem(_ r: Result<Release, Error>) -> Release.Problem? { if case .failure(let e) = r { return e as? Release.Problem }; return nil }

    let good = file(text(), by: mine), release = try? read(good).get()
    check(release?.version == v("0.4.0") && release?.page.absoluteString == "https://example.invalid/new" && release?.download?.url.absoluteString == "https://example.invalid/a.zip" && release?.download?.needs == v("13"), "a signed file is read, whatever else it says")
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
    let wrong = [text(app: "another.app"), text(version: "0.4.0-beta"), text(page: "http://example.invalid/new"), text(url: "http://example.invalid/a.zip"), text(url: "file:///tmp/a.zip"), text(size: 0), text(size: -1), text(size: 100_000_001), text(sha256: "abc"), text(needs: "new"), "{}", "[]", ""]
    check(wrong.allSatisfy { problem(read(file($0, by: mine))) == .unclear }, "what makes no sense is refused, even when it is signed \(wrong.filter { problem(read(file($0, by: mine))) != .unclear })")
    func link(_ url: String, from address: String) -> String? { (try? read(file(text(url: url), by: mine), from: address).get())?.download?.url.absoluteString }
    check(link("new.zip", from: "https://example.invalid/latest/latest.txt") == "https://example.invalid/latest/new.zip" && link("../v2/new.zip", from: "https://example.invalid/latest/latest.txt") == "https://example.invalid/v2/new.zip", "a link can start from the file itself")
    check(link("new.zip", from: "file:///tmp/a/latest.txt") == "file:///tmp/a/new.zip" && link("file:///tmp/new.zip", from: "https://example.invalid/latest.txt") == nil && link("//other.invalid/new.zip", from: "https://example.invalid/latest.txt") == "https://other.invalid/new.zip", "but it stays on the same kind of connection")
    let none = try? read(good, for: "windows-x64").get(); check(none != nil && none?.download == nil, "a release without a download for this system still counts")
    let d = release!.download!
    check(d.matches(body) && !d.matches(body.dropLast()) && !d.matches(body + Data([0])) && !d.matches(Data(body.reversed())) && !d.matches(Data()), "only the very file that was meant is taken")
    #endif
}
