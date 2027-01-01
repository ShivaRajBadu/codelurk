import Foundation
@testable import ReaderCore

/// Many tools save into a new file and rename it. That file must never be listed, and real new files still must.
func checkSaving() {
    let d = NSTemporaryDirectory() + "codelurk-saving-\(getpid())", fm = FileManager.default
    try! fm.createDirectory(atPath: d, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: d) }
    func put(_ name: String, _ text: String) { try! text.write(toFile: d + "/" + name, atomically: false, encoding: .utf8) }
    func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func until(_ name: String, _ ok: () -> Bool) { let end = awake + 20; while !ok(), awake < end { spin(0.02) }; check(ok(), name) }
    put("a.txt", "one\n"); put("old.txt", (0..<50).map { "line \($0)\n" }.joined())
    let w = Workspace(root: d)
    var now: [String: Change] = [:], seen: Set<String> = [], ready = false
    w.onChange = { c, _ in now = c; seen.formUnion(c.keys) }
    w.start { ready = true }
    until("the folder for saving is ready") { ready }
    spin(0.5)
    for i in 0..<5 {
        put("a.txt.tmp.\(i)", "edit \(i)\n"); spin(0.08); rename(d + "/a.txt.tmp.\(i)", d + "/a.txt"); spin(0.4)
    }
    until("an edit saved by way of another file is listed") { now["a.txt"]?.kind == .modified }
    check(seen == ["a.txt"], "and the other file never is \(seen.sorted())")
    put("new.txt", "new\n"); until("a new file that stays is listed") { now["new.txt"]?.kind == .added }
    w.markAllRead(); until("everything is read") { now.isEmpty }
    put("late.txt", "x\n"); w.queue.async { w.handle([(w.root + "/late.txt", .created)]) }; w.markAllRead(); until("a file made just before that is still announced") { now["late.txt"]?.kind == .added }
    rename(d + "/old.txt", d + "/moved.txt"); until("a moved file is known at once") { now["moved.txt"]?.movedFrom == "old.txt" }
    w.stop(wait: true)
}
