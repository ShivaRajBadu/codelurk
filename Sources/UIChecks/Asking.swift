import AppKit
import ReaderCore
@testable import ReaderUI

/// Talking to an agent about the code: when the box shows up, where it is, and where its words end up.
func checkAsking() {
    openProject()
    let source = try! String(contentsOfFile: dir + "/src/store.ts", encoding: .utf8) + (1...80).map { "// after \($0)\n" }.joined()
    write("src/store.ts", source); wait(nil) { reader.changes["src/store.ts"] != nil }; reader.markAllRead(); wait("read so far") { reader.changes.isEmpty }
    write("src/store.ts", source.replacingOccurrences(of: "return format(item)", with: "return format(item + 1)"))
    write("guide.md", "# Guide\n\nSome words to read here.\n\nMore **words** below.\n"); write(".env", "KEY=hunter2\n"); write("spaces.txt", "a\n      \nb\n")
    wait(nil) { reader.changes["src/store.ts"] != nil && !reader.isLoading }; openAndWait("src/store.ts"); reader.reload(); wait(nil) { !reader.isLoading }
    let asking = reader.asking, box = asking.box, all = window.contentView!, size = all.bounds.size
    let patience = (Asking.patience, Asking.farewell); (Asking.patience, Asking.farewell) = (0.02, 30)
    defer { (Asking.patience, Asking.farewell) = patience; Handed.agents = [.clipboard]; Settings.asksWhenSelecting.value = true }
    func find(_ s: String, in t: CodeTextView = text) -> NSRect { let r = (t.string as NSString).range(of: s); return r.length == 0 ? .zero : t.rects(for: r)[0] }
    func middle(_ s: String, in t: CodeTextView = text) -> NSPoint { let r = find(s, in: t); return NSPoint(x: r.midX, y: r.midY) }
    func start(_ s: String) -> NSPoint { let r = find(s); return NSPoint(x: r.minX + 12, y: r.midY) }
    func right(_ r: NSRect) -> NSPoint { NSPoint(x: r.maxX - 1, y: r.midY) }
    func left(_ r: NSRect) -> NSPoint { NSPoint(x: r.minX + 1, y: r.midY) }
    /// As the system does it: a double click is two clicks, and the box sees each of them first.
    func click(_ p: NSPoint, _ clicks: Int = 1, _ flags: NSEvent.ModifierFlags = [], to end: NSPoint? = nil, in v: NSView = text) {
        for n in 1...clicks {
            _ = asking.sees(event(.leftMouseDown, at: p, in: v, flags, clicks: n)); if v.acceptsFirstResponder { window.makeFirstResponder(v) }; v.mouseDown(with: event(.leftMouseDown, at: p, in: v, flags, clicks: n))
            if let end, n == clicks { v.mouseDragged(with: event(.leftMouseDragged, at: end, in: v, flags, clicks: n)) }
            v.mouseUp(with: event(.leftMouseUp, at: end ?? p, in: v, flags, clicks: n))
        }
    }
    func rightClick(_ p: NSPoint, in v: NSView = text) { _ = asking.sees(event(.rightMouseDown, at: p, in: v)); v.rightMouseDown(with: event(.rightMouseDown, at: p, in: v)) }
    func selected() -> String { text.substring(text.selectedRange()) }
    var isOffered: Bool { asking.isThere && box.isQuiet && !box.isHidden }
    func offered(_ name: String) { wait(name) { isOffered } }
    func quiet(_ name: String) { spin(0.08); check(!asking.isThere, name) }
    func show(_ s: String) { let r = find(s); text.scroll(NSPoint(x: 0, y: r.minY - 200)); spin(0.02) }
    /// Where the lines are that the box is about.
    func lines(_ t: CodeTextView = text) -> NSRect { all.convert(t.rects(for: t.selectedRange()).reduce(NSRect.null) { $0.union($1) }, from: t) }
    show("save(item"); window.makeFirstResponder(text)

    check(NSPasteboard.general === board, "the real clipboard is out of reach")

    // Selecting
    click(start("format(item + 1"), 2); check(selected() == "format" && !asking.isThere, "a double click selects a word, and nothing is in the way yet")
    offered("then one line offers to talk about it")
    check(box.title.stringValue == "Type to tell your agent…" && window.firstResponder === text, "which leaves the keyboard alone (\(box.title.stringValue))")
    check(box.frame.maxY <= lines().minY && lines().minY - box.frame.maxY < 10 && abs(box.frame.minX - lines().minX) < 40, "it is right below the word (\(box.frame), \(lines()))"); shot("as1-quiet"); shot("as1-quiet-dark", dark: true)
    press("c", .command); check(copied() == "format" && !asking.isThere, "⌘C copies the word, as always, and the line goes")
    click(start("format(item + 1"), 3); offered("a triple click is for the whole line"); check(asking.note?.place == "src/store.ts:83", "it knows which one (\(asking.note?.place ?? "none"))")
    click(left(find("save(item")), to: right(find("return format(item + 1)"))); offered("dragging over several"); check(asking.note?.place == "src/store.ts:82-83" && box.frame.maxY <= lines().minY, "takes all of them (\(asking.note?.place ?? "none"))")
    click(right(find("return format(item + 1)")), to: left(find("export class"))); offered("dragging up"); check(asking.note?.place == "src/store.ts:81-83" && box.frame.minY >= lines().maxY, "offers it above, where the pointer is (\(box.frame), \(lines()))")
    click(middle("save(item")); quiet("a plain click says nothing"); click(middle("return format(item + 1)"), 1, .shift); offered("⇧-click selects up to there"); check(asking.note?.place == "src/store.ts:82-83", "from the cursor on (\(asking.note?.place ?? "none"))")
    press("\u{1B}"); quiet("Escape sends it away"); check(window.firstResponder === text && text.selectedRange().length > 0, "what is selected stays so")
    for (keys, flags) in [("\u{F703}", NSEvent.ModifierFlags.shift), ("a", .command)] { press(keys, flags); quiet("selecting with the keyboard isn't interrupted (\(keys == "a" ? "⌘A" : "⇧→"))") }
    click(start("format(item + 1"), 2); offered("again"); press("\u{F701}"); quiet("an arrow key goes on reading")
    click(start("format(item + 1"), 2); offered("and again"); let top = text.visibleRect.minY; press(" "); check(!asking.isThere && text.visibleRect.minY >= top, "so does the space bar"); show("save(item")
    openAndWait("spaces.txt"); text.setSelectedRange(NSRange(location: 2, length: 0)); click(NSPoint(x: text.place(of: 4).x, y: text.place(of: 4).y + 4), 2); quiet("nothing but spaces is nothing to talk about"); openAndWait("src/store.ts"); show("save(item")
    Settings.asksWhenSelecting.value = false; click(start("format(item + 1"), 2); quiet("who doesn't want that can switch it off"); Settings.asksWhenSelecting.value = true
    let menus = app.mainMenu!.items.compactMap(\.submenu).flatMap(\.items), toggle = menus.first { $0.title == "Offer to Comment When Selecting" }
    check(toggle.map { reader.validateMenuItem($0) && $0.state == .on } == true, "in the View menu"); reader.toggleAsking(); check(toggle.map { _ = reader.validateMenuItem($0); return $0.state == .off } == true && !Settings.asksWhenSelecting.value, "which says whether it is on"); reader.toggleAsking()

    // Typing
    click(start("format(item + 1"), 2); offered("selected once more"); press("w"); check(asking.isOpen && box.words == "w" && window.firstResponder === box.text && box.title.stringValue == "Tell your agent", "typing opens the box, and the first letter is in it (\(box.words))")
    for c in "hy?" { press(c) }; check(box.words == "why?" && box.place.stringValue == "src/store.ts:83 (“format” at column 12)", "the next ones follow (\(box.words), \(box.place.stringValue))"); shot("as2-open"); shot("as2-open-dark", dark: true)
    check(box.frame.maxY <= lines().minY, "the code it is about can be read meanwhile"); check(selected() == "format", "and stays selected")
    press("\u{1B}"); check(!asking.isThere && window.firstResponder === text, "Escape closes it, and the code has the keyboard again")
    click(start("format(item + 1"), 2); wait("the words aren't lost") { isOffered && box.title.stringValue == "You were saying…" }; press("x"); check(box.words == "why? x", "they are there when the same is selected again (\(box.words))")
    let old = text.string; box.words = ""; press("\u{1B}"); text.setSelectedRange(NSRange(location: (old as NSString).range(of: "save(item").location, length: 0)); press("n")
    check(asking.isOpen && Desk.refusals.contains(box.title.stringValue) && box.words == "n" && box.place.stringValue == "src/store.ts:82" && text.string == old, "who just types into the code hears why that is no use, and can say it to the agent (\(box.title.stringValue), \(box.place.stringValue))"); shot("as3-typed")
    press("\u{1B}"); press("\u{7F}"); check(!asking.isOpen || box.words != "\u{7F}", "a key without a sign writes nothing"); asking.close(keeps: false)
    text.setSelectedRange((old as NSString).range(of: "format(item + 1")); text.doCommand(by: #selector(NSResponder.deleteBackward(_:))); check(box.words.hasSuffix("Remove this.") && asking.isOpen, "the Delete key asks for it (\(box.words))"); asking.close(keeps: false)
    reader.copy("TypeError: x is null"); text.paste(nil); check(box.words == "TypeError: x is null" && asking.isOpen, "an error can be pasted to the line it is about"); asking.close(keeps: false)
    for (c, flags, isText) in [("a", NSEvent.ModifierFlags(), true), ("é", .option, true), ("A", .shift, true), ("", [], true), ("a", .command, false), ("a", .control, false), (" ", [], false), ("\u{A0}", .option, false), ("\r", [], false), ("\t", [], false), ("\u{1B}", [], false), ("\u{F700}", [], false), ("\u{7F}", [], false)] as [(String, NSEvent.ModifierFlags, Bool)] {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c.isEmpty ? "´" : c, isARepeat: false, keyCode: 0)!
        if e.isText != isText { check(false, "“\(c.debugDescription)” counts as \(isText ? "a letter" : "a command")") }
    }

    // A click somewhere else
    text.setSelectedRange((old as NSString).range(of: "format(item + 1")); reader.writeNote(); check(asking.isOpen && window.firstResponder === box.text, "⌘E opens it with the keyboard")
    click(middle("save(item")); check(!asking.isThere, "an empty box goes with a click somewhere else"); reader.writeNote(); for c in "wait" { press(c) }
    click(start("format(item + 1"), 2); spin(0.08); check(asking.isOpen && box.words == "wait" && box.place.stringValue == "src/store.ts:82" && window.firstResponder === text, "words stay, so that something can be looked up meanwhile (\(box.place.stringValue))")
    openAndWait("src/util.ts"); check(asking.isOpen && box.words == "wait", "also in another file"); reader.writeNote(); check(window.firstResponder === box.text, "⌘E goes back to them"); openAndWait("src/store.ts"); show("save(item"); asking.close(keeps: false)

    // A right click
    rightClick(start("format(item + 1")); check(selected() == "format" && asking.isOpen && window.firstResponder === box.text, "a right click opens the box for the word under the pointer")
    let titles = { box.actions.map(\.title) }
    check(titles() == ["Copy Selection", "Go to Definition", "Find Uses", "Who Changed This Line", "Copy Link to Line", "Search in All Files"], "with what else can be done there (\(titles()))"); shot("as4-right"); shot("as4-right-dark", dark: true)
    press("c", .command); check(copied() == "format" && asking.isOpen, "⌘C still means the code"); box.text.insertText("abc", replacementRange: NSRange(location: 0, length: 0)); box.text.setSelectedRange(NSRange(location: 1, length: 1)); press("c", .command); check(copied() == "b", "unless something is selected in the box"); asking.close(keeps: false)
    click(left(find("save(item")), to: right(find("return format(item + 1)"))); rightClick(middle("return format(item + 1)")); check(asking.note?.place == "src/store.ts:82-83", "inside a selection it is about all of that"); asking.close()
    click(middle("export class")); rightClick(NSPoint(x: text.rects(for: NSRange(text.sheet.characters(ofRow: 0))).last!.maxX + 300, y: middle("save(item").y)); check(asking.isOpen && asking.note?.place == "src/store.ts:82", "beside a line, about that line"); asking.close()
    _ = asking.sees(event(.leftMouseDown, at: start("format(item + 1"), in: text, .control)); text.mouseDown(with: event(.leftMouseDown, at: start("format(item + 1"), in: text, .control)); check(asking.isOpen && titles().count == 6, "⌃-click does the same"); asking.close()
    check(text.accessibilityPerformShowMenu() && asking.isOpen && titles().count > 3, "so does VoiceOver's menu"); asking.close()
    rightClick(start("format(item + 1")); box.actions.first { $0.title == "Copy Selection" }!.performClick(nil); check(copied() == "format" && !asking.isThere && window.firstResponder === text, "a click on Copy copies")
    rightClick(start("format(item + 1")); box.actions.first { $0.title == "Go to Definition" }!.performClick(nil); wait("Go to Definition goes there") { reader.current == "src/util.ts" && !reader.isLoading }; openAndWait("src/store.ts"); show("save(item")
    rightClick(start("format(item + 1")); box.actions.first { $0.title == "Find Uses" }!.performClick(nil); wait("Find Uses finds them") { reader.sidebar.tab == .search && reader.sidebar.search.matches.count >= 3 }
    rightClick(middle("item + 1")); box.actions.first { $0.title == "Search in All Files" }!.performClick(nil); wait("Search looks for the word") { reader.sidebar.search.field.stringValue == "item" }; reader.showChanged()
    rightClick(start("format(item + 1")); box.actions.first { $0.title == "Copy Link to Line" }!.performClick(nil); wait("Copy Link asks git, which has no address for it here") { reader.desk.notice?.contains("link") == true || reader.desk.notice?.contains("server") == true || reader.desk.notice?.contains("remote") == true }; if let n = reader.desk.notice { print("      " + n) }

    // Wishes
    func wish(_ title: String) { box.wishes.first { $0.title == title }!.performClick(nil) }
    let wishes = { box.wishes.map(\.title) }
    text.setSelectedRange((text.string as NSString).range(of: "return format(item + 1)")); reader.writeNote()
    check(wishes() == ["Explain", "Fix It", "Simplify", "Add a Test", "Undo It"], "what is wished for often needs no typing (\(wishes()))")
    wish("Explain"); spin(0.02); check(box.words.hasPrefix("Explain what this does") && window.firstResponder === box.text, "a click writes it"); wish("Undo It"); spin(0.02); check(box.words == "Undo this change, and leave everything else as it is.", "another click takes the other one")
    press("z", .command); check(box.words.hasPrefix("Explain"), "⌘Z goes back (\(box.words))"); box.text.insertText(" Briefly.", replacementRange: NSRange(location: box.words.utf16.count, length: 0)); wish("Simplify"); check(box.words.hasSuffix("Briefly.\nMake this simpler, without changing what it does."), "but own words are never thrown away (\(box.words))"); asking.close(keeps: false)
    text.setSelectedRange((text.string as NSString).range(of: "filler 80")); reader.writeNote(); check(!wishes().contains("Undo It"), "only what changed can be undone"); asking.close()
    let gone = (text.string as NSString).range(of: "return format(item)\n"); text.setSelectedRange(NSRange(location: gone.location, length: 6)); reader.writeNote(); check(wishes() == ["Why?", "Bring It Back"] && box.place.stringValue.contains("deleted"), "about deleted lines there is something else to say (\(wishes()), \(box.place.stringValue))"); shot("as5-deleted"); asking.close()
    click(start("format(item + 1"), 2); offered("the quiet line"); check(wishes() == ["Explain", "Fix It"], "has the first two"); wish("Explain"); check(asking.isOpen && box.words.hasPrefix("Explain"), "which open it, and wait for Return"); asking.close(keeps: false)

    // Everything in the box lines up, whatever is in it
    var odd: [String] = []
    func look(_ name: String) {
        window.layoutIfNeeded()
        let parts = ([box.eyes, box.title, box.place, box.cross, box.text.enclosingScrollView!, box.targets, box.add, box.send] + box.wishes + box.actions).filter { !$0.isHidden }, pad: CGFloat = 12
        for (i, a) in parts.enumerated() { for b in parts[(i + 1)...] where a.frame.insetBy(dx: 0.5, dy: 0.5).intersects(b.frame) { odd.append("\(name): \(type(of: a)) \(a.frame) on \(type(of: b)) \(b.frame)") } }
        let field = box.text.enclosingScrollView!.frame.insetBy(dx: -1, dy: -1)
        for (what, x) in [("eyes", box.eyes.frame.minX), ("field", field.minX), ("wishes", box.wishes.first?.frame.minX ?? pad), ("targets", box.targets.frame.minX)] where x != pad { odd.append("\(name): \(what) begins at \(x)") }
        for (what, x) in [("field", field.maxX), ("button", box.send.frame.maxX)] where x != box.bounds.width - pad { odd.append("\(name): \(what) ends at \(x)") }
        for v in parts where v.frame.maxX > box.bounds.width - 5 || v.frame.maxY > box.bounds.height - 5 || v.frame.minY < 5 { odd.append("\(name): \(type(of: v)) sticks out, \(v.frame) in \(box.bounds)") }
        if box.targets.frame.midY != box.send.frame.midY || box.add.frame.midY != box.send.frame.midY || box.add.frame.height != box.send.frame.height { odd.append("\(name): buttons aren't level") }
        for l in [box.title, box.place] where l.frame.height < l.intrinsicContentSize.height { odd.append("\(name): “\(l.stringValue)” is cut off") }
        if box.title.intrinsicContentSize.width > box.title.frame.width + 0.5 { odd.append("\(name): “\(box.title.stringValue)” doesn't fit") }
        if !all.bounds.insetBy(dx: 4, dy: 4).contains(box.frame) { odd.append("\(name): the box leaves the window, \(box.frame) in \(all.bounds)") }
        if box.frame.maxY > all.bounds.height - TitleBar.height { odd.append("\(name): the box covers the title bar") }
        if box.bounds.size != box.wanted { odd.append("\(name): \(box.bounds.size) instead of \(box.wanted)") }
    }
    let many = (1...30).map { "line \($0) of a long comment" }.joined(separator: "\n"), endless = String(repeating: "word ", count: 90)
    for w in [size, NSSize(width: 700, height: 420), NSSize(width: 560, height: 320)] {
        window.setContentSize(w); window.layoutIfNeeded(); spin(0.02)
        for at in ["filler 79", "export class", "return format(item + 1)", "filler 62"] {
            let r = find(at); text.scroll(NSPoint(x: 0, y: r.minY - (at == "filler 62" ? 4 : w.height / 2 - 60)))
            for withMenu in [false, true] {
                text.setSelectedRange((text.string as NSString).range(of: at)); withMenu ? rightClick(middle(at)) : reader.writeNote()
                for words in ["", "one line", "three\nshort\nlines", endless, many] { box.words = words; look("\(Int(w.width))×\(Int(w.height)) at \(at)\(withMenu ? " with menu" : ""), \(words.count) letters") }
                if w.height == 320 { shot("as6-small-\(withMenu ? "menu" : "words")-\(at.prefix(6))") }
                box.words = ""; asking.close()
            }
        }
    }
    check(odd.isEmpty, "everything lines up and nothing is cut off, in large and small windows (\(odd.count): \(odd.prefix(6)))")
    window.setContentSize(size); window.layoutIfNeeded(); show("save(item")
    for title in Desk.refusals + ["You can’t delete here. Your agent can.", "You can’t paste here. Your agent can.", "Too long to open there. Copied instead", "Claude Code didn’t answer. Copied instead", "Antigravity didn’t answer. Copied instead"] { reader.writeNote(); box.complain(title); if box.title.intrinsicContentSize.width > box.title.frame.width + 0.5 { check(false, "“\(title)” fits (\(box.title.intrinsicContentSize.width) in \(box.title.frame.width))") }; asking.close() }

    // Where it is
    text.scroll(NSPoint(x: 0, y: text.bounds.maxY)); spin(0.02); text.setSelectedRange((text.string as NSString).range(of: "return format(item + 1)")); reader.writeNote()
    check(!box.frame.intersects(lines()), "the box never covers its lines if there is room somewhere (\(box.frame), \(lines()))"); let still = box.frame; text.scroll(NSPoint(x: 0, y: text.visibleRect.minY - 60)); spin(0.05); check(box.frame == still, "an open box stays put while the code scrolls"); asking.close()
    show("save(item"); click(start("format(item + 1"), 2); offered("the quiet line once more"); let before = box.frame.minY, moved = text.visibleRect.minY; text.scroll(NSPoint(x: 0, y: moved + 40)); spin(0.05)
    check(abs(box.frame.minY - before - (text.visibleRect.minY - moved)) < 1 && text.visibleRect.minY != moved || text.visibleRect.minY == moved, "goes along with its line (\(box.frame.minY - before), \(text.visibleRect.minY - moved))"); text.scroll(.zero); spin(0.05); check(asking.isThere && box.isHidden, "and out of sight with it"); show("save(item"); spin(0.05); check(isOffered && box.frame.maxY <= lines().minY, "and back")
    let corner = box.frame.origin; press("m"); box.mouseDown(with: event(.leftMouseDown, at: NSPoint(x: 200, y: 20), in: box)); let here = box.convert(NSPoint(x: 200, y: 20), to: nil)
    box.mouseDragged(with: NSEvent.mouseEvent(with: .leftMouseDragged, location: NSPoint(x: here.x + 50, y: here.y + 30), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!); check(box.frame.minX > corner.x + 20, "it can be pulled away"); asking.close(keeps: false)

    // An agent goes on working
    click(start("format(item + 1"), 2); offered("selected while an agent is busy"); let now = try! String(contentsOfFile: dir + "/src/store.ts", encoding: .utf8)
    write("src/store.ts", "// new\n// lines\n" + now); wait(nil) { !reader.isLoading && code.document.rows.contains { $0.line == 0 && $0.kind == .added } }; spin(0.05)
    check(asking.isThere && asking.note?.place == "src/store.ts:85", "the offer stays with its line (\(asking.note?.place ?? "none"))"); press("h"); write("src/store.ts", "// more\n// new\n// lines\n" + now); wait(nil) { !reader.isLoading && code.document.rows.filter { $0.kind == .added }.count >= 4 }
    press("m"); press("\r"); check(copied().hasPrefix("hm\nsrc/store.ts:86 (“format” at column 12)\n"), "and the comment says where the line is now (\(copied().prefix(40)))"); write("src/store.ts", now); wait(nil) { !reader.isLoading && code.document.rows[0].kind == .same }; show("save(item"); asking.close()

    // Who is told
    func say(_ words: String, _ at: String = "return format(item + 1)") { asking.close(); text.setSelectedRange((text.string as NSString).range(of: at)); reader.writeNote(); box.words = words }
    say("one"); check(box.send.title == "Copy" && box.targets.titleOfSelectedItem == "Clipboard", "with nobody around, it is copied (\(box.send.title))"); press("\r")
    check(copied() == "one\nsrc/store.ts:83\n```\n    return format(item + 1)\n```\n" && box.title.stringValue == "Copied. Paste it to your agent" && box.eyes.mood == .happy && window.firstResponder === text && !asking.isOpen, "Return does it, and the box says so (\(box.title.stringValue))"); shot("as7-done")
    Asking.farewell = 0.05; say("two"); press("\r"); wait("then it goes") { !asking.isThere }; Asking.farewell = 30
    say("three"); press("\r", .shift); check(asking.isOpen && box.words == "three\n", "⇧Return makes a new line (\(box.words.debugDescription))"); press("\r", .command); check(reader.review.count == 1 && reader.review.last?.comment == "three\n" && box.title.stringValue == "Added to your review", "⌘Return keeps it for later"); asking.close()
    check(reader.statusBar.review.title == "1 comment" && !reader.statusBar.review.isHidden, "the bar at the bottom counts them"); say(" "); press("\r", .command); check(reader.review.count == 1, "but nothing empty"); asking.close()
    let inbox = dir + "/inbox.sock"
    func agent(_ id: String, _ name: String, _ title: String, _ way: Agent.Way) -> Agent { Agent(id: id, name: name, title: title, way: way) }
    Handed.agents = [agent("claude-code", "Claude Code", "Claude Code", .inbox(inbox)), agent("cursor", "Cursor", "Cursor", .link(PromptLink("cursor://x?text={text}", mostInAll: 400))), .clipboard]
    asking.findAgents(); wait("an agent at work in the folder is found") { asking.agents.count == 3 }
    reader.copy("mine"); say("Is this right?"); check(box.send.title == "Send" && box.targets.titleOfSelectedItem == "Claude Code", "and is the first to be told"); shot("as8-claude"); press("\r"); wait("it gets the words") { Handed.posts.count == 1 && box.title.stringValue == "Sent to Claude Code" }
    check(Handed.posts.last! == ("Is this right?\nsrc/store.ts:83\n```\n    return format(item + 1)\n```\n", inbox) && copied() == "mine", "what was said comes first, and the clipboard is left alone")
    say(""); check(!box.send.isEnabled, "without a word there is nothing to send"); press("\r"); spin(0.05); check(Handed.posts.count == 1, "also not with Return"); asking.close()
    Handed.isAnswered = false; say("Hello?"); press("\r"); wait("if it doesn't answer") { box.title.stringValue.hasPrefix("Claude Code didn’t answer") }; check(asking.isOpen && box.words == "Hello?" && copied().hasPrefix("Hello?\nsrc/store.ts:83") && box.eyes.mood == .wide, "the words stay, and are copied"); shot("as9-silent"); Handed.isAnswered = true; asking.close(keeps: false)
    say("Shorter"); box.targets.selectItem(withTitle: "Cursor"); _ = box.targets.sendAction(box.targets.action, to: box.targets.target); check(box.send.title == "Open" && window.firstResponder === box.text, "another one can be chosen"); press("\r")
    check(Handed.links.last?.absoluteString.hasPrefix("cursor://x?text=Shorter%0Asrc%2Fstore.ts%3A83") == true && box.title.stringValue == "Opened in Cursor. Press Return there to send" && !box.place.isHidden && copied().hasPrefix("Shorter\nsrc/store.ts:83\n```"), "and opens with the words, which are copied too, in case it loses them (\(Handed.links.last?.absoluteString ?? "nothing"), \(box.title.stringValue))")
    say("again"); check(box.targets.titleOfSelectedItem == "Cursor" && Settings.agent.value == "cursor", "the choice is remembered"); box.words = String(repeating: "long ", count: 200); let links = Handed.links.count; press("\r"); check(Handed.links.count == links && asking.isOpen && box.title.stringValue.hasPrefix("Too long") && copied().hasPrefix("long long"), "too much for a link is copied instead (\(box.title.stringValue))"); asking.close(keeps: false)
    shot("as9-too-long"); Handed.agents.insert(agent("new", "Claude Code", "New Claude Code Session", .link(PromptLink("cli://open?cwd={folder}&q={text}", mostText: 600))), at: 1); asking.findAgents(); wait(nil) { asking.agents.count == 4 }
    say(String(repeating: "much ", count: 200)); box.targets.selectItem(withTitle: "New Claude Code Session"); _ = box.targets.sendAction(box.targets.action, to: box.targets.target); press("\r")
    check(Handed.links.last?.absoluteString.hasSuffix("&q=") == true && Handed.links.last!.absoluteString.contains("codelurk-ui") && box.title.stringValue == "Opened Claude Code. Paste it there" && copied().hasPrefix("much much") && !asking.isOpen, "an app that knows the folder is opened there, and the words can be pasted (\(box.title.stringValue), \(Handed.links.last?.absoluteString ?? "none"))"); shot("as9-paste"); shot("as9-paste-dark", dark: true)
    say("x"); box.targets.selectItem(withTitle: "Cursor"); _ = box.targets.sendAction(box.targets.action, to: box.targets.target); asking.close(keeps: false)
    let linksNow = Handed.links.count; let menu = asking.reviewMenu; check(menu.items[0].title == "Open Review in Cursor (1)" && menu.items.contains { $0.title == "Copy Review" } && menu.items.contains { $0.title.contains("src/store.ts:83") && $0.submenu?.items.map(\.title) == ["Show", "Remove"] }, "the collected comments can be looked through (\(menu.items.map(\.title)))")
    reader.copyReview(); check(Handed.links.count == linksNow + 1 && reader.review.isEmpty && reader.statusBar.review.isHidden, "⇧⌘E hands them over the same way"); say("x"); box.targets.selectItem(withTitle: "Claude Code"); _ = box.targets.sendAction(box.targets.action, to: box.targets.target); asking.close(keeps: false)
    openAndWait("src/util.ts"); for s in ["a", "b"] { text.setSelectedRange(NSRange(location: 0, length: 6)); comment(s) }; asking.close(); openAndWait("src/store.ts")
    let item = asking.reviewMenu.items.first { $0.title.contains("util.ts:1  b") }!.submenu!.items; _ = item[0].target!.perform(item[0].action!, with: item[0]); wait("Show goes to the lines of one") { reader.current == "src/util.ts" && !reader.isLoading }; _ = item[1].target!.perform(item[1].action!, with: item[1]); check(reader.review.map(\.comment) == ["a"], "Remove takes it out"); reader.copyReview(); wait("one is sent like any other") { Handed.posts.last?.text.hasPrefix("a\nsrc/util.ts:1") == true && reader.review.isEmpty }
    func aboutKey(_ words: String, _ to: String? = nil) { openAndWait(".env"); text.setSelectedRange(NSRange(location: 0, length: 3)); reader.writeNote(); box.words = words; if let to { box.targets.selectItem(withTitle: to); _ = box.targets.sendAction(box.targets.action, to: box.targets.target) }; press("\r") }
    aboutKey("Is that the right key?"); wait("a file with secrets") { Handed.posts.last?.text.hasPrefix("Is that") == true }; check(Handed.posts.last!.text == "Is that the right key?\n.env:1\n" && !Handed.posts.contains { $0.text.contains("hunter2") }, "only says where, and never what is in it"); wait("and says so") { box.place.stringValue == "Without the lines, because they may be secret" && !box.place.isHidden }; shot("as13-secret"); asking.close()
    Handed.isAnswered = false; aboutKey("silent"); wait("nor in the copy that is made when nobody answers") { box.title.stringValue.hasPrefix("Claude Code didn’t answer") }; check(copied() == "silent\n.env:1\n", "the words and the place are (\(copied()))"); Handed.isAnswered = true; asking.close(keeps: false)
    Handed.agents.append(agent("aider", "Aider", "Aider in Terminal", .terminal(nil))); asking.findAgents(); wait(nil) { asking.agents.contains { $0.id == "aider" } }
    for (to, name) in [("Cursor", "a link"), ("Aider in Terminal", "a terminal"), ("Clipboard", "the clipboard")] { reader.copy("-"); aboutKey("to " + name, to); check(copied() == "to \(name)\n.env:1\n" && Handed.links.last?.absoluteString.contains("hunter2") != true, "nor for \(name) (\(copied()))"); asking.close(keeps: false) }
    say("x"); box.targets.selectItem(withTitle: "Claude Code"); _ = box.targets.sendAction(box.targets.action, to: box.targets.target); asking.close(keeps: false)

    // Beside the numbers
    openAndWait("src/store.ts"); show("save(item"); let gutter = code.gutter
    func beside(_ s: String, _ x: CGFloat) -> NSPoint { NSPoint(x: x, y: gutter.convert(middle(s), from: text).y) }
    let plus = gutter.bounds.width - 8
    text.mouseMoved(with: event(.mouseMoved, at: middle("save(item"), in: text)); check(gutter.pointed == text.row(at: (text.string as NSString).range(of: "save(item").location), "the line under the pointer gets a plus sign"); shot("as10-plus")
    gutter.mouseEntered(with: event(.mouseMoved, at: beside("save(item", 20), in: gutter)); shot("as10-plus-near"); gutter.mouseExited(with: event(.mouseMoved, at: .zero, in: gutter)); check(gutter.pointed == nil, "until it leaves")
    click(beside("save(item", plus), in: gutter); check(asking.isOpen && asking.note?.place == "src/store.ts:82" && window.firstResponder === box.text, "a click on it opens the box for that line (\(asking.note?.place ?? "none"))"); asking.close()
    click(beside("save(item", plus), to: beside("return format(item + 1)", plus), in: gutter); check(asking.isOpen && asking.note?.place == "src/store.ts:82-83", "pulling it down takes more lines (\(asking.note?.place ?? "none"))"); click(beside("export class", plus), 1, .shift, in: gutter); check(asking.note?.place == "src/store.ts:81-82", "⇧ adds lines (\(asking.note?.place ?? "none"))"); asking.close()
    click(left(find("save(item")), to: right(find("return format(item + 1)"))); click(beside("save(item", plus), in: gutter); check(asking.note?.place == "src/store.ts:82-83", "what is selected already is kept"); asking.close()
    click(beside("save(item", 24), in: gutter); offered("a click on a number selects its line"); check(selected() == "  save(item: string) {\n" && window.firstResponder === text, "like in other apps (\(selected()))"); asking.close()

    // The earlier version
    Settings.sideBySide.value = true; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == false }; let old2 = reader.oldCode!.textView; old2.scroll(NSPoint(x: 0, y: find("return format(item)", in: old2).minY - 100)); spin(0.05); window.makeFirstResponder(old2)
    click(middle("return format(item)", in: old2), 3, in: old2); offered("lines of the earlier version can be talked about"); check(wishes() == ["Why?", "Bring It Back"], "and were deleted (\(asking.note?.place ?? "none"), \(wishes()))"); press("w"); check(asking.isOpen && asking.side === reader.oldCode && asking.note?.removed == true && reader.sideInUse === reader.oldCode, "typing works there too"); shot("as11-sides"); asking.close(keeps: false); check(window.firstResponder === old2, "and the keyboard goes back to that side")
    Settings.sideBySide.value = false; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == true }

    // A formatted page
    openAndWait("guide.md"); if code.preview == nil { reader.togglePreview(); wait(nil) { !reader.isLoading && code.preview != nil } }; let page = code.preview!.textView!; window.makeFirstResponder(page); spin(0.1)
    func onPage(_ s: String) -> NSPoint { let r = (page.string as NSString).range(of: s), g = page.layoutManager!.glyphRange(forCharacterRange: r, actualCharacterRange: nil), b = page.layoutManager!.boundingRect(forGlyphRange: g, in: page.textContainer!); return NSPoint(x: b.midX + page.textContainerOrigin.x, y: b.midY + page.textContainerOrigin.y) }
    func clickPage(_ s: String, _ n: Int) { for k in 1...n { _ = asking.sees(event(.leftMouseDown, at: onPage(s), in: page)); app.postEvent(event(.leftMouseUp, at: onPage(s), in: page, clicks: k), atStart: true); page.mouseDown(with: event(.leftMouseDown, at: onPage(s), in: page, clicks: k)) } }
    clickPage("words to", 2); offered("selecting works on a formatted page"); check(asking.note?.place == "guide.md:3", "and knows the line in the file (\(asking.note?.place ?? "none"))"); shot("as12-page"); press("o"); press("k"); check(asking.isOpen && box.words == "ok" && wishes().contains("Shorten"), "typing too (\(box.words), \(wishes()))"); asking.close(keeps: false); check(window.firstResponder === page, "the page has the keyboard again")
    rightClick(onPage("below"), in: page); check(asking.isOpen && asking.note?.place == "guide.md:5" && titles() == ["Copy Selection", "Copy Link to Line", "Search in All Files"], "and the right click (\(asking.note?.place ?? "none"), \(titles()))"); box.actions[0].performClick(nil); check(copied() == "below", "which copies the word (\(copied()))")

    // Real sessions, as Claude Code describes them
    let sessions = dir + "/no-sessions", name = "s.sock"; try! fm.createDirectory(atPath: sessions, withIntermediateDirectories: true)
    let socketPath = "/tmp/codelurk-\(getpid())-" + name; var heard = Data(); let isHeard = DispatchSemaphore(value: 0)
    let listener = socket(AF_UNIX, SOCK_STREAM, 0); var address = sockaddr_un(); address.sun_family = sa_family_t(AF_UNIX); withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: socketPath.utf8) }
    check(withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } } == 0 && listen(listener, 4) == 0, "an inbox for the check")
    Thread { let fd = accept(listener, nil, nil); var bytes = [UInt8](repeating: 0, count: 65_536); while true { let n = read(fd, &bytes, bytes.count); if n <= 0 { break }; heard.append(contentsOf: bytes[..<n]) }; close(fd); isHeard.signal() }.start()
    func session(_ file: String, _ pid: pid_t, _ cwd: String, _ socket: String, _ more: String = "") { try! "{\"pid\":\(pid),\"cwd\":\"\(cwd)\",\"messagingSocketPath\":\"\(socket)\",\"kind\":\"interactive\",\"name\":\"\(file)\",\"unknown\":{\"a\":[1]}\(more)}".write(toFile: sessions + "/\(file).json", atomically: true, encoding: .utf8) }
    session("here", getpid(), dir, socketPath); session("gone", crashed(), dir, socketPath); session("no-socket", getpid(), dir, dir + "/guide.md"); try! "{broken".write(toFile: sessions + "/broken.json", atomically: true, encoding: .utf8); try! "x".write(toFile: sessions + "/1.key", atomically: true, encoding: .utf8)
    check(ClaudeSession.open.map(\.name) == ["here"], "only sessions that run and have an inbox count (\(ClaudeSession.open.map { $0.name ?? "" }))")
    let began = Date(), found = Agent.all(for: dir); print("      everybody found in \(Int(Date().timeIntervalSince(began) * 1000)) ms: \(found.count)")
    check(found.first?.title == "Claude Code" && found.first?.id == "claude-code" && found.last?.id == "clipboard", "the one in this folder is the first, and the clipboard the last")
    session("below", getpid(), dir + "/src", socketPath, ",\"updatedAt\":5"); session("above", getpid(), (dir as NSString).deletingLastPathComponent, socketPath, ",\"updatedAt\":9"); session("elsewhere", getpid(), "/usr", socketPath)
    check(Agent.all(for: dir).filter { $0.id == "claude-code" && $0.title.hasPrefix("Claude Code: ") }.map(\.title) == ["Claude Code: here", "Claude Code: above", "Claude Code: below"], "several are told apart, the nearest first, and others don't count (\(Agent.all(for: dir).map(\.title)))")
    let odd2 = "“quotes” \"and\" \\ back\nnext line \u{1F440}"; check(ClaudeSession.post(odd2, to: socketPath), "a message goes into the inbox"); _ = isHeard.wait(timeout: .now() + 5); close(listener); unlink(socketPath)
    let line = String(decoding: heard, as: UTF8.self), json = (try? JSONSerialization.jsonObject(with: heard)) as? [String: Any], message = json?["message"] as? [String: Any]
    check(line.hasSuffix("}\n") && line.dropLast().contains("\n") == false && json?["type"] as? String == "user" && message?["role"] as? String == "user" && message?["content"] as? String == odd2, "as one line that says exactly that (\(line))")
    check(!ClaudeSession.post("x", to: socketPath) && !ClaudeSession.post("x", to: "/tmp/" + String(repeating: "long", count: 40)), "nobody there is noticed")
    check(Processes.name(["claude", "-c"]) == "claude" && Processes.name(["node", "--flag=1", "/opt/bin/codex.js", "x"]) == "codex" && Processes.name(["/usr/bin/python3", "/x/aider"]) == "aider" && Processes.name(["-zsh"]) == "-zsh" && Processes.name([]) == "", "programs are known by what people type")
    check(Processes.words(getpid()) == CommandLine.arguments && Processes.folder(getpid()).map { realpath($0, nil).map { String(cString: $0) } } == realpath(fm.currentDirectoryPath, nil).map { String(cString: $0) } && Processes.words(1).isEmpty, "and where they are")
    check(Handed.posts.allSatisfy { $0.inbox == inbox }, "nothing went to anybody else")
    try? fm.removeItem(atPath: sessions); asking.close(); Settings.agent.value = ""; closeProject()
}
