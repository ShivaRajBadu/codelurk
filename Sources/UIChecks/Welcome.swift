import AppKit
import ReaderCore
@testable import ReaderUI

/// The first minutes: the empty window, the eyes, and the tour with Kevin.
func checkWelcome() {
    func picture(_ name: String) {
        guard let shots else { return }
        for dark in [false, true] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); window.layoutIfNeeded(); spin(0.3)
            try! draw(window.contentView!.superview!).image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(shots)/\(name)-\(dark ? "dark" : "light").png"))
        }
        window.appearance = nil
    }
    window.setContentSize(NSSize(width: 1180, height: 720)); window.layoutIfNeeded()
    let hello = reader.welcome
    write("one/a.txt", "a\n"); write("two/b.txt", "b\n"); Settings.recentFolders.value = [dir + "/one", dir + "/gone", dir + "/two"]; reader.update()
    check(!hello.isHidden && hello.recents.arrangedSubviews.count == 2 && !hello.openButton.isHiddenOrHasHiddenAncestor && hello.hints.isHidden, "the empty window offers recent folders that still exist"); picture("welcome")
    var opened: [String] = []; reader.onOpenFolder = { opened.append($0.path) }
    ((hello.recents.arrangedSubviews[1] as! NSStackView).views[0] as! NSButton).performClick(nil); check(opened == [dir + "/two"], "a click opens one")

    // The eyes
    let eyes = hello.eyes; eyes.look(at: NSPoint(x: eyes.bounds.maxX + 900, y: eyes.bounds.midY)); let right = eyes.gaze; eyes.look(at: NSPoint(x: eyes.bounds.midX, y: -900))
    check(right.x > 0.99 && abs(right.y) < 0.01 && eyes.gaze.y < -0.99, "the eyes look at the pointer"); eyes.look(at: NSPoint(x: eyes.bounds.midX, y: eyes.bounds.midY)); check(eyes.gaze == .zero, "and straight ahead")

    // The tour, done by hand
    Tour.pace = 0.02; let clipboard = copied()
    reader.startTour(); let tour = reader.tour!, card = tour.card
    func at(_ s: Tour.Step, _ name: String) { wait(name) { tour.step == s && !reader.isLoading } }
    check(tour.step == .meet && card.superview != nil && reader.workspace?.root.hasSuffix("/kevins-startup") == true && Tour.isPractice(reader.workspace!.root), "Kevin introduces himself")
    spin(0.6); picture("tour-1"); reader.nextChange(); tour.used(.typing); check(tour.step == .meet, "only what a step asks for moves it on")
    card.main.performClick(nil); check(tour.step == .watch, "he starts to write"); at(.walk, "and is done by himself"); wait("his three files are listed as changed") { reader.changes.count == 3 }
    let main = card.superview!; window.layoutIfNeeded(); check(main.bounds.contains(card.frame) && card.text.frame.height > 20 && !card.other.frame.intersects(card.main.isHidden ? .zero : card.main.frame), "the card fits in the window")
    picture("tour-3"); for _ in 0..<3 { wait(nil) { !reader.isLoading }; reader.nextChange() }; at(.comment, "going through the changes leads to the odd line")
    wait(nil) { reader.current == "login.js" && !reader.isLoading }; let here = code.selectedLines(); check(here?.code == Tour.oops && text.accessibilitySelectedText() == Tour.oops.trimmingCharacters(in: .whitespaces), "which is selected (\(here?.code ?? "nothing"))"); spin(0.3); picture("tour-4")
    check(card.eyes.mood == .wide, "the eyes go wide"); check(reader.asking.isThere && !reader.asking.isOpen && reader.asking.box.title.stringValue == "Type to tell Kevin…", "the box waits beside it (\(reader.asking.box.title.stringValue))"); window.makeFirstResponder(text); for c in "No." { press(c) }; picture("tour-5"); press("\r"); at(.read, "a comment moves on"); check(Handed.posts.isEmpty && reader.review.isEmpty, "and goes nowhere else")
    wait("and Kevin fixes it") { (try? String(contentsOfFile: tour.folder + "/login.js", encoding: .utf8)) == Tour.fixed && !reader.isLoading && reader.shownChange == reader.changes["login.js"] }
    reader.open("login.js"); wait(nil) { !reader.isLoading }; reader.markRead(); at(.type, "marking it as read moves on")
    window.makeFirstResponder(text); let before = text.string; press("x"); check(tour.step == .done && text.string == before && reader.asking.box.words == "x" && Desk.refusals.contains(reader.asking.box.title.stringValue), "typing changes nothing, but finishes the tour (\(reader.asking.box.title.stringValue))"); spin(0.8); picture("tour-7")
    check(copied() == clipboard, "the clipboard is as it was"); check(!Settings.sawTour.value, "not yet over"); reader.asking.box.words = ""; card.other.performClick(nil); check(Settings.sawTour.value && card.superview == nil && fm.fileExists(atPath: tour.folder), "the card goes, and Kevin's folder stays to look around")
    let folder = tour.folder; press("\u{1B}"); text.setSelectedRange(NSRange(location: 0, length: 0)); press("y"); check(reader.asking.isOpen && reader.asking.box.words == "y" && reader.asking.agent.id == "clipboard" && text.string == before, "later, typing is for an agent (\(reader.asking.box.words))"); reader.asking.close()
    reader.openFolder(dir + "/one"); wait("opening a real project removes the practice folder") { !fm.fileExists(atPath: (folder as NSString).deletingLastPathComponent) && reader.tour == nil }

    // The app around it
    Settings.sawTour.value = false; let delegate = AppDelegate(); delegate.startTour(); let r = delegate.readers[0]; r.window?.orderBack(nil)
    check(r.tour != nil && delegate.readers.count == 1, "the menu starts it"); delegate.startTour(); check(delegate.readers.count == 1, "once")
    r.tour!.card.main.performClick(nil); r.tour!.card.skip.performClick(nil); let left = r.tour!.folder, size = (try? fm.contentsOfDirectory(atPath: left))?.count; spin(0.3); check((try? fm.contentsOfDirectory(atPath: left))?.count == size && Settings.sawTour.value, "after Skip, Kevin stops")
    delegate.open(URL(fileURLWithPath: dir + "/two")); check(delegate.readers.count == 1 && Settings.openFolders.value == [dir + "/two"].map { String(cString: realpath($0, nil)) } && !fm.fileExists(atPath: left), "a project takes the place of the practice folder, which isn't remembered (\(Settings.openFolders.value))")
    r.window?.close(); Settings.recentFolders.value = []; Settings.sawTour.value = false; closeProject()
}
