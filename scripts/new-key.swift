// Makes a key that can sign new versions, and prints the public half of it: swift scripts/new-key.swift <file>
// A key that is in that file already stays there, and its public half is printed again.
//
// Whoever has the key can put any program on the Mac of everyone who uses the app. It is never printed, and must never end up
// in the repository. See docs/releasing.md.
import CryptoKit
import Foundation

func fail(_ why: String) -> Never { FileHandle.standardError.write(Data((why + "\n").utf8)); exit(1) }
guard CommandLine.arguments.count == 2 else { fail("Say in which file to put it, such as ~/.codelurk-release/main.key") }
let file = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
if FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path + "/.git") || file.path.hasPrefix(FileManager.default.currentDirectoryPath + "/") { fail("Not in here, where it could be published by accident.") }
func show(_ key: P256.Signing.PrivateKey) { print(key.publicKey.rawRepresentation.base64EncodedString()) }
if let there = try? String(contentsOf: file, encoding: .utf8) {
    guard let raw = Data(base64Encoded: there.trimmingCharacters(in: .whitespacesAndNewlines)), let key = try? P256.Signing.PrivateKey(rawRepresentation: raw) else { fail("What is in \(file.path) isn’t a key.") }
    FileHandle.standardError.write(Data("There was a key already. This is its public half:\n".utf8))
    show(key)
    exit(0)
}
let key = P256.Signing.PrivateKey(), text = key.rawRepresentation.base64EncodedString() + "\n"
// Never over an existing one, and never readable for others, not even for a moment.
let fd = open(file.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
if fd < 0 { fail("There is already something at \(file.path), or it can’t be made.") }
FileHandle(fileDescriptor: fd, closeOnDealloc: true).write(Data(text.utf8))
show(key)
