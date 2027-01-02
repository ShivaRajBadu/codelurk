import AppKit
import ReaderCore
@testable import ReaderUI

// Shared by every part. Each part drives the real window against real files, and has its own file and folder.
let arguments = CommandLine.arguments.dropFirst()
/// Where to save screenshots, if wanted.
let shots = arguments.first { !$0.hasPrefix("--") }
var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok    \(name)" : "FAIL  \(name)"); if !ok { failures += 1 } }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
/// Waits for something to become true, and checks that it did if it has a name. Returns the milliseconds it took.
@discardableResult
func wait(_ name: String?, timeout: Double = 20, _ cond: () -> Bool) -> Double {
    // This clock stands still while the Mac sleeps, so that a nap isn't taken for a check that hangs.
    let start = ProcessInfo.processInfo.systemUptime
    while !cond(), ProcessInfo.processInfo.systemUptime - start < timeout { spin(0.005) }
    if let name { check(cond(), name) }
    return (ProcessInfo.processInfo.systemUptime - start) * 1000
}
let fm = FileManager.default
let dir = NSTemporaryDirectory() + "codelurk-ui-\(getpid())"
func write(_ p: String, _ s: String) {
    let full = dir + "/" + p
    try! fm.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! s.write(toFile: full, atomically: true, encoding: .utf8)
}

/// Settings kept in memory only, so a test run leaves nothing in the person's Library.
final class TestSettings: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
}

/// Keeps test windows on the Mac's first desktop, so they never show up where the person is working. Does the same as
/// “Assign To: This Desktop” in the Dock, for which there is no official call.
private func stayOnFirstDesktop() {
    let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    func call<T>(_ name: String, as type: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: type) } }
    guard let connection = call("SLSMainConnectionID", as: (@convention(c) () -> UInt32).self)?(),
          let displays = call("SLSCopyManagedDisplaySpaces", as: (@convention(c) (UInt32) -> Unmanaged<CFArray>?).self)?(connection)?.takeRetainedValue() as? [[String: Any]],
          let first = (displays.first?["Spaces"] as? [[String: Any]])?.first(where: { $0["type"] as? Int == 0 })?["id64"] as? UInt64,
          call("SLSProcessAssignToSpace", as: (@convention(c) (UInt32, pid_t, UInt64) -> Int32).self)?(connection, getpid(), first) == 0
    else { print("FAIL  The test windows can’t be kept on the first desktop, so nothing was run."); exit(1) }
}

/// Hands out the events that a check has posted just as they were. On their way through the system they lose their window while the Mac is
/// locked, and then a click ends somewhere else.
final class TestApp: NSApplication {
    private var posted: [NSEvent] = []
    override func postEvent(_ e: NSEvent, atStart: Bool) { posted.insert(e, at: atStart ? 0 : posted.count) }
    override func nextEvent(matching mask: NSEvent.EventTypeMask, until end: Date?, inMode mode: RunLoop.Mode, dequeue: Bool) -> NSEvent? {
        guard let i = posted.firstIndex(where: { mask.contains(NSEvent.EventTypeMask(type: $0.type)) }) else { return super.nextEvent(matching: mask, until: end, inMode: mode, dequeue: dequeue) }
        return dequeue ? posted.remove(at: i) : posted[i]
    }
}

