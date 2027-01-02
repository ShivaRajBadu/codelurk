import AppKit
import ReaderCore
@testable import ReaderUI

/// The app around the window: menus, reopening folders, the terminal command.
func checkShell() {
    openProject()
    // Find works while the sidebar has the keyboard
    openAndWait("src/a.ts"); window.makeFirstResponder(reader.sidebar.outline)
    let findItem = app.mainMenu!.items.flatMap { $0.submenu!.items }.first { $0.title == "Find in File…" }!
    reader.findInFile(findItem); spin(0.1)
    check(code.isFinding, "⌘F works from the sidebar")
    code.scroll.isFindBarVisible = false

    // Reopening the same folder
    let delegate = AppDelegate()
    delegate.open(URL(fileURLWithPath: dir))
    let own = delegate.readers[0], first = own.workspace!
    var listed = false
    first.files { _, _ in listed = true }
    wait(nil) { listed }
    spin(0.4)
    write("src/a.ts", "function same() { return 2 }\n")
    wait(nil) { own.changes["src/a.ts"] != nil }
    delegate.open(URL(fileURLWithPath: dir))
    delegate.open(URL(fileURLWithPath: dir + "/src/a.ts"))
    check(delegate.readers.count == 1 && own.workspace === first && own.changes["src/a.ts"] != nil && own.current == "src/a.ts", "reopening a folder keeps unread changes")

    // Several windows
    delegate.open(URL(fileURLWithPath: dir + "/src"))
    let second = delegate.readers.last!
    check(delegate.readers.count == 2 && second !== own && second.window!.title == "src", "another folder gets its own window")
    check(Settings.openFolders.value.map { ($0 as NSString).lastPathComponent } == [(dir as NSString).lastPathComponent, "src"], "open folders are remembered")
    delegate.open(URL(fileURLWithPath: dir + "/src/b.ts"))
    check(second.current == "b.ts" && own.current == "src/a.ts", "a file opens in the window of the closest folder")
    let size = own.code.fontSize
    second.biggerText()
    check(own.code.fontSize == size + 1 && second.code.fontSize == size + 1, "text size applies to every window")
    second.defaultText()
    delegate.newWindow()
    check(delegate.readers.count == 3, "a new window starts empty")
    delegate.open(URL(fileURLWithPath: dir + "/lib"))
    check(delegate.readers.count == 3, "a missing folder changes nothing")
    try! fm.createDirectory(atPath: dir + "/lib", withIntermediateDirectories: true)
    delegate.open(URL(fileURLWithPath: dir + "/lib"))
    check(delegate.readers.count == 3 && delegate.readers[2].window!.title == "lib", "an empty window is used first")
    second.window!.close()
    check(delegate.readers.count == 2 && Settings.openFolders.value.count == 2, "closing a window forgets its folder")
    delegate.readers[1].window!.close()
    weak var gone: ReaderWindow?
    autoreleasepool {
        delegate.open(URL(fileURLWithPath: dir + "/src"))
        gone = delegate.readers.last
        gone!.open("a.ts")
        wait(nil) { !gone!.isLoading }
        gone!.window!.close()
    }
    wait("closing a window gives its memory back") { gone == nil }
    own.window!.close()
    check(delegate.readers.isEmpty && Settings.openFolders.value.count == 1, "the last folder is remembered for next time")

    // Terminal command
    let fakeApp = dir + "/My Apps/CodeLurk.app"
    try! fm.createDirectory(atPath: fakeApp + "/Contents/Resources", withIntermediateDirectories: true)
    try! fm.copyItem(atPath: fm.currentDirectoryPath + "/scripts/lurk", toPath: fakeApp + "/Contents/Resources/lurk")
    try! fm.createSymbolicLink(atPath: dir + "/lurk-link", withDestinationPath: fakeApp + "/Contents/Resources/lurk")
    func lurk(_ a: [String]) -> (String, Int32) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: dir + "/lurk-link"); p.arguments = a; p.currentDirectoryURL = URL(fileURLWithPath: dir + "/src")
        p.environment = ["LURK_DRY_RUN": "1", "PATH": "/usr/bin:/bin", "CDPATH": dir + "/decoy"]; p.standardError = FileHandle.nullDevice
        return (String(decoding: try! p.output(), as: UTF8.self).trimmingCharacters(in: .newlines).replacingOccurrences(of: "/private", with: ""), p.terminationStatus)
    }
    let bare = dir.replacingOccurrences(of: "/private", with: ""), appPath = bare + "/My Apps/CodeLurk.app|" + bare
    check(lurk([]) == (appPath + "/src", 0) && lurk(["a.ts"]) == (appPath + "/src/a.ts", 0) && lurk([".."]) == (appPath, 0), "lurk opens folders and files \(lurk([]))")
    check(lurk(["missing"]).1 == 1, "lurk explains a missing path")
    for f in ["src/inner", "decoy/inner", "src/-odd"] { try! fm.createDirectory(atPath: dir + "/" + f, withIntermediateDirectories: true) }
    check(lurk(["inner"]) == (appPath + "/src/inner", 0) && lurk(["-odd"]) == (appPath + "/src/-odd", 0), "lurk isn’t misled by CDPATH or a name with a dash \(lurk(["inner"])) \(lurk(["-odd"]))")

    // Every shortcut must be unique
    var keys: [String: String] = [:], clash: [String] = []
    for top in app.mainMenu!.items { for i in top.submenu!.items where !i.keyEquivalent.isEmpty {
        let k = "\(i.keyEquivalentModifierMask.rawValue)-\(i.keyEquivalent)"
        if let other = keys[k] { clash.append("\(other) / \(i.title)") }; keys[k] = i.title
    } }
    check(clash.isEmpty, "no shortcut is used twice \(clash)")
    // macOS takes some for itself, and then the app never hears of them: the Dock, Look Up, Lock Screen, Log Out, Force Quit, Spotlight, pictures of the screen, Help
    let mac: [(String, NSEvent.ModifierFlags)] = [("d", [.command, .option]), ("d", [.command, .control]), ("q", [.command, .control]), ("q", [.command, .shift]), ("q", [.command, .option, .shift]), ("\u{1b}", [.command, .option]),
        (" ", .command), (" ", [.command, .option]), (" ", [.command, .control]), (" ", .control), ("3", [.command, .shift]), ("4", [.command, .shift]), ("5", [.command, .shift]), ("6", [.command, .shift]), ("/", [.command, .shift]), ("?", .command), ("`", .command)]
    let lost = mac.compactMap { keys["\($0.1.rawValue)-\($0.0)"] }; check(lost.isEmpty, "no shortcut belongs to macOS \(lost)")
    let actions = Set(app.mainMenu!.items.flatMap { $0.submenu!.items }.compactMap { $0.action.map(NSStringFromSelector) })
    // Hidden characters have a button instead, as long as there are any.
    let missing = Command.allCases.filter { !(actions.contains($0.rawValue) || $0 == .goToHidden) || !reader.responds(to: NSSelectorFromString($0.rawValue)) }
    check(missing.isEmpty, "every command is in the menus, and the window knows it \(missing)")
    closeProject()
}
