import Foundation
import ReaderCore

/// The line for Terminal that gets CodeLurk. It runs where nothing of ours is yet, so it must never leave anyone with less than before.
func checkInstalling() {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path, home = dir + "/installing", usual = "${1:-/Applications}"
    func read(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }
    let real = read(repo + "/install.sh"), address = "https://raw.githubusercontent.com/ShivaRajBadu/codelurk/main/install.sh"
    check(read(repo + "/README.md").contains("curl -fsSL \(address) | sh\n") && real.contains("curl -fsSL \(address) | sh\n"), "the README and the script name the same line")
    // Everything in here happens in the test folder, and never in the Applications of this Mac.
    guard real.components(separatedBy: usual).count == 2, real.components(separatedBy: "/Applications").count == 3 else { check(false, "the script only knows one Applications, and one for a single person"); return }
    let all = home + "/Applications for all", own = home + "/Applications", apps = home + "/My Apps", text = real.replacingOccurrences(of: usual, with: "${1:-\(all)}")
    for f in ["site", "stubs", "tmp", "Applications for all"] { try! fm.createDirectory(atPath: home + "/" + f, withIntermediateDirectories: true) }

    // It gets what is in the folder "site", and only notes what it would open.
    let stubs = ["curl": #"echo "$4" >> "$HOME/asked"; cp "$HOME/site/$(basename "$4")" "$3" 2> /dev/null"#, "open": #"echo "$1" >> "$HOME/opened""#, "pgrep": #"[ -n "${OPEN:-}" ]"#, "sw_vers": #"echo "${SYSTEM:-26.6.2}""#,
                 "uname": #"echo "${KIND:-Darwin}""#, "sysctl": #"[ -z "${INTEL:-}" ] && echo 1"#, "mv": #"case "$1" in */new/CodeLurk.app) eval "${BREAK:-}" ;; esac; exec /bin/mv "$@""#]
    for (name, does) in stubs { let path = home + "/stubs/" + name; try! "#!/bin/sh\n\(does)\n".write(toFile: path, atomically: true, encoding: .utf8); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }
    func make(_ version: String, at app: String, id: String = "test.installed") {
        try? fm.removeItem(atPath: app); try! fm.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true); try! fm.createDirectory(atPath: app + "/Contents/Resources", withIntermediateDirectories: true)
        try! PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundleExecutable": "Made", "CFBundlePackageType": "APPL"], format: .xml, options: 0).write(to: URL(fileURLWithPath: app + "/Contents/Info.plist"))
        try! fm.copyItem(atPath: "/usr/bin/true", toPath: app + "/Contents/MacOS/Made"); try! version.write(toFile: app + "/Contents/Resources/words.txt", atomically: true, encoding: .utf8); run("/usr/bin/codesign", ["--force", "--sign", "-", app])
    }
    func publish(needs: String = "13.0", sum: String? = nil, then change: (String) -> Void = { _ in }) {
        var files: [String] = []
        for (kind, version) in [("mac-arm64", "1.10"), ("mac-x64", "1.9")] {
            let app = home + "/made/CodeLurk.app", zip = home + "/site/\(version).zip"; make(version, at: app); change(app); try? fm.removeItem(atPath: zip); run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app, zip])
            files.append(#""\#(kind)":{"version":"\#(version)","needs":"\#(needs)","size":3221602,"sha256":"\#(sum ?? Release.sum(fm.contents(atPath: zip)!))","url":"https://example.invalid/\#(version).zip"}"#)
        }
        try! "a signature\n{\"app\":\"test.installed\",\"files\":{\(files.joined(separator: ","))}}".write(toFile: home + "/site/update.txt", atomically: true, encoding: .utf8)
    }
    func install(_ more: [String: String] = [:], in folder: String? = apps, with shell: String = "sh", _ script: String? = nil) -> (isOk: Bool, text: String) {
        for f in ["asked", "opened"] { try? fm.removeItem(atPath: home + "/" + f) }
        try! (script ?? text).write(toFile: home + "/line", atomically: true, encoding: .utf8)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "cat line | \(shell) -s -- \(folder.map { "'\($0)'" } ?? "") 2>&1"]; p.currentDirectoryURL = URL(fileURLWithPath: home)
        p.environment = ["HOME": home, "PATH": home + "/stubs:/usr/bin:/bin", "TMPDIR": home + "/tmp"].merging(more) { $1 }
        let said = String(decoding: try! p.output(), as: UTF8.self); return (p.terminationStatus == 0, said)
    }
    func version(_ folder: String = apps) -> String { read(folder + "/CodeLurk.app/Contents/Resources/words.txt") }
    func isClean() -> Bool { (try! fm.contentsOfDirectory(atPath: home + "/tmp")).isEmpty }

    publish()
    for shell in ["sh", "dash", "zsh"] {
        try? fm.removeItem(atPath: apps); let new = install(with: shell)
        check(new.isOk && version() == "1.10" && read(home + "/opened") == apps + "/CodeLurk.app\n" && new.text.contains("1.10 (3.2 MB)") && isClean(), "\(shell) gets the newest one, puts it where it should be, and opens it \(new.isOk ? "" : new.text)")
    }
    check(read(home + "/asked") == "https://github.com/ShivaRajBadu/codelurk/releases/latest/download/update.txt\nhttps://example.invalid/1.10.zip\n", "it asks for two files and nothing else")
    check(install(["INTEL": "yes"]).isOk && version() == "1.9" && install().isOk && version() == "1.10" && isClean(), "a Mac with an Intel chip gets its own, and the one that was there makes room")
    check(install(in: nil).isOk && version(all) == "1.10" && !fm.fileExists(atPath: own), "without a name, it goes to Applications")
    try! fm.removeItem(atPath: all + "/CodeLurk.app"); chmod(all, 0o555); check(install(in: nil).isOk && version(own) == "1.10" && version(all) == "", "or to your own, if you may not put anything there"); chmod(all, 0o755)

    // Everything that can go wrong
    func stays(_ name: String, _ tries: [(isOk: Bool, text: String)], _ word: String) { check(tries.allSatisfy { !$0.isOk && $0.text.contains(word) } && version() == "1" && read(home + "/opened").isEmpty && isClean(), "\(name) (\(tries.last!.text.split(separator: "\n").last ?? ""))") }
    make("1", at: apps + "/CodeLurk.app")
    stays("one that is open stays", [install(["OPEN": "yes"])], "Quit it"); check(read(home + "/asked").isEmpty, "and nothing is fetched")
    stays("it stops where there is no Mac", [install(["KIND": "Linux"])], "isn't a Mac"); stays("or too old a macOS", ["12.7.6", "11", "10.15"].map { install(["SYSTEM": $0]) }, "macOS 13")
    publish(needs: "14.2"); stays("or one that is too old for the newest version", ["14.1", "13.6.9", "14"].map { install(["SYSTEM": $0]) }, "needs macOS 14.2")
    check(["14.2", "14.10", "15.0"].allSatisfy { install(["SYSTEM": $0]).isOk }, "a newer one will do"); publish(); make("1", at: apps + "/CodeLurk.app")
    stays("when it can’t be put there, the old one comes back", [install(["BREAK": "exit 1"])], "can be put"); stays("as when it is stopped in the middle", [install(["BREAK": "kill -TERM $PPID; exit 1"]), install(["BREAK": "kill -INT $PPID; exit 1"])], "1.10")
    chmod(apps, 0o555); let locked = install(); chmod(apps, 0o755); stays("a locked folder stays as it is", [locked], "can’t be replaced".replacingOccurrences(of: "’", with: "'"))
    let list = read(home + "/site/update.txt")
    for (what, wrong) in [("nothing", ""), ("a page", "<!DOCTYPE html>\n<html></html>"), ("half of it", String(list.prefix(90))), ("nothing for this chip", list.replacingOccurrences(of: "mac-arm64", with: "mac-arm128"))] {
        try! wrong.write(toFile: home + "/site/update.txt", atomically: true, encoding: .utf8); stays("a list with \(what) changes nothing", [install()], "no sense")
    }
    try! fm.removeItem(atPath: home + "/site/update.txt"); stays("nor does none at all", [install()], "didn't come")
    publish(); try! fm.removeItem(atPath: home + "/site/1.10.zip"); stays("nor a download that doesn’t come", [install()], "didn't come")
    publish(sum: String(repeating: "0", count: 64)); stays("nor one that isn’t what was published", [install()], "isn't what we published")
    publish { try! "x".write(toFile: $0 + "/Contents/Resources/words.txt", atomically: true, encoding: .utf8) }; stays("nor an app that was changed after it was signed", [install()], "isn't whole")
    publish(); make("1", at: apps + "/CodeLurk.app", id: "some.other.app"); stays("another app with the same name isn’t touched", [install()], "something else")
    try! fm.removeItem(atPath: apps + "/CodeLurk.app"); write("installing/My Apps/CodeLurk.app", "mine"); let mine = install(); check(!mine.isOk && read(apps + "/CodeLurk.app") == "mine", "nor is a file with that name"); try! fm.removeItem(atPath: apps + "/CodeLurk.app")

    // A connection that ends early leaves a part of the script. A shell would do what came.
    let cuts = Array(0..<text.count).filter { $0 % 97 == 0 || $0 > text.count - 20 }, begun = cuts.filter { n in _ = install([:], String(text.prefix(n))); return !read(home + "/asked").isEmpty || fm.fileExists(atPath: apps + "/CodeLurk.app") }
    check(begun.allSatisfy { $0 == text.count - 1 } && isClean(), "a part of the script does nothing \(begun)")
    try? fm.removeItem(atPath: dir)
}
