// Writes the small signed file that tells installed copies about a new version. Used by package.sh.
//
//   swift scripts/sign-update.swift --new-key <file>                    makes a key, and prints the public half of it
//   swift scripts/sign-update.swift <key file> <app> <zip> <out file>   writes the file for this app, packed in this zip
//                                                                       (and then a folder's address, to try it out from there)
//
// Whoever has the key can put any program on the Mac of everyone who uses the app. It is never printed, and never belongs
// into the repository. See docs/releasing.md.
import CryptoKit
import Foundation

func fail(_ why: String) -> Never { FileHandle.standardError.write(Data((why + "\n").utf8)); exit(1) }
let a = Array(CommandLine.arguments.dropFirst()), site = "https://github.com/ShivaRajBadu/codelurk/releases"

if a.count == 2, a[0] == "--new-key" {
    let key = Curve25519.Signing.PrivateKey(), text = key.rawRepresentation.base64EncodedString() + "\n"
    // Never over an existing one, and never readable for others, not even for a moment.
    let fd = open(a[1], O_WRONLY | O_CREAT | O_EXCL, 0o600)
    if fd < 0 { fail("There is already a file at \(a[1]), or it can’t be made.") }
    FileHandle(fileDescriptor: fd, closeOnDealloc: true).write(Data(text.utf8))
    print(key.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}
guard (4...5).contains(a.count) else { fail("See the top of this file for how to use it.") }
guard let text = try? String(contentsOfFile: a[0], encoding: .utf8), let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { fail("There is no key at \(a[0]).") }
guard let info = NSDictionary(contentsOfFile: a[1] + "/Contents/Info.plist"), let id = info["CFBundleIdentifier"] as? String, let version = info["CFBundleShortVersionString"] as? String,
      let needs = info["LSMinimumSystemVersion"] as? String, let updates = info["CodeLurkUpdates"] as? [String: Any], let keys = updates["keys"] as? [String] else { fail("\(a[1]) isn’t an app that updates itself.") }
// The app only believes the keys that are inside it, so signing with another one would leave everybody behind.
guard keys.contains(key.publicKey.rawRepresentation.base64EncodedString()) else { fail("The app doesn’t know this key.") }
guard let zip = FileManager.default.contents(atPath: a[2]), !zip.isEmpty else { fail("There is no download at \(a[2]).") }

let download: [String: Any] = ["url": (a.count == 5 ? a[4] : "\(site)/download/v\(version)") + "/" + (a[2] as NSString).lastPathComponent, "size": zip.count, "sha256": SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined(), "needs": needs]
let all: [String: Any] = ["app": id, "version": version, "page": "\(site)/tag/v\(version)", "files": ["mac": download]]
let body = try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
let signature = try key.signature(for: body)
guard key.publicKey.isValidSignature(signature, for: body) else { fail("Signing didn’t work.") }
try (Data((signature.base64EncodedString() + "\n").utf8) + body).write(to: URL(fileURLWithPath: a[3]))
print("Signed \(version) for installed copies")