let app: NSApplication = {
    let a = TestApp.shared
    stayOnFirstDesktop()
    // In the background: no Dock icon, and never in front of what the person is doing.
    a.setActivationPolicy(.accessory)
    a.mainMenu = MainMenu.make()
    return a
}()
let reader: ReaderWindow = {
    _ = app
    Settings.store = TestSettings()
    Settings.keepReviews()
    WayBack.place = dir + "/before"
    Handed.begin()
    Starts.file = dir + "/starts"
    let r = ReaderWindow()
    r.window!.orderBack(nil)
    r.pasteboard = board
    return r
}()
let window = reader.window!
let code = reader.code, text = code.textView
/// What the desk of a window knows and does, in fewer words.
extension ReaderWindow {
    var workspace: Workspace? { desk.workspace }
    var current: String? { desk.current }
    var isLoading: Bool { desk.isLoading }
    var tabs: [Tab] { desk.tabs }
    var crumbs: [String] { desk.crumbs }
    var previewChoice: [String: Bool] { get { desk.previewChoice } set { desk.previewChoice = newValue } }
    var changes: [String: Change] { desk.changes }
    var unread: [String: Change] { desk.unread }
    var shownChange: Change? { desk.shownChange }
    var comparison: Comparison { desk.comparison }
    var isOneCommit: Bool { desk.isOneCommit }
    var isCheckingGit: Bool { desk.isCheckingGit }
    var lineJob: Git.Job? { desk.lineJob }
    var review: [AgentNote] { desk.review }
    func open(_ rel: String, position: Sheet.Position? = nil) { desk.open(rel, position: position) }
    func openOnDisk(_ rel: String, line: Int32, text: String) { desk.openOnDisk(rel, line: line, text: text) }
    func showNothing() { desk.showNothing() }
    func reload() { desk.reload() }
    func keep(_ rel: String) { desk.keep(rel) }
    func close(_ rel: String) { desk.close(rel) }
    func goTo(line: Int32) { desk.goTo(line: line) }
    func goToDefinition(of name: String) { desk.goToDefinition(of: name) }
    func showGap(_ row: Int) { desk.showGap(row) }
    func compare(with new: Comparison) { desk.compare(with: new) }
    func notify(_ text: String, canWait: Bool = false, stays: Bool = false) { desk.notify(text, canWait: canWait, stays: stays) }
    func endNotice(_ text: String) { desk.endNotice(text) }
}
extension CodeView {
    var hunks: [Int] { sheet.hunks }
    /// The first line of the file on screen.
    var topLine: Int32 { preview?.topLine.map(Int32.init) ?? sheet.anchor(on: textView.screen)?.line ?? 0 }
    /// Goes to the next or previous change in this file. Returns false if there are no more.
    func jumpToChange(forward: Bool) -> Bool {
        guard let place = sheet.jumpToChange(forward, from: textView.screen) else { return false }
        go(to: place)
        return true
    }
}
extension SearchPane {
    var matches: [SearchMatch] { found.matches }
    var isSearching: Bool { found.isSearching }
}
/// What was handed to agents. None of it may ever reach those that the person is really working with, or open an app.
enum Handed {
    static var posts: [(text: String, inbox: String)] = [], links: [URL] = [], isAnswered = true
    static var agents = [Agent.clipboard]
    static func begin() {
        // Some of the system’s own views copy without asking us, so there is no other clipboard at all in here.
        let ours: @convention(block) (AnyObject) -> NSPasteboard = { _ in board }
        method_setImplementation(class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general))!, imp_implementationWithBlock(ours))
        ClaudeSession.folder = dir + "/no-sessions"
        Asking.everybody = { _ in agents }
        Asking.post = { posts.append(($0, $1)); return isAnswered }
        Asking.openLink = { links.append($0); return isAnswered }
        Asking.bring = { _ in }
    }
}
/// Something done with the mouse at a place in a view.
func event(_ type: NSEvent.EventType, at p: NSPoint, in v: NSView, _ flags: NSEvent.ModifierFlags = [], clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window!.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
}
/// Presses a key, which goes the same way as a real one.
func press(_ key: String, _ flags: NSEvent.ModifierFlags = [], in r: ReaderWindow = reader) {
    let w = r.window!, e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key.lowercased(), isARepeat: false, keyCode: 0)!
    if r.asking.sees(e) || flags.contains(.command) && w.performKeyEquivalent(with: e) { return }
    guard flags.contains(.command) else { w.firstResponder?.keyDown(with: e); return }
    // A menu would ask the window in use, and that is the one somebody is working in.
    let item = app.mainMenu!.items.compactMap(\.submenu).flatMap(\.items).first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == flags }!
    w.firstResponder?.tryToPerform(item.action!, with: item)
}
func press(_ c: Character) { press(String(c)) }
/// Says something about what is selected, as a person would: ⌘E, the words, and then ⌘↩ or Return.
func comment(_ words: String, sends: Bool = false, in r: ReaderWindow = reader) {
    r.writeNote()
    r.asking.box.words = words
    sends ? r.asking.box.sends() : r.asking.box.adds()
}
/// A clipboard of our own, so tests never touch the real one.
let board = NSPasteboard(name: .init("codelurk-tests-\(getpid())"))
func copied() -> String { board.string(forType: .string) ?? "" }

