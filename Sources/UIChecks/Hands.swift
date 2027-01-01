import AppKit
import ReaderCore
@testable import ReaderUI

private var asked: [(rect: NSRect, cursor: NSCursor)] = []
private extension NSView {
    @objc func noteCursorRect(_ r: NSRect, cursor: NSCursor) { asked.append((r, cursor)) }
}
/// The places for which a view wants a cursor.
private func cursors(of v: NSView) -> [(rect: NSRect, cursor: NSCursor)] { asked = []; v.resetCursorRects(); defer { asked = [] }; return asked }
private func all(in v: NSView) -> [NSView] { v.isHidden ? [] : [v] + v.subviews.flatMap(all) }
private func hands(_ v: NSView) -> [NSRect] { cursors(of: v).filter { $0.cursor == .pointingHand }.map(\.rect) }
/// Whether the hand shows wherever a control on screen can be clicked.
private func missing(in root: NSView) -> [String] {
    all(in: root).compactMap { $0 as? NSControl }.filter { $0 is NSButton && !($0.superview is NSTableRowView) && $0.visibleRect.width > 1 && $0.isEnabled }
        .filter { b in !hands(b).contains { $0.insetBy(dx: -0.5, dy: -0.5).contains(b.visibleRect) } }.map { "\(type(of: $0)) \(($0 as? NSButton)?.title ?? "") \($0.toolTip ?? "")" }
}
private func event(_ type: NSEvent.EventType, at p: NSPoint, in v: NSView, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
}

/// Everything that can be clicked shows a hand, and nothing else does.
func checkHands() {
    let real = class_getInstanceMethod(NSView.self, #selector(NSView.addCursorRect(_:cursor:)))!, noted = class_getInstanceMethod(NSView.self, #selector(NSView.noteCursorRect(_:cursor:)))!
    method_exchangeImplementations(real, noted)
    defer { method_exchangeImplementations(real, noted) }
    openProject()
    openAndWait("src/util.ts"); reader.keepTab(); openAndWait("src/store.ts")
    write("src/store.ts", try! String(contentsOfFile: dir + "/src/store.ts", encoding: .utf8).replacingOccurrences(of: "return format(item)", with: "return format(item + 1)"))
    wait("the change is there") { reader.changes["src/store.ts"] != nil && !reader.isLoading }
    let root = window.contentView!
    window.layoutIfNeeded()
    check(missing(in: root).isEmpty, "every button in the window shows a hand: \(missing(in: root))")
    check(all(in: root).filter { $0 is NSButton }.count > 12, "there are many")
    let rows = all(in: reader.sidebar.outline).filter { $0 is NSTableRowView }
    check(rows.count > 3 && rows.allSatisfy { r in hands(r).contains { $0.contains(r.visibleRect) } }, "so do files")
    let tabs = reader.tabBar.subviews.flatMap(all).filter { String(describing: type(of: $0)) == "TabItem" }
    check(tabs.count == 2 && tabs.allSatisfy { !hands($0).isEmpty }, "and tabs")
    reader.titleBar.back.isEnabled = false
    check(hands(reader.titleBar.back).isEmpty, "but not a button that does nothing now")
    for v in [code.map, code.marks] as [NSView] { check(!hands(v).isEmpty, "and the \(type(of: v))") }

    // The code: text, but for rows in place of hidden lines
    func plain() -> Bool { let c = cursors(of: text); return !c.isEmpty && c.allSatisfy { $0.cursor == .iBeam } }
    check(plain(), "code can be selected")
    reader.toggleOnlyChanges(); wait(nil) { text.rows.contains { $0.kind == .gap } && !reader.isLoading }; window.layoutIfNeeded()
    let gap = text.rows.firstIndex { $0.kind == .gap }!, c = cursors(of: text), gapPlace = NSRect(x: text.visibleRect.minX, y: text.y(ofRow: gap), width: text.visibleRect.width, height: text.height(ofRow: gap))
    check(hands(text).contains(gapPlace), "a row in place of hidden lines shows a hand")
    func whole(_ c: [(rect: NSRect, cursor: NSCursor)]) -> Bool {
        let area = c.reduce(0) { $0 + $1.rect.width * $1.rect.height }, overlaps = c.indices.contains { i in c.indices.contains { j in i < j && !c[i].rect.intersection(c[j].rect).insetBy(dx: 0.1, dy: 0.1).isEmpty } }
        return !overlaps && abs(area - text.visibleRect.width * text.visibleRect.height) < 1
    }
    check(whole(c), "each place has one cursor")
    reader.toggleOnlyChanges(); wait(nil) { !text.rows.contains { $0.kind == .gap } && !reader.isLoading }

    // Names with ⌘
    openAndWait("src/util.ts")
    let at = shownCode.range(of: "format"), name = text.rects(for: at)[0], middle = NSPoint(x: name.midX, y: name.midY)
    text.showLink(at: middle)
    check(text.link == at && hands(text) == [name] && whole(cursors(of: text)), "with ⌘, a name shows a hand")
    let lined = draw().image; text.showLink(at: nil); let usual = draw().image
    check(lined.tiffRepresentation != usual.tiffRepresentation && text.link == nil && plain(), "and a line below it, until the key is let go")
    text.showLink(at: NSPoint(x: text.rects(for: NSRange(text.sheet.characters(ofRow: 0))).last!.maxX + 60, y: name.midY)); check(text.link == nil, "not beside the code")
    text.showLink(at: NSPoint(x: text.rects(for: shownCode.range(of: "{"))[0].midX, y: name.midY)); check(text.link == nil, "and not on a sign")
    text.mouseMoved(with: event(.mouseMoved, at: middle, in: text)); check(text.link == nil, "moving without ⌘ changes nothing")
    text.showLink(at: middle); text.mouseExited(with: event(.mouseMoved, at: .zero, in: text)); check(text.link == nil, "nor does a name stay marked when the pointer is gone")
    text.showLink(at: middle); openAndWait("src/store.ts"); check(text.link == nil, "or when another file is there")

    // Arrows beside functions
    openAndWait("src/util.ts"); window.layoutIfNeeded()
    let gutter = code.gutter, arrows = hands(gutter)
    check(arrows.count == 1 && arrows[0].width == gutter.bounds.width && abs(arrows[0].midY - gutter.convert(NSPoint(x: 0, y: text.y(ofRow: 0) + text.lineHeight / 2), from: text).y) < 1, "the number of a function shows a hand: \(arrows)")

    // The cross of a tab
    let close = tabButtons()
    check(close.count == 2 && close.filter { $0.alphaValue == 1 }.count == 1, "only the open tab shows its cross")
    let other = close.first { $0.alphaValue == 0 }!, item = other.superview!
    item.mouseEntered(with: event(.mouseMoved, at: .zero, in: item)); check(other.alphaValue == 1, "another shows it under the pointer")
    item.mouseExited(with: event(.mouseMoved, at: .zero, in: item)); check(other.alphaValue == 0, "and not after that")
    shot("h1-tabs")
    other.performClick(nil); wait("it closes its tab") { reader.desk.tabs.count == 1 }
    closeProject()
}
private var shownCode: NSString { String(decoding: text.text.shown, as: UTF16.self) as NSString }
private func tabButtons() -> [NSButton] { reader.tabBar.subviews.flatMap(all).compactMap { $0 as? NSButton } }
