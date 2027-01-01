// Writes the small signed file that tells installed copies about a new version. Used by package.sh, which builds it together
// with the app's own code for reading that file. So it can see for itself what a copy will make of it.
//
//   sign-update <key file> <list of keys> <list of an older release>
//       only says whether this key may sign, which takes no time
//   sign-update <key file> <zip> <out file> <list of an older release> <what is new, in a few words> [a folder's address, to try it out]
//       with a second line in the words: copies older than that number are told that they shouldn't wait
//
// See docs/releasing.md.
import CryptoKit
import Foundation

func fail(_ why: String) -> Never { FileHandle.standardError.write(Data((why + "\n").utf8)); exit(1) }
func run(_ tool: String, _ arguments: [String]) -> Bool {
    let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments; p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
}
let a = Array(CommandLine.arguments.dropFirst()), files = FileManager.default, site = "https://github.com/ShivaRajBadu/codelurk/releases"
guard [3, 5, 6].contains(a.count) else { fail("See the top of scripts/sign-update/main.swift for how to use it.") }
guard let text = try? String(contentsOfFile: a[0], encoding: .utf8), let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      let key = try? P256.Signing.PrivateKey(rawRepresentation: raw) else { fail("There is no key in that file.") }

/// The first word of each line, as build-app.sh reads it.
func keyList(_ file: String) -> [String] {
    ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n").filter { !$0.hasPrefix("#") && !$0.hasPrefix(" ") }.map { String($0.prefix { $0 != " " }) }
}
/// CryptoKit takes any 64 bytes for a public key, so a wrong letter in one would go unnoticed. Only when it is used does it say so.
func isKey(_ d: Data) -> Bool { (try? P256.KeyAgreement.PrivateKey().sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(rawRepresentation: d))) != nil }
/// Copies only believe the keys that are inside them. Signing with another one, or without a spare one, could leave everybody behind.
func problem(_ list: [String], _ last: [String]) -> String? {
    if list.contains(where: { Data(base64Encoded: $0)?.count == key.rawRepresentation.count }) { return "Resources/update-keys.txt holds a private key. Make a new one, that one isn’t safe any more." }
    let keys = Set(list.compactMap { Data(base64Encoded: $0) }.filter(isKey)), mine = key.publicKey.rawRepresentation
    if list.count < 2 || keys.count != list.count { return "Resources/update-keys.txt needs two different keys, one on each line." }
    if !keys.contains(mine) { return "The app doesn’t know this key." }
    // The first release with a list has none to compare with.
    if !last.isEmpty, !last.contains(mine.base64EncodedString()) { return "Copies of an older release don’t know this key, so they would never update again. Sign with one that they know." }
    return nil
}
if a.count == 3 {
    if let why = problem(keyList(a[1]), keyList(a[2])) { fail(why) }
    exit(0)
}

guard let zip = files.contents(atPath: a[1]), !zip.isEmpty else { fail("There is no download at \(a[1]).") }
let words = a[4].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init), news = words[0], urgentBefore = words.count == 2 ? words[1] : nil
guard (1...Release.maxNews).contains(news.count), !news.contains(where: \.isNewline) else { fail("The second line of VERSION says what is new, in at most \(Release.maxNews) letters.") }

// Unpacked the way an installed copy does it.
let place = files.temporaryDirectory.appendingPathComponent("codelurk-sign-\(getpid())")
func stop(_ why: String) -> Never { try? files.removeItem(at: place); fail(why) }
guard run("/usr/bin/ditto", ["-x", "-k", "--noqtn", a[1], place.path]), let all = try? files.contentsOfDirectory(at: place, includingPropertiesForKeys: nil), all.count == 1, let app = all.first,
      app.pathExtension == "app", run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path]), let contents = Release.sum(of: app) else { stop("There isn’t one whole, signed app in \(a[1]).") }
guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")), let id = info["CFBundleIdentifier"] as? String, let version = info["CFBundleShortVersionString"] as? String,
      let needs = info["LSMinimumSystemVersion"] as? String, let updates = info["CodeLurkUpdates"] as? [String: Any], let list = updates["keys"] as? [String], updates["address"] is String else { stop("That app doesn’t update itself.") }
guard Version(version) != nil else { stop("Copies can’t read the version “\(version)”. It may only have numbers with dots between them.") }
if let urgentBefore, Version(urgentBefore).map({ $0 <= Version(version)! }) != true { stop("The third line of VERSION can only be a number up to \(version). Copies that are older than that are told not to wait.") }
if let why = problem(list, keyList(a[3])) { stop(why) }
// It is the one thing that no later version can repair.
guard a.count == 6 || updates["address"] as? String == "\(site)/latest/download/update.txt" else { stop("That app looks for new versions in the wrong place, so it would never find one.") }

// One entry for each kind of Mac that it has a program for.
let chips = Bundle(url: app)?.executableArchitectures?.map(\.intValue) ?? [], kinds = [NSBundleExecutableArchitectureARM64: "mac-arm64", NSBundleExecutableArchitectureX86_64: "mac-x64"].filter { chips.contains($0.key) }.values
if kinds.isEmpty { stop("There is no program for any Mac in it.") }
// Copies ask it whether it can start before they make room for it.
let program = app.appendingPathComponent("Contents/MacOS/" + (info["CFBundleExecutable"] as? String ?? "?")).path
for kind in kinds where !run("/usr/bin/arch", [kind == "mac-x64" ? "-x86_64" : "-arm64", program, Release.canYouStart]) { stop("It doesn’t start as \(kind). On a Mac with an Apple chip, trying the Intel one needs Rosetta.") }
let address = a.count == 6 ? a[5] : "\(site)/download/v\(version)", today = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: .withFullDate)
var entry: [String: Any] = ["version": version, "date": today, "news": news, "page": "\(site)/tag/v\(version)",
                            "url": address + "/" + (a[1] as NSString).lastPathComponent, "size": zip.count, "sha256": Release.sum(zip), "contents": contents, "needs": needs]
entry["urgentBefore"] = urgentBefore
let body = try JSONSerialization.data(withJSONObject: ["app": id, "files": Dictionary(uniqueKeysWithValues: kinds.map { ($0, entry) })], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
let signed = Data((try key.signature(for: body).rawRepresentation.base64EncodedString() + "\n").utf8) + body

for kind in kinds {
    guard let r = try? Release(signed, from: URL(string: address + "/update.txt")!, for: kind, app: id, keys: list.compactMap { Data(base64Encoded: $0) }),
          r.version == Version(version), r.matches(zip), r.contents == contents, r.needs == Version(needs), r.news == news, r.date == today, r.urgentBefore == urgentBefore.flatMap(Version.init) else { stop("Copies wouldn’t take this release.") }
}
try signed.write(to: URL(fileURLWithPath: a[2]))
try? files.removeItem(at: place)
print("Signed \(version) for installed copies on \(kinds.sorted().joined(separator: " and "))" + (urgentBefore.map { ". Those older than \($0) are told not to wait" } ?? ""))
