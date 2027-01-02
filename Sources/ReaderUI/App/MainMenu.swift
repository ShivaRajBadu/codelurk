import AppKit

/// The menu bar. One command per line: its title, what it does, and its shortcut.
/// Commands go to the window in use, which decides in `validateMenuItem` whether each one applies.
enum MainMenu {
    static func make(recents: NSMenuDelegate? = nil) -> NSMenu {
        let bar = NSMenu()
        for (title, items) in [("CodeLurk", app), ("File", file(recents)), ("Edit", edit), ("View", view), ("Go", go), ("Changes", changes), ("Review", review), ("Window", window), ("Help", help)] {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: ""), menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            top.submenu = menu
            bar.addItem(top)
        }
        return bar
    }

    private static func item(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = modifiers
        i.tag = tag
        return i
    }
    private static func hidden(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let i = item(title, action, key)
        i.isHidden = true
        i.allowsKeyEquivalentWhenHidden = true
        return i
    }
    private static func find(_ title: String, _ action: NSFindPanelAction, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        item(title, #selector(ReaderWindow.findInFile(_:)), key, modifiers, tag: Int(action.rawValue))
    }
    private static var line: NSMenuItem { .separator() }
    private static let up = String(UnicodeScalar(NSUpArrowFunctionKey)!), down = String(UnicodeScalar(NSDownArrowFunctionKey)!)

    private static var app: [NSMenuItem] { [
        item("About CodeLurk", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
        updates,
        item("Update Automatically", #selector(AppDelegate.toggleUpdates)),
        line,
        item("Set Up Terminal Command", #selector(AppDelegate.copyTerminalSetup)),
        line,
        item("Hide CodeLurk", #selector(NSApplication.hide(_:)), "h"),
        item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
        item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
        line,
        item("Quit CodeLurk", #selector(NSApplication.terminate(_:)), "q"),
    ] }

    private static func file(_ recents: NSMenuDelegate?) -> [NSMenuItem] {
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recent.submenu = NSMenu(title: "Open Recent")
        recent.submenu?.delegate = recents
        return [
            item("New Window", #selector(AppDelegate.openNewWindow), "n"),
            item("Open Folder…", #selector(AppDelegate.openFolder), "o"),
            item("Open Worktree…", #selector(ReaderWindow.showWorktrees)),
            recent,
            line,
            item("Find File by Name…", #selector(ReaderWindow.showQuickOpen), "p"),
            line,
            item("Copy Path", #selector(ReaderWindow.copyPath), "c", [.command, .option]),
            item("Copy Link to Line", #selector(ReaderWindow.copyLink), "c", [.command, .shift]),
            item("Show in Finder", #selector(ReaderWindow.revealInFinder), "r", [.command, .option]),
            line,
            item("Close Tab", #selector(ReaderWindow.closeTab), "w"),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
        ]
    }

    private static var edit: [NSMenuItem] { [
        item("Undo", Selector(("undo:")), "z"),
        item("Redo", Selector(("redo:")), "z", [.command, .shift]),
        line,
        item("Cut", #selector(NSText.cut(_:)), "x"),
        item("Copy", #selector(NSText.copy(_:)), "c"),
        item("Paste", #selector(NSText.paste(_:)), "v"),
        item("Select All", #selector(NSText.selectAll(_:)), "a"),
        line,
        find("Find in File…", .showFindPanel, "f"),
        find("Find Next", .next, "g"),
        find("Find Previous", .previous, "g", [.command, .shift]),
        line,
        item("Search in All Files…", #selector(ReaderWindow.showSearch), "f", [.command, .shift]),
    ] }

    /// Says something else when there is a new version.
    private static var updates: NSMenuItem { item("Check for Updates…", #selector(AppDelegate.checkForUpdates)) }
    /// Opens from the gear.
    static var gear: NSMenu {
        let menu = NSMenu(title: "Settings")
        [updates, item("Update Automatically", #selector(AppDelegate.toggleUpdates)), item("What’s New", #selector(AppDelegate.showWhatsNew)), line,
         looks, item("Bigger Text", #selector(ReaderWindow.biggerText), "+"), item("Smaller Text", #selector(ReaderWindow.smallerText), "-"), line,
         item("Code Map", #selector(ReaderWindow.toggleCodeMap)), item("Offer to Comment When Selecting", #selector(ReaderWindow.toggleAsking)), item("Wrap Lines", #selector(ReaderWindow.toggleWrapping), "z", .option), item("Ignore Whitespace", #selector(ReaderWindow.toggleSpaces), "w", [.command, .control]), line,
         item("Meet Kevin (Tour)", #selector(AppDelegate.startTour))].forEach(menu.addItem)
        return menu
    }

    private static var looks: NSMenuItem {
        let top = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: ""), menu = NSMenu(title: "Appearance")
        for (i, title) in ["Same as the Mac", "Light", "Dark"].enumerated() { menu.addItem(item(title, #selector(AppDelegate.chooseLook(_:)), tag: i)) }
        top.submenu = menu
        return top
    }
    private static var view: [NSMenuItem] { [
        item("Files", #selector(ReaderWindow.showFiles), "1"),
        item("Changes", #selector(ReaderWindow.showChanged), "2"),
        item("Show or Hide Sidebar", #selector(ReaderWindow.toggleSidebar(_:)), "b"),
        item("Code Map", #selector(ReaderWindow.toggleCodeMap)),
        item("Offer to Comment When Selecting", #selector(ReaderWindow.toggleAsking)),
        looks,
        line,
        item("Preview", #selector(ReaderWindow.togglePreview), "m", [.command, .shift]),
        item("Open in Browser", #selector(ReaderWindow.openInBrowser), "b", [.command, .option]),
        line,
        item("Collapse Function", #selector(ReaderWindow.collapse), "[", [.command, .option]),
        item("Expand Function", #selector(ReaderWindow.expand), "]", [.command, .option]),
        item("Collapse All", #selector(ReaderWindow.collapseAll), "[", [.command, .option, .shift]),
        item("Expand All", #selector(ReaderWindow.expandAll), "]", [.command, .option, .shift]),
        line,
        item("Wrap Lines", #selector(ReaderWindow.toggleWrapping), "z", .option),
        item("Bigger Text", #selector(ReaderWindow.biggerText), "+"),
        hidden("Bigger Text", #selector(ReaderWindow.biggerText), "="), // The same key without Shift.
        item("Smaller Text", #selector(ReaderWindow.smallerText), "-"),
        item("Default Text Size", #selector(ReaderWindow.defaultText), "0"),
        line,
        item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
    ] }

    private static var go: [NSMenuItem] { [
        item("Back", #selector(ReaderWindow.goBack), "["),
        item("Forward", #selector(ReaderWindow.goForward), "]"),
        line,
        item("Next Tab", #selector(ReaderWindow.nextTab), "\t", .control),
        item("Previous Tab", #selector(ReaderWindow.previousTab), "\t", [.control, .shift]),
        item("Keep Tab Open", #selector(ReaderWindow.keepTab), "t"),
        line,
        item("Symbol in File…", #selector(ReaderWindow.showSymbols), "o", [.command, .shift]),
        item("Line…", #selector(ReaderWindow.showGoToLine), "g", .control),
        line,
        item("Definition", #selector(ReaderWindow.goToDefinitionAtCursor), "j", [.command, .control]),
        item("Find Uses", #selector(ReaderWindow.findUsesAtCursor), "u", [.command, .control]),
        line,
        item("History of This File…", #selector(ReaderWindow.showHistory), "h", [.command, .control]),
        item("Who Changed This Line", #selector(ReaderWindow.showBlame), "b", [.command, .control]),
    ] }

    private static var changes: [NSMenuItem] { [
        item("Next Change", #selector(ReaderWindow.nextChange), down, [.command, .option]),
        item("Previous Change", #selector(ReaderWindow.previousChange), up, [.command, .option]),
        item("Next Changed File", #selector(ReaderWindow.nextChangedFile), down, [.command, .control]),
        item("Previous Changed File", #selector(ReaderWindow.previousChangedFile), up, [.command, .control]),
        line,
        item("Mark as Read", #selector(ReaderWindow.markRead), "k"),
        item("Mark This Change as Read", #selector(ReaderWindow.markChangeRead), "k", [.command, .option]),
        item("Mark All as Read", #selector(ReaderWindow.markAllRead), "k", [.command, .shift]),
        line,
        item("Compare With…", #selector(ReaderWindow.showComparisons), "d", [.command, .shift]),
        item("Compare with Last Commit", #selector(ReaderWindow.toggleCompare), "g", [.command, .option]),   // not ⌥⌘D: that hides the Dock
        item("Show Changes in Code", #selector(ReaderWindow.toggleChanges), "d"),
        item("Side by Side", #selector(ReaderWindow.toggleSideBySide), "s", [.command, .option]),
        item("Only Changed Parts", #selector(ReaderWindow.toggleOnlyChanges), "u", [.command, .option]),
        item("Ignore Whitespace", #selector(ReaderWindow.toggleSpaces), "w", [.command, .control]),
        line,
        item("Follow Live Edits", #selector(ReaderWindow.toggleFollow), "l"),
    ] }

    private static var review: [NSMenuItem] { [
        item("Comment for Agent…", #selector(ReaderWindow.writeNote), "e"),
        item("Copy Review", #selector(ReaderWindow.copyReview), "e", [.command, .shift]),
    ] }

    private static var window: [NSMenuItem] { [
        item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
        item("Zoom", #selector(NSWindow.performZoom(_:))),
        line,
        item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
    ] }

    private static var help: [NSMenuItem] { [
        item("Meet Kevin (Tour)", #selector(AppDelegate.startTour)),
        item("What’s New", #selector(AppDelegate.showWhatsNew)),
        item("Acknowledgements", #selector(AppDelegate.showAcknowledgements)),
    ] }
}
