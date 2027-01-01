import AppKit
import ReaderCore
@testable import ReaderUI

/// The window takes any size, whatever it shows. Rules for what is in it may be stronger than somebody's wish for a wide one
/// without anybody noticing, for that only shows on a screen that is wide enough.
func checkSizes() {
    // macOS itself makes none taller than the screen.
    let wide: [CGFloat] = [560, 720, 1100, 1556, 1557, 1710, 2560, 3440, 6016], high = [320, 700, NSScreen.screens[0].visibleFrame.height]
    func takes(_ what: String, _ r: ReaderWindow = reader, from least: CGFloat = 560) {
        let w = r.window!, usual = w.frame; var wrong: [String] = []
        for size in wide.filter({ $0 >= least }).map({ NSSize(width: $0, height: 700) }) + high.map({ NSSize(width: 1710, height: $0) }) {
            w.setFrame(NSRect(origin: usual.origin, size: size), display: false); w.layoutIfNeeded()
            if w.frame.size != size || w.contentView!.frame.width != size.width || r.titleBar.frame.width != size.width || r.statusBar.frame.width != size.width { wrong.append("\(Int(size.width))×\(Int(size.height)) became \(Int(w.frame.width))×\(Int(w.frame.height))") }
        }
        w.setFrame(usual, display: false); w.layoutIfNeeded()
        check(wrong.isEmpty, "\(what) \(wrong.joined(separator: ", "))")
    }
    let fresh = ReaderWindow(); fresh.window!.orderBack(nil)
    takes("the empty window takes any size", fresh)
    fresh.startTour(); fresh.window!.layoutIfNeeded(); takes("so does one with Kevin’s card", fresh, from: 720); fresh.window!.close()

    for name in (1...14).map({ "a file with a name that is not that short \($0).ts" }) { write(name, "let a = 1\n") }
    write("page.md", "# Title\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```mermaid\ngraph LR\n  A --> B\n```\n\n" + String(repeating: "word ", count: 400)); write("page.html", "<h1>Title</h1>"); write("table.csv", (0..<40).map { "column \($0)" }.joined(separator: ",") + "\n1\n")
    openProject()
    takes("one with a folder"); openAndWait("src/store.ts"); takes("one with code")
    for name in (1...14).map({ "a file with a name that is not that short \($0).ts" }) { reader.open(name); wait(nil) { !reader.isLoading }; reader.keep(name) }
    takes("one with many tabs")
    write("src/store.ts", (1...80).map { "// filler \($0)\(String(repeating: " more", count: $0 * 4))\n" }.joined()); wait(nil) { reader.changes["src/store.ts"] != nil }; openAndWait("src/store.ts")
    let find = NSMenuItem(); find.tag = NSTextFinder.Action.showFindInterface.rawValue; _ = code.find(find); takes("one that is being searched"); code.endFinding()
    reader.toggleWrapping(); wait(nil) { !reader.isLoading }; takes("one with wrapped lines"); reader.toggleWrapping(); wait(nil) { !reader.isLoading }
    reader.toggleSideBySide(); wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == false }; takes("one with both versions"); reader.toggleSideBySide(); wait(nil) { !reader.isLoading }
    reader.showChanged(); takes("one with the changes beside it"); reader.showSearch(); takes("with the search"); reader.showFiles(); reader.toggleSidebar(nil); takes("with nothing beside it"); reader.toggleSidebar(nil)
    for name in ["page.md", "page.html", "table.csv", "pic.png"] { openAndWait(name); wait(nil) { code.isPreviewing }; spin(0.1); takes("one with \(name)") }
    reader.notify("A long message. " + String(repeating: "word ", count: 120)); takes("one with a long message")

    // It looks the same on a wide screen: the box stays in the middle, and doesn't grow for ever.
    let title = reader.titleBar, usual = window.frame
    for width in [1100, 1710, 3440] as [CGFloat] {
        window.setFrame(NSRect(origin: usual.origin, size: NSSize(width: width, height: 700)), display: false); window.layoutIfNeeded()
        check(abs(title.search.frame.midX - width / 2) < 1 && title.search.frame.width == min(560, (width * 0.36).rounded()), "in a window of \(Int(width)), the box at the top is in the middle, \(Int(title.search.frame.width)) wide")
    }
    window.setFrame(usual, display: false)

    // Where the keyboard is when a window opens. Without this, macOS takes the first button, for those who walk through them with Tab.
    let other = ReaderWindow(); other.openFolder(dir); other.window!.orderBack(nil)
    check(other.window!.firstResponder === other.sidebar.outline, "the keyboard begins in the list of files (\(other.window!.firstResponder.map { String(describing: type(of: $0)) } ?? "nowhere"))"); other.window!.close()
    var loop: [NSView] = [reader.sidebar.outline]; while let next = loop.last?.nextKeyView, !loop.contains(next) { loop.append(next) }
    check([title.search, title.side, reader.activity.gear, reader.statusBar.live, text].allSatisfy { loop.contains($0) }, "and Tab goes on from there to everything else (\(loop.count))")
    /// A button that draws itself also has to say what shape it has, or the frame around it doesn't fit. macOS draws a plain HandButton.
    func buttons(_ v: NSView) -> [NSButton] { v.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons($0) } }
    let odd = buttons(window.contentView!).filter { NSStringFromClass(type(of: $0)).hasPrefix("ReaderUI.") && type(of: $0) != HandButton.self && $0.focusRingMaskBounds != $0.bounds }
    check(odd.isEmpty, "the frame around a chosen button has its shape \(odd.map { "\(type(of: $0)) \($0.title) \($0.accessibilityLabel() ?? "")" })")
    closeProject()
}
