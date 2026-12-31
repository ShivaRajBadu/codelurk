// Writes the small signed file that tells installed copies about a new version. Used by package.sh, which builds it together
// with the app's own code for reading that file. So it can see for itself what a copy will make of it.
//
//   sign-update <key file> <zip> <out file> <file with the keys of the last release> [a folder's address, to try it out]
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
guard (4...5).contains(a.count) else { fail("See the top of scripts/sign-update/main.swift for how to use it.") }
guard let text = try? String(contentsOfFile: a[0], encoding: .utf8), let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { fail("There is no key in that file.") }
guard let zip = files.contents(atPath: a[1]), !zip.isEmpty else { fail("There is no download at \(a[1]).") }

// Unpacked the way an installed copy does it.
let place = files.temporaryDirectory.appendingPathComponent("codelurk-sign-\(getpid())")
func stop(_ why: String) -> Never { try? files.removeItem(at: place); fail(why) }
guard run("/usr/bin/ditto", ["-x", "-k", "--noqtn", a[1], place.path]), let all = try? files.contentsOfDirectory(at: place, includingPropertiesForKeys: nil), all.count == 1, let app = all.first,
      app.pathExtension == "app", run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path]), let contents = Release.sum(of: app) else { stop("There isn’t one whole, signed app in \(a[1]).") }
guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")), let id = info["CFBundleIdentifier"] as? String, let version = info["CFBundleShortVersionString"] as? String,
      let needs = info["LSMinimumSystemVersion"] as? String, let updates = info["CodeLurkUpdates"] as? [String: Any], let list = updates["keys"] as? [String], updates["address"] is String else { stop("That app doesn’t update itself.") }
guard Version(version) != nil else { stop("Copies can’t read the version “\(version)”. It may only have numbers with dots between them.") }

// Copies only believe the keys that are inside them. Signing with another one, or without a spare one, could leave everybody behind.
let keys = list.compactMap { Data(base64Encoded: $0) }.filter { $0.count == 32 && (try? Curve25519.Signing.PublicKey(rawRepresentation: $0)) != nil }
guard list.count > 1, keys.count == list.count, Set(keys).count == keys.count else { stop("Resources/update-keys.txt needs two different keys, one on each line.") }
guard !keys.contains(key.rawRepresentation) else { stop("Resources/update-keys.txt holds a private key. Make a new one, that one isn’t safe any more.") }
let mine = key.publicKey.rawRepresentation
guard keys.contains(mine) else { stop("The app doesn’t know this key.") }
// The first release with a list has none to compare with.
if let last = try? String(contentsOfFile: a[3], encoding: .utf8), !last.isEmpty, !last.split(separator: "\n").contains(where: { $0.split(separator: " ").first.map(String.init) == mine.base64EncodedString() }) {
    stop("Copies of the last release don’t know this key, so they would never update again. Sign with the spare key.")
}

// One entry for each kind of Mac that it has a program for.
let chips = Bundle(url: app)?.executableArchitectures?.map(\.intValue) ?? [], kinds = [NSBundleExecutableArchitectureARM64: "mac-arm64", NSBundleExecutableArchitectureX86_64: "mac-x64"].filter { chips.contains($0.key) }.values
if kinds.isEmpty { stop("There is no program for any Mac in it.") }
// Copies ask it whether it can start before they make room for it.
let program = app.appendingPathComponent("Contents/MacOS/" + (info["CFBundleExecutable"] as? String ?? "?")).path
for kind in kinds where !run("/usr/bin/arch", [kind == "mac-x64" ? "-x86_64" : "-arm64", program, Release.canYouStart]) { stop("It doesn’t start as \(kind). On a Mac with an Apple chip, trying the Intel one needs Rosetta.") }
let address = a.count == 5 ? a[4] : "\(site)/download/v\(version)"
let download: [String: Any] = ["url": address + "/" + (a[1] as NSString).lastPathComponent, "size": zip.count, "sha256": Release.sum(zip), "contents": contents, "needs": needs]
let entry: [String: Any] = ["app": id, "version": version, "page": "\(site)/tag/v\(version)", "files": Dictionary(uniqueKeysWithValues: kinds.map { ($0, download) })]
let body = try JSONSerialization.data(withJSONObject: entry, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
let signed = Data((try key.signature(for: body).base64EncodedString() + "\n").utf8) + body

for kind in kinds {
    guard let r = try? Release(signed, from: URL(string: address + "/update.txt")!, for: kind, app: id, keys: keys), r.version == Version(version), let d = r.download, d.matches(zip), d.contents == contents, d.needs == Version(needs)
    else { stop("Copies wouldn’t take this release.") }
}
try signed.write(to: URL(fileURLWithPath: a[2]))
try? files.removeItem(at: place)
print("Signed \(version) for installed copies on \(kinds.sorted().joined(separator: " and "))")
