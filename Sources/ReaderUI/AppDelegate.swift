import AppKit
import ReaderCore

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    lazy var reader = ReaderWindow()
    private var openedFromSystem = false

    public static func run() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    public func applicationWillFinishLaunching(_ n: Notification) { NSApp.mainMenu = Self.menu(recents: self) }

    public func applicationDidFinishLaunching(_ n: Notification) {
        DispatchQueue.global(qos: .utility).async { Workspace.removeStaleSessions() }
        reader.showWindow(nil)
        reader.window?.setFrameAutosaveName("main")
        if !openedFromSystem {
            if let arg = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("-") && FileManager.default.fileExists(atPath: $0) }) { open(URL(fileURLWithPath: arg)) }
            else if let last = UserDefaults.standard.string(forKey: "lastFolder") { open(URL(fileURLWithPath: last)) }
        }
        NSApp.activate(ignoringOtherApps: true)
        // macOS may decline to activate the app; its window should still appear.
        reader.window?.orderFrontRegardless()
        bringIntoView(tries: 4)
    }

    /// Started from an app in full screen, the window opens on another desktop, and macOS doesn't always switch to it.
    /// Asks again until the window has been in view once, so it never pulls the user back after that.
    private func bringIntoView(tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, tries > 0, let window = self.reader.window, window.isVisible, !(NSApp.isActive && window.isOnActiveSpace) else { return }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            // Asking through the system, as the Dock does, works when asking directly is declined.
            if tries < 4, Bundle.main.bundleIdentifier != nil {
                let c = NSWorkspace.OpenConfiguration()
                c.activates = true
                NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c)
            }
            self.bringIntoView(tries: tries - 1)
        }
    }

    /// Clicking the Dock icon always brings the window back.
    public func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        reader.window?.deminiaturize(nil)
        reader.showWindow(nil)
        return false
    }

    public func application(_ app: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        openedFromSystem = true
        open(url)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    public func applicationWillTerminate(_ n: Notification) { reader.workspace?.stop(wait: true) }

    /// A file opens inside the folder that contains it.
    func open(_ url: URL) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
        // Reopening what is already open must not forget its unread changes.
        if let root = reader.workspace?.root, let real = realpath(url.path, nil) {
            let path = String(cString: real)
            free(real)
            reader.showWindow(nil)
            if path == root { return }
            if !isDirectory.boolValue, path.hasPrefix(root + "/") { reader.open(String(path.dropFirst(root.count + 1))); return }
        }
        let folder = isDirectory.boolValue ? url : url.deletingLastPathComponent()
        UserDefaults.standard.set(folder.path, forKey: "lastFolder")
        let recent = Self.recentFolders.filter { $0 != folder.path }
        UserDefaults.standard.set(Array(([folder.path] + recent).prefix(12)), forKey: "recentFolders")
        reader.openFolder(folder.path, thenFile: isDirectory.boolValue ? nil : url.lastPathComponent)
    }

    static var recentFolders: [String] { UserDefaults.standard.stringArray(forKey: "recentFolders") ?? [] }
    @objc func openRecent(_ item: NSMenuItem) { if let path = item.representedObject as? String { open(URL(fileURLWithPath: path)) } }

    /// Builds the Open Recent menu each time it opens.
    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for path in Self.recentFolders where FileManager.default.fileExists(atPath: path) {
            let i = NSMenuItem(title: (path as NSString).abbreviatingWithTildeInPath, action: #selector(openRecent), keyEquivalent: "")
            i.representedObject = path
            menu.addItem(i)
        }
        if menu.items.isEmpty { menu.addItem(withTitle: "No Recent Folders", action: nil, keyEquivalent: "") }
    }

    @objc func openFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = "Open"
        guard let window = reader.window else { return }
        panel.beginSheetModal(for: window) { [weak self] r in if r == .OK, let url = panel.url { self?.open(url) } }
    }

    static func menu(recents: NSMenuDelegate? = nil) -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            top.submenu = m
            bar.addItem(top)
        }
        func item(_ t: String, _ a: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.tag = tag
            return i
        }
        let up = String(UnicodeScalar(NSUpArrowFunctionKey)!), down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
        add("CodeLurk", [
            item("About CodeLurk", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), item("Set Up Terminal Command", #selector(ReaderWindow.copyTerminalSetup)), .separator(),
            item("Hide CodeLurk", #selector(NSApplication.hide(_:)), "h"), item("Quit CodeLurk", #selector(NSApplication.terminate(_:)), "q"),
        ])
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recent.submenu = NSMenu(title: "Open Recent")
        recent.submenu?.delegate = recents
        add("File", [
            item("Open Folder…", #selector(AppDelegate.openFolder), "o"), recent, item("Find File by Name…", #selector(ReaderWindow.showQuickOpen), "p"), .separator(),
            item("Copy Path", #selector(ReaderWindow.copyPath), "c", [.command, .option]), item("Show in Finder", #selector(ReaderWindow.revealInFinder), "r", [.command, .option]), .separator(),
            item("Close Tab", #selector(ReaderWindow.closeTab), "w"), item("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
        ])
        add("Edit", [
            item("Copy", #selector(NSText.copy(_:)), "c"), item("Select All", #selector(NSText.selectAll(_:)), "a"), .separator(),
            item("Find in File…", #selector(ReaderWindow.findInFile(_:)), "f", tag: Int(NSFindPanelAction.showFindPanel.rawValue)),
            item("Find Next", #selector(ReaderWindow.findInFile(_:)), "g", tag: Int(NSFindPanelAction.next.rawValue)),
            item("Find Previous", #selector(ReaderWindow.findInFile(_:)), "g", [.command, .shift], tag: Int(NSFindPanelAction.previous.rawValue)), .separator(),
            item("Search in All Files…", #selector(ReaderWindow.showSearch), "f", [.command, .shift]),
        ])
        add("View", [
            item("Files", #selector(ReaderWindow.showFiles), "1"), item("Changes", #selector(ReaderWindow.showChanged), "2"),
            item("Show or Hide Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "b"), .separator(),
            item("Preview", #selector(ReaderWindow.togglePreview), "m", [.command, .shift]), item("Open in Browser", #selector(ReaderWindow.openInBrowser), "b", [.command, .option]), .separator(), item("Bigger Text", #selector(ReaderWindow.biggerText), "+"), item("Smaller Text", #selector(ReaderWindow.smallerText), "-"), item("Default Text Size", #selector(ReaderWindow.defaultText), "0"), .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        add("Go", [
            item("Back", #selector(ReaderWindow.goBack), "["), item("Forward", #selector(ReaderWindow.goForward), "]"), .separator(),
            item("Next Tab", #selector(ReaderWindow.nextTab), "\t", .control), item("Previous Tab", #selector(ReaderWindow.previousTab), "\t", [.control, .shift]), item("Keep Tab Open", #selector(ReaderWindow.keepTab), "t"), .separator(),
            item("Symbol in File…", #selector(ReaderWindow.showSymbols), "o", [.command, .shift]), item("Line…", #selector(ReaderWindow.showGoToLine), "g", .control), .separator(),
            item("Definition", #selector(ReaderWindow.goToDefinitionAtCursor), "j", [.command, .control]), item("Find Uses", #selector(ReaderWindow.findUsesAtCursor), "u", [.command, .control]),
        ])
        add("Review", [
            item("Comment for Agent…", #selector(ReaderWindow.writeNote), "e"), item("Copy Review", #selector(ReaderWindow.copyReview), "e", [.command, .shift]),
        ])
        add("Changes", [
            item("Next Change", #selector(ReaderWindow.nextChange), down, [.command, .option]), item("Previous Change", #selector(ReaderWindow.previousChange), up, [.command, .option]), .separator(),
            item("Mark as Read", #selector(ReaderWindow.markRead), "k"), item("Mark All as Read", #selector(ReaderWindow.markAllRead), "k", [.command, .shift]), .separator(),
            item("Compare with Last Commit", #selector(ReaderWindow.toggleCompare), "d", [.command, .option]), item("Show Changes in Code", #selector(ReaderWindow.toggleChanges), "d"), item("Side by Side", #selector(ReaderWindow.toggleSideBySide), "s", [.command, .option]), item("Follow Live Edits", #selector(ReaderWindow.toggleFollow), "l"),
        ])
        return bar
    }
}
