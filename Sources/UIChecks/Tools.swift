import AppKit
import ReaderCore
@testable import ReaderUI

/// Images, definitions, symbols and comments for an agent.
func checkTools() {
    openProject()
    // Images
    openAndWait("pic.png")
    check(code.document.image != nil && !code.imageView.isHidden && code.document.message?.hasPrefix("3000 × 1500") == true && max(code.document.image!.size.width, code.document.image!.size.height) <= 2000, "image shown, decoded at screen size")
    window.layoutIfNeeded()
    check(window.frame.width <= 1200 && !code.imageView.frame.intersects(code.message.frame), "image fits the window")
    shot("8-image")
    openAndWait("fake.png"); check(code.document.image == nil && text.string.hasPrefix("not an image") && code.imageView.isHidden, "text named like an image")

    // Go to definition, by real ⌘-click
    func click(_ needle: String, _ flags: NSEvent.ModifierFlags) {
        let r = (text.string as NSString).range(of: needle)
        let g = text.layoutManager!.boundingRect(forGlyphRange: text.layoutManager!.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: text.textContainer!)
        text.scrollRangeToVisible(r)
        let p = text.convert(NSPoint(x: g.minX + text.textContainerOrigin.x + 10, y: g.midY + text.textContainerOrigin.y), to: nil)
        text.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
    openAndWait("src/store.ts")
    code.scroll.contentView.scroll(to: NSPoint(x: 0, y: text.y(ofRow: 60)))
    click("format(item)", .command)
    wait("⌘-click opens the definition, in the same language") { reader.current == "src/util.ts" && !reader.isLoading }
    check((text.string as NSString).substring(with: text.selectedRange()) == "format", "definition selected")
    reader.goBack(); wait(nil) { !reader.isLoading }
    check(reader.current == "src/store.ts" && code.topLine > 0, "back returns to the same place (line \(code.topLine + 1))")
    reader.goForward(); wait("forward") { reader.current == "src/util.ts" && !reader.isLoading }
    openAndWait("src/c.ts")
    let pane = reader.sidebar.search
    click("same()", .command); wait("several definitions are listed") { pane.matches.map(\.path) == ["src/a.ts", "src/b.ts"] }
    check(pane.summary.stringValue.contains("2 definitions"), "list explained")
    shot("9-definitions")
    click("format('a')", [.command, .shift]); wait("⇧⌘-click finds uses, whole words only") { !pane.isSearching && pane.matches.map(\.path) == ["src/c.ts", "src/store.ts", "src/util.ts", "util.py"] }
    reader.goToDefinition(of: "nothingLikeThis"); wait("missing definition explained") { reader.status.stringValue.contains("No definition of") }
    let backCount = 5; for _ in 0..<(backCount * 10) { reader.goBack() }; wait(nil) { !reader.isLoading }
    check(!reader.validateMenuItem(NSMenuItem(title: "", action: #selector(ReaderWindow.goBack), keyEquivalent: "")), "back stops at the start")

    // Symbols and lines
    openAndWait("src/store.ts"); reader.showSymbols()
    check(reader.quickOpen.results == ["Store", "save"], "symbols listed")
    reader.quickOpen.field.stringValue = "sav"; reader.quickOpen.search(); reader.quickOpen.openSelected()
    wait("symbol opens its line") { !reader.isLoading && code.selectedLines()?.first == 82 }
    reader.showGoToLine(); reader.quickOpen.field.stringValue = "3"; reader.quickOpen.openSelected()
    wait("go to line") { !reader.isLoading && code.selectedLines()?.first == 3 }
    reader.showGoToLine(); reader.quickOpen.field.stringValue = "99999"; reader.quickOpen.openSelected()
    wait("line past the end goes to the last") { !reader.isLoading && code.selectedLines()?.first == 85 }
    reader.showQuickOpen(); wait("finder still lists files afterwards") { reader.quickOpen.results.contains("src/util.ts") }; reader.quickOpen.close()

    // Comments for an agent
    text.setSelectedRange((text.string as NSString).range(of: "  save(item: string) {\n    return format(item)\n"))
    let sel = code.selectedLines()!
    check(sel.first == 82 && sel.last == 83 && !sel.removed, "selected lines numbered")
    reader.writeNote(); _ = reader.note!.view; reader.note!.field.stringValue = "Handle empty items"
    if let shots { spin(0.4); let v = reader.note!.view, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/10-note.png")) }
    reader.note!.copyNote()
    check(copied() == "src/store.ts:82-83\n```\n  save(item: string) {\n    return format(item)\n```\nHandle empty items\n", "comment copied with file and lines")
    for c in ["one", "two"] { reader.writeNote(); _ = reader.note!.view; reader.note!.field.stringValue = c; reader.note!.addNote() }
    check(reader.review.count == 2, "comments collected"); reader.copyReview()
    check(copied().hasPrefix("Please address these 2 review comments") && copied().contains("two") && reader.review.isEmpty, "review copied together")
    reader.copyPath(); check(copied() == "src/store.ts", "path copied")
    closeProject()
}
