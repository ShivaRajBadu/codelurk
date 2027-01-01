import AppKit
import ReaderCore

/// Starts the app, and gives every open folder its own window.
public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private(set) var readers: [ReaderWindow] = []
    private var openedFromSystem = false
    /// While it is there, nothing else opens. What was asked for waits.
    private(set) var doorman: Doorman?
    private var waiting: [URL] = []
    /// Only in the app that we publish.
    var updater: Updater?

    public override init() {
        super.init()
        Settings.keepReviews()
    }

    /// The window in use, or the newest one.
    var reader: ReaderWindow? {
        let front = (NSApp.keyWindow ?? NSApp.mainWindow)?.windowController as? ReaderWindow
        return readers.first { $0 === front } ?? readers.last
    }

    public static func run() {
        if CommandLine.arguments.contains(Release.canYouStart) { exit(0) }
        Starts.begin()
        if let world = Updater.World.real(), WayBack.isTaken(world) || Updater.rescue(world) { exit(0) }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        Workspace.keepMemory()
        withExtendedLifetime(delegate) { app.run() }
    }

    public func applicationWillFinishLaunching(_ n: Notification) {
        Settings.applyLook()
        let menu = MainMenu.make(recents: self)
        NSApp.mainMenu = menu
        // macOS lists open windows and adds a search field to these.
        NSApp.windowsMenu = menu.item(withTitle: "Window")?.submenu
        NSApp.helpMenu = menu.item(withTitle: "Help")?.submenu
    }

    public func applicationDidFinishLaunching(_ n: Notification) {
        if meetDoorman() {
            doorman?.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            doorman?.window?.orderFrontRegardless()
        } else { begin() }
    }

    /// Returns whether there is one.
    func meetDoorman(_ rivals: Rivals = .real) -> Bool {
        doorman = Doorman(rivals) { [weak self] in
            guard let self else { return }
            self.doorman = nil
            let urls = self.waiting
            self.waiting = []
            for url in urls { self.open(url) }
            self.begin()
        }
        return doorman != nil
    }

    private func begin() {
        let arg = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") && FileManager.default.fileExists(atPath: $0) }
        if let arg, !openedFromSystem { open(URL(fileURLWithPath: arg)) }
        openWhatWasOpen(isCareful: Starts.early >= Starts.limit)
        NSApp.activate(ignoringOtherApps: true)
        // macOS may decline to activate the app; its window should still appear.
        reader?.window?.orderFrontRegardless()
        bringIntoView(tries: 4)
        goOn(.real())
    }
    /// The folders from the last time, unless something else was asked for.
    /// - Parameter isCareful: It crashed twice right after it had opened them, or during the tour. So now it does neither.
    func openWhatWasOpen(isCareful: Bool) {
        if readers.isEmpty, !isCareful { for path in Settings.openFolders.value { open(URL(fileURLWithPath: path)) } }
        if !readers.isEmpty { return }
        let r = newWindow()
        r.showWindow(nil)
        if isCareful {
            let had = !Settings.openFolders.value.isEmpty
            Settings.openFolders.value = []
            r.news = News("I fell over. Twice.", (had ? "So I left your folders closed this time. You’ll find them in File > Open Recent. " : "") + "If it happens again, we’d like to know.", mood: .wide, ("OK", {}), link: ("Tell us", { [weak r] in r?.openExternally(URL(string: Self.issues)!) }))
        } else if !Settings.sawTour.value, Settings.recentFolders.value.isEmpty { r.startTour() }
    }
    private static let issues = "https://github.com/ShivaRajBadu/codelurk/issues"

    /// What can wait until the person has what they came for. By then this version has shown that it runs, and the folders from
    /// the last time are open, so nothing of them goes.
    func goOn(_ world: Updater.World?, after wait: Double = WayBack.patience) {
        startUpdater(world, after: wait)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.tidyUp() }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait * 6) { Starts.ran() }
    }
    private func tidyUp() {
        if let updater { WayBack.leave(updater.world.app) }
        SavedReviews.clean()
        DispatchQueue.global(qos: .utility).async { Workspace.removeStaleSessions() }
    }

    /// Started from an app in full screen, the window opens on another desktop, and macOS doesn't always switch to it.
    /// Asks again until the window has been in view once, so it never pulls the person back after that.
    private func bringIntoView(tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, tries > 0, let window = self.reader?.window, window.isVisible, !(NSApp.isActive && window.isOnActiveSpace) else { return }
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

    /// Clicking the Dock icon always brings a window back.
    public func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let doorman { doorman.showWindow(nil); return false }
        if hasVisibleWindows { return true }
        let r = reader ?? newWindow()
        r.window?.deminiaturize(nil)
        r.showWindow(nil)
        return false
    }

    public func application(_ app: NSApplication, open urls: [URL]) {
        openedFromSystem = true
        if doorman != nil { waiting += urls; return }
        for url in urls { open(url) }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    public func applicationWillTerminate(_ n: Notification) {
        Starts.end()
        if let updater { WayBack.leave(updater.world.app) }
        // Before the rest, so that a mistake of ours in there can't keep every new version out.
        updater?.install()
        for r in readers { r.desk.workspace?.stop(wait: true); r.endTour() }
    }

    // MARK: Windows

    @discardableResult
    func newWindow() -> ReaderWindow {
        let r = ReaderWindow()
        r.onClose = { [weak self] in self?.closed($0) }
        r.onOpenFolder = { [weak self] in self?.open($0) }
        r.onNewTour = { [weak self] in self?.startTour() }
        // The first window comes back where it was. Others open just below the one in use.
        if let front = reader?.window, let window = r.window {
            window.setFrame(front.frame, display: false)
            window.cascadeTopLeft(from: front.cascadeTopLeft(from: .zero))
        } else { r.window?.setFrameAutosaveName("main") }
        readers.append(r)
        showUpdateSign()
        return r
    }
    @objc func openNewWindow() { if doorman != nil { return }; newWindow().showWindow(nil) }

    private func closed(_ r: ReaderWindow) {
        readers.removeAll { $0 === r }
        if !readers.isEmpty { rememberFolders(); return }
        // Closing the last window quits, and the next launch opens its folder again.
        r.desk.workspace?.stop(wait: true)
    }

    private func rememberFolders() { Settings.openFolders.value = readers.compactMap { $0.desk.workspace?.root }.filter { !Tour.isPractice($0) } }

    /// Opens a folder in its own window. A file opens inside the folder that contains it.
    func open(_ url: URL) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), let real = realpath(url.path, nil) else { return }
        let path = String(cString: real)
        free(real)
        // Reopening what is already open must not forget its unread changes.
        if isDirectory.boolValue, let r = readers.first(where: { $0.desk.workspace?.root == path }) { r.showWindow(nil); return }
        if !isDirectory.boolValue {
            let around = readers.filter { r in r.desk.workspace.map { path.hasPrefix($0.root + "/") } ?? false }
            if let r = around.max(by: { $0.desk.workspace!.root.count < $1.desk.workspace!.root.count }) {
                r.showWindow(nil)
                r.desk.open(String(path.dropFirst(r.desk.workspace!.root.count + 1)))
                return
            }
        }
        let folder = isDirectory.boolValue ? path : (path as NSString).deletingLastPathComponent, recent = Settings.recentFolders.value
        Settings.recentFolders.value = Array(([folder] + recent.filter { $0 != folder }).prefix(12))
        let r = readers.first { $0.desk.workspace == nil || $0.tour?.isOver == true } ?? newWindow()
        r.openFolder(folder, thenFile: isDirectory.boolValue ? nil : (path as NSString).lastPathComponent, wasOpen: recent.contains(folder))
        r.showWindow(nil)
        rememberFolders()
    }

    // MARK: Menu commands

    @objc func chooseLook(_ item: NSMenuItem) {
        Settings.look.value = ["", "light", "dark"][item.tag]
        Settings.applyLook()
    }
    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let ok = validateUpdates(item) { return ok }
        if item.action == #selector(chooseLook(_:)) { item.state = Settings.look.value == ["", "light", "dark"][item.tag] ? .on : .off }
        return true
    }

    @objc func openRecent(_ item: NSMenuItem) { if doorman == nil, let path = item.representedObject as? String { open(URL(fileURLWithPath: path)) } }

    /// Builds the Open Recent menu each time it opens.
    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for path in Settings.recentFolders.value where FileManager.default.fileExists(atPath: path) {
            let i = NSMenuItem(title: (path as NSString).abbreviatingWithTildeInPath.visible, action: #selector(openRecent), keyEquivalent: "")
            i.representedObject = path
            menu.addItem(i)
        }
        let isEmpty = menu.items.isEmpty, open = readers.compactMap { $0.desk.workspace?.root }
        if isEmpty { menu.addItem(withTitle: "No Recent Folders", action: nil, keyEquivalent: "") }
        // As long as there is something to forget.
        if isEmpty, !Workspace.remembersFolders(except: open) { return }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Clear Menu", action: #selector(forgetFolders), keyEquivalent: "").toolTip = "Also forgets what you’ve read in these folders, except in those that are open"
    }
    @objc func forgetFolders() {
        Settings.recentFolders.value = []
        DispatchQueue.global(qos: .utility).async { Workspace.forgetFolders() }
    }

    @objc func openFolder() {
        if doorman != nil { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Open"
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] r in if r == .OK { for url in panel.urls { self?.open(url) } } }
        if let window = reader?.window, window.isVisible { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }

    /// In a free window, or a new one.
    @objc func startTour() {
        if doorman != nil { return }
        if let r = readers.first(where: { $0.tour != nil }) { r.showWindow(nil); return }
        let r = readers.first { $0.desk.workspace == nil } ?? newWindow()
        r.showWindow(nil)
        r.startTour()
    }
    @objc func showAcknowledgements() { Acknowledgements.window.makeKeyAndOrderFront(nil) }

    @objc func copyTerminalSetup() {
        guard let script = Bundle.main.path(forResource: "lurk", ofType: nil), let reader else { return }
        reader.copy("sudo mkdir -p /usr/local/bin && sudo ln -sf '" + script.replacingOccurrences(of: "'", with: "'\\''") + "' /usr/local/bin/lurk")
        reader.desk.notify("Copied. Paste it into Terminal, then use: lurk .")
    }
}
