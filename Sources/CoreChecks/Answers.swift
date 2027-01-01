import Foundation
@testable import ReaderCore

/// Every answer arrives on the queue that the window names, whatever thread found it.
func checkAnswers() {
    let home = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/codelurk-answers-\(getpid())", folder = home + "/project", usual = (Answers.queue, FolderMemory.place)
    let queue = DispatchQueue(label: "window"), isHere = DispatchSpecificKey<Bool>(), lock = NSLock()
    queue.setSpecific(key: isHere, value: true)
    Answers.queue = queue
    FolderMemory.place = home + "/kept"
    defer { Answers.queue = usual.0; FolderMemory.place = usual.1; try? FileManager.default.removeItem(atPath: home) }
    var came: [String: Bool] = [:]
    func note(_ what: String) { let right = DispatchQueue.getSpecific(key: isHere) ?? false; lock.lock(); came[what] = right && came[what] ?? true; lock.unlock() }
    func wait(_ what: String, line: Int = #line) { until(line: line) { lock.lock(); defer { lock.unlock() }; return came[what] != nil } }
    sh("/", "mkdir -p '\(folder)' && cd '\(folder)' && git init -q")
    put(folder + "/a.js", "function load() {}\n")
    for name in ["first time", "again"] {
        let w = Workspace(root: folder, remembers: true)
        w.onChange = { _, _ in note("change, \(name)") }
        w.onGitChange = { note("git") }
        w.onReturn = { _ in note("return") }
        w.onTrouble = { _ in note("trouble") }
        w.files { _, _ in note("files early, \(name)"); w.files { _, _ in note("files soon, \(name)") } }
        w.start { note("start, \(name)"); w.files { _, _ in note("files, \(name)") } }
        for what in ["files early", "files soon", "start", "files"] { wait("\(what), \(name)") }
        put(folder + "/a.js", "function load() {}\n// \(name)\n")
        wait("change, \(name)")
        if name == "again" {
            wait("return")
            sh(folder, "git add -A && git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm one")
            wait("git")
            w.markChangeRead("a.js", line: 1, isOld: false, shown: Data("function load() {}\n// again\n".utf8), ignoringSpaces: false) { _ in note("mark") }
            wait("mark")
            FileSearch().start(root: folder, files: ["a.js"], query: "load") { _, _ in note("search") }
            FileSearch().definitions(root: folder, files: ["a.js"], name: "load") { _, _ in note("definitions") }
            wait("search"); wait("definitions")
            rename(folder, folder + " moved")
            wait("trouble")
        }
        w.stop(wait: true)
    }
    queue.sync {}
    let wrong = came.filter { !$0.value }.keys.sorted()
    check(wrong.isEmpty && came.count == 16, "answers of \(came.count) kinds arrive on the queue that was asked for \(wrong)")
}
