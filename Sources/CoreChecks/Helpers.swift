import Foundation
@testable import ReaderCore

func put(_ path: String, _ text: String, append: Bool = false) { try! (((append ? try? String(contentsOfFile: path, encoding: .utf8) : nil) ?? "") + text).write(toFile: path, atomically: true, encoding: .utf8) }
/// Runs a script in a folder, and gives back what it printed, even if something in it failed.
@discardableResult func sh(_ d: String, _ command: String) -> String { String(decoding: Program.run("/bin/sh", ["-c", "cd \"$0\" || exit\n" + command + "\nexit 0", d]) ?? Data(), as: UTF8.self) }
/// Seconds that stand still while the computer sleeps, so that a nap isn't taken for a check that hangs.
var awake: Double { ProcessInfo.processInfo.systemUptime }
/// Lets the engine work for a while. Its answers only arrive meanwhile, on whatever queue that is. So nothing changes while it is looked at.
func settle(_ s: Double) {
    guard let otherQueue else { RunLoop.main.run(until: Date().addingTimeInterval(s)); return }
    otherQueue.resume()
    usleep(UInt32(s * 1e6))
    otherQueue.sync { otherQueue.suspend() }
}
/// Makes the answers arrive away from the main queue, as for a window that doesn't live there.
func answerElsewhere() { let q = DispatchQueue(label: "answers"); q.suspend(); Answers.queue = q; otherQueue = q }
private var otherQueue: DispatchQueue?
/// Waits up to 20 seconds, and says where if that wasn't enough. What fails after that is mostly only a consequence.
@discardableResult func until(file: String = #fileID, line: Int = #line, column: Int = #column, _ c: () -> Bool) -> Bool {
    let end = awake + 20
    while !c(), awake < end { settle(0.005) }
    if c() { return true }
    print("      waited in vain at \(file.split(separator: "/").last ?? ""):\(line):\(column)")
    return false
}
/// Where the copies of open folders are.
let sessions = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("CodeLurk/sessions").path

/// Each coloured piece of some code, such as "keyword:let".
func kinds(_ code: String, _ file: String) -> [String] {
    let t = SourceText(code)
    return Highlighter.tokens(t, Language.forFile(file)!).map {
        "\($0.kind):" + String(decoding: t.units[Int($0.start)..<Int($0.start + $0.length)], as: UTF16.self)
    }
}
/// Where files to search are put. Made and removed by the checks that need it.
let sdir = NSTemporaryDirectory() + "codelurk-search-\(getpid())"
func find(_ query: String, _ files: [String: Data]) -> [SearchMatch] {
    for (n, d) in files { FileManager.default.createFile(atPath: sdir + "/" + n, contents: d) }
    var result: [SearchMatch]?
    FileSearch().start(root: sdir, files: files.keys.sorted(), query: query) { m, done in if done { result = m } }
    let end = awake + 10
    while result == nil, awake < end { settle(0.002) }
    return result ?? []
}
func marked(_ m: SearchMatch) -> String { String(decoding: Array(m.preview.utf16)[m.highlight], as: UTF16.self) }

// Repositories made to start a program when looked at. Each is first shown to work on plain git, so the check means something.
func trap(_ name: String, folder: String = "", plain: [String], ours: (String) -> Void, _ make: (_ repo: String, _ mark: String) -> Void) {
    let repo = NSTemporaryDirectory() + "codelurk-trap-\(getpid())", mark = repo + ".mark", place = repo + folder
    try! FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
    func g(_ a: [String], in d: String) { _ = Program.run("/usr/bin/git", ["-C", d, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false"] + a) }
    for a in [["init", "-q"], ["commit", "-q", "--allow-empty", "-m", "start"]] { g(a, in: repo) }
    make(repo, mark)
    g(plain, in: place)
    let works = FileManager.default.fileExists(atPath: mark)
    unlink(mark)
    ours(place)
    check(works && !FileManager.default.fileExists(atPath: mark), "\(name) can’t start a program" + (works ? "" : " (the trap itself doesn’t work)"))
    unlink(mark)
    try? FileManager.default.removeItem(atPath: repo)
}
