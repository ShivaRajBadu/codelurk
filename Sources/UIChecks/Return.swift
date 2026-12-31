import AppKit
@testable import ReaderCore
@testable import ReaderUI

/// Closing the app and coming back: what wasn't read yet is still there.
func checkReturn() {
    FolderMemory.place = dir + "/kept"; defer { FolderMemory.place = nil }
    let project = dir + "/project"; write("project/a.ts", "const a = 1\n"); write("project/b.ts", "const b = 1\n"); write("project/c.ts", "const c = 1\n")
    /// The app from its start until it quits.
    func app(_ body: (AppDelegate, ReaderWindow) -> Void) {
        let d = AppDelegate(); d.open(URL(fileURLWithPath: project)); let r = d.readers[0]; r.window!.orderBack(nil); r.pasteboard = board
        var listed = false; r.workspace!.files { _, _ in listed = true }; wait(nil) { listed }; spin(0.2)
        body(d, r); d.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)); r.window!.close()
    }
    func show(_ r: ReaderWindow, _ p: String) { r.open(p); wait(nil) { !r.isLoading } }
    func removed(_ r: ReaderWindow) -> [String] { let t = r.code.textView; return t.rows.indices.filter { t.rows[$0].kind == .removed }.map { (t.string as NSString).substring(with: t.characters(ofRow: $0)).trimmingCharacters(in: .newlines) } }
    app { _, r in check(r.changes.isEmpty && r.status.stringValue.isEmpty, "the first time, everything counts as read"); show(r, "a.ts"); r.code.textView.setSelectedRange(NSRange(location: 0, length: 5)); r.writeNote(); _ = r.note!.view; r.note!.field.stringValue = "why?"; r.note!.addNote() }
    write("project/a.ts", "const a = 2\n"); write("project/b.ts", "const b = 2\n"); write("project/new.ts", "const n = 1\n")
    app { _, r in
        check(Set(r.changes.keys) == ["a.ts", "b.ts", "new.ts"] && r.activity.buttons[1].count == 3, "what an agent did overnight is there in the morning \(r.changes.keys.sorted())"); check(r.status.stringValue == "Welcome back. 3 changed files and 1 comment are waiting for you", "and it says so (\(r.status.stringValue))")
        show(r, "a.ts"); check(removed(r) == ["const a = 1"], "compared with what was read \(removed(r))"); r.markRead(); wait(nil) { r.changes["a.ts"] == nil }; r.copyReview()
    }
    app { d, r in
        check(Set(r.changes.keys) == ["b.ts", "new.ts"] && r.status.stringValue == "Welcome back. 2 changed files are waiting for you", "what was read stays read \(r.changes.keys.sorted()), \(r.status.stringValue)"); r.markAllRead(); wait(nil) { r.changes.isEmpty }
        let menu = NSMenu(); d.menuNeedsUpdate(menu); check(menu.items.last?.title == "Clear Menu" && menu.items.count == 3, "the list of recent folders can be cleared"); d.forgetFolders(); spin(0.2); check(Settings.recentFolders.value.isEmpty, "which empties it"); d.menuNeedsUpdate(menu); check(menu.items.map(\.title) == ["No Recent Folders"], "and says so")
    }
    app { _, r in
        let was = r.changes.count; rename(project, project + " moved"); wait("it asks where the folder went") { r.news?.card.title.stringValue == "Where did it go?" }; check(r.changes.count == was, "instead of calling everything deleted")
        if let shots { r.window!.appearance = NSAppearance(named: .darkAqua); spin(0.3); try! draw(r.window!.contentView!).image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/folder-gone.png")); r.window!.appearance = nil }
        rename(project + " moved", project); wait("and is quiet once it is back") { r.news == nil }; check(r.changes.count == was, "with everything as it was")
        chmod(project, 0); wait("a closed folder is explained") { r.news?.card.title.stringValue == "This folder is locked." }; chmod(project, 0o755); wait(nil) { r.news == nil }
        r.say(.notAllowed); check(r.news?.card.main.title == "Open Settings", "if it was macOS that said no, there is a way to its settings"); r.say(nil)
    }
    app { d, r in check(r.changes.isEmpty && r.workspace!.isReturn, "a folder that was open is still known"); r.window!.close(); wait(nil) { d.readers.isEmpty }; spin(0.2); d.forgetFolders(); wait("but not one that was closed") { ((try? fm.contentsOfDirectory(atPath: dir + "/kept")) ?? ["?"]).isEmpty } }
    Settings.recentFolders.value = []; Settings.openFolders.value = []; Settings.reviews.value = [:]; try? fm.removeItem(atPath: dir)
}
