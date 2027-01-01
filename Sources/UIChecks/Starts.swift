import AppKit
import ReaderCore
@testable import ReaderUI

/// Starts that ended without a word, and how careful the next one is.
func checkStarts() {
    let app = URL(fileURLWithPath: "/Applications/Code Lurk.app"), other = URL(fileURLWithPath: "/Applications/Other.app"), end = Notification(name: NSApplication.willTerminateNotification)
    func lines() -> [String] { ((try? String(contentsOfFile: Starts.file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    Starts.end(); Starts.begin(app); check(Starts.bad == 0 && Starts.early == 0 && lines() == ["\(getpid()) began \(app.path)"], "the first start writes down that it began \(lines())")
    Starts.ran(app); check(lines().last == "\(getpid()) ran \(app.path)", "and later that it ran for a while"); Starts.end(); check(lines().isEmpty, "quitting as usual leaves nothing")
    for (isLate, bad, early) in [([false], 1, 1), ([false, false], 2, 2), ([true, true], 2, 0), ([false, true], 2, 0), ([true, false], 2, 1), ([true, false, false], 3, 2)] { crashes(isLate, of: app); check(Starts.bad == bad && Starts.early == early, "crashes are counted, and how many of the last ones came soon (\(isLate.map { $0 ? "late" : "soon" }.joined(separator: ", "))): \(Starts.bad), \(Starts.early)") }
    crashes([false, false], of: other); Starts.begin(app); check(Starts.bad == 0, "another copy of the app counts for itself"); Starts.begin(other); check(Starts.bad == 2, "and keeps its own count"); Starts.end(); Starts.begin(app); Starts.begin(app); check(Starts.bad == 0, "one that is still running hasn’t crashed")
    try! "hello\n\n1 2\nx began \(app.path)\n".write(toFile: Starts.file, atomically: true, encoding: .utf8); Starts.begin(app); check(Starts.bad == 0, "nonsense in there doesn’t matter")
    try! String(repeating: "1 began /x\n", count: 101).write(toFile: Starts.file, atomically: true, encoding: .utf8); Starts.begin(app); check(lines().count == 1, "nor does it grow for ever")
    let file = Starts.file; write("starts-here", "x"); Starts.file = dir + "/starts-here/none"; Starts.begin(app); check(Starts.bad == 0, "if it can’t be written, nothing is counted"); Starts.end(); Starts.file = file

    // Every start and every quit takes part in this
    Starts.end(); Starts.begin(); let d = AppDelegate(); d.goOn(nil, after: 0.02); wait("a start that went well says so after a while") { lines().last?.hasSuffix(" ran \(Bundle.main.bundleURL.resolvingSymlinksInPath().path)") == true }
    d.applicationWillTerminate(end); check(lines().isEmpty, "and quitting as usual ends it, also at the door, before anything is open")

    // Careful, without the folders from the last time
    for p in ["one", "two"] { write("\(p)/a.txt", "a\n") }
    let all = ["one", "two"].map { String(cString: realpath(dir + "/" + $0, nil)) }, saw = Settings.sawTour.value; Settings.sawTour.value = false; defer { Settings.sawTour.value = saw; Settings.openFolders.value = []; Settings.recentFolders.value = []; try? fm.removeItem(atPath: dir) }
    func start(_ isCareful: Bool, _ body: (AppDelegate) -> Void) { let d = AppDelegate(); Settings.openFolders.value = all; d.openWhatWasOpen(isCareful: isCareful); for r in d.readers { r.window!.orderBack(nil) }; body(d); d.applicationWillTerminate(end); for r in d.readers { r.onClose = nil; r.window!.close() } }
    start(false) { d in check(d.readers.map { $0.workspace?.root } == all && d.readers.allSatisfy { $0.news == nil }, "usually the folders from the last time open again") }
    start(true) { d in
        let r = d.readers[0]; var pages: [URL] = []; r.openExternally = { pages.append($0) }; check(d.readers.count == 1 && r.workspace == nil && r.tour == nil && Settings.openFolders.value.isEmpty && Set(Settings.recentFolders.value) == Set(all), "after two crashes in a row they stay closed, but are still in the menu")
        check(r.news?.card.title.stringValue == "I fell over. Twice." && r.news!.card.text.stringValue.contains("File > Open Recent"), "and it says so"); checkCard(r, "careful"); r.news!.card.skip.performClick(nil); check(pages.map(\.absoluteString) == ["https://github.com/ShivaRajBadu/codelurk/issues"] && r.news!.card.superview != nil, "with a way to tell us")
        Settings.updatesItself.value = ""; Settings.timesAsked.value = 0; d.startUpdater(Updater.World(app: app, id: "x", version: Version("1")!, address: URL(string: "https://example.invalid")!, keys: [])); check(r.news!.card.title.stringValue == "I fell over. Twice." && Settings.timesAsked.value == 0, "the question about updates waits for another day"); d.updater = nil
    }
    let fresh = AppDelegate(); Settings.openFolders.value = []; Settings.recentFolders.value = []; fresh.openWhatWasOpen(isCareful: true); let r = fresh.readers[0]; r.window!.orderBack(nil); check(r.tour == nil && r.news?.card.text.stringValue == "If it happens again, we’d like to know.", "if it was the tour, that one stays away as well"); r.onClose = nil; r.window!.close()
}