func shot(_ name: String, dark: Bool = false) {
    guard let shots else { return }
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    spin(0.3)
    let v = window.contentView!
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/" + name + ".png"))
}
/// Draws what the window shows right now, and returns the milliseconds it took.
@discardableResult
func draw(_ v: NSView = window.contentView!) -> (image: NSBitmapImageRep, ms: Double) {
    let rep = v.bitmapImageRepForCachingDisplay(in: v.visibleRect)!, start = Date()
    v.cacheDisplay(in: v.visibleRect, to: rep)
    return (rep, Date().timeIntervalSince(start) * 1000)
}
func openAndWait(_ p: String) { reader.open(p); wait(nil) { !reader.isLoading } }
func run(_ tool: String, _ arguments: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = arguments
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try! p.runToEnd()
}
/// Runs git in the test folder, without the person's own name or settings.
func git(_ a: String...) { run("/usr/bin/git", ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false"] + a) }

/// Opens the test folder and waits until its files are listed and copied.
func openTestFolder(_ path: String = dir) {
    reader.openFolder(path)
    var listed = false
    reader.workspace!.files { _, _ in listed = true }
    wait(nil) { listed }
    spin(0.4)
}

/// A striped picture of the given size in pixels.
func writePicture(_ p: String, _ width: Int, _ height: Int) {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(red: 0.2, green: 0.7, blue: 0.75, alpha: 1))
    for y in stride(from: 0, to: height, by: 30) { c.fill([CGRect(x: 0, y: y, width: width, height: 10)]) }
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/" + p))
}

/// A small project with one commit, open in the window.
func openProject() {
    write("src/store.ts", (1...80).map { "// filler \($0)\n" }.joined() + "export class Store {\n  save(item: string) {\n    return format(item)\n  }\n}\n")
    write("src/util.ts", "export function format(x: string) {\n  return x\n}\nexport const twice = (x: string) => x + x\n")
    write("src/a.ts", "function same() {}\n"); write("src/b.ts", "function same() {}\n"); write("src/c.ts", "same()\nformat('a')\nreformat()\n")
    write("util.py", "def format(x):\n    return x\n")
    write("notes.txt", "plain\n")
    git("init", "-q"); git("add", "."); git("commit", "-q", "-m", "one")
    writePicture("pic.png", 3000, 1500)
    write("fake.png", "not an image\n")
    openTestFolder()
}
func closeProject() {
    reader.workspace!.stop(wait: true)
    try? fm.removeItem(atPath: dir)
}

/// Prints the result and ends the program.
func finish() -> Never {
    let sessions = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("CodeLurk/sessions").path
    wait("temporary copies cleaned up") { !((try? fm.contentsOfDirectory(atPath: sessions)) ?? []).contains { $0.hasPrefix("\(getpid())-") } }
    board.releaseGlobally()
    print(failures == 0 ? "\nAll checks passed" : "\n\(failures) failed")
    exit(failures == 0 ? 0 : 1)
}

/// Checks that the card in the corner fits, also in a small window, and saves pictures of it.
func checkCard(_ r: ReaderWindow, _ name: String) {
    let w = r.window!, card = r.news!.card, main = card.superview!, full = w.frame.size; var bad: [String] = []
    for size in [NSSize(width: 560, height: 320), NSSize(width: 720, height: 420), full] {
        w.setContentSize(size); w.layoutIfNeeded(); spin(0.02); let all = [card.title, card.text, card.main, card.other, card.skip].filter { !$0.isHidden && !($0 === card.skip && card.skip.superview == nil) }.map { ($0, $0.convert($0.bounds, to: main)) }
        for (v, f) in all where !main.bounds.contains(f) || !card.frame.contains(f) || (v as? NSTextField).map({ $0.intrinsicContentSize.height > f.height + 1 || $0.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: f.width, height: 1000)).height > f.height + 1 }) == true { bad.append("\(Int(size.width)): \(type(of: v)) \(f)") }
        if !main.bounds.contains(card.frame) || [card.main, card.other, card.skip].contains(where: { !$0.isHidden && $0.convert($0.bounds, to: main).intersects(card.text.convert(card.text.bounds, to: main)) }) || !card.other.isHidden && card.main.frame.intersects(card.other.frame) { bad.append("\(Int(size.width)): \(card.frame) in \(main.bounds)") }
        if let shots, size.width == 560 { try! draw(w.contentView!.superview!).image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(shots)/\(name)-small.png")) }
    }
    check(bad.isEmpty, "the card fits, also in a small window (\(name)) \(bad)"); w.setContentSize(full)
    guard let shots else { return }
    for dark in [false, true] { w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.layoutIfNeeded(); spin(0.2); try! draw(w.contentView!.superview!).image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(shots)/\(name)-\(dark ? "dark" : "light").png")) }
    w.appearance = nil
}

/// A process that is gone, as after a crash.
func crashed() -> pid_t { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/true"); try! p.runToEnd(); return p.processIdentifier }
/// As if the app had crashed before, once for each of these: soon after its start, or later if true. Then it starts again.
func crashes(_ isLate: [Bool], of app: URL) {
    try! fm.createDirectory(atPath: (Starts.file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! isLate.map { let p = crashed(); return "\(p) began \(app.path)\n" + ($0 ? "\(p) ran \(app.path)\n" : "") }.joined().write(toFile: Starts.file, atomically: true, encoding: .utf8)
    Starts.begin(app)
}
