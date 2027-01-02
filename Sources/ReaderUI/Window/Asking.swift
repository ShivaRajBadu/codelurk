import AppKit
import ReaderCore

/// Telling an agent something about the code, right where the code is. Decides when the box shows up, where it stands and
/// where its words go. There is one for each window.
final class Asking: NSObject {
    private unowned let reader: ReaderWindow
    let box = AskBox()
    /// The lines the box is about, and where they were chosen.
    private(set) var note: AgentNote?
    private(set) weak var side: CodeView?
    /// What was written and not sent, with the lines it is about.
    private var drafts: [AgentNote] = []
    private var timer: Timer?, monitor: Any?

    private var window: NSWindow? { reader.window }
    var isThere: Bool { box.superview != nil }
    var isOpen: Bool { isThere && box.isOpen }
    var hasKeyboard: Bool { isThere && (window?.firstResponder as? NSView)?.isDescendant(of: box) == true }

    init(_ reader: ReaderWindow) {
        self.reader = reader
        super.init()
        box.onWake = { [weak self] in if let self, box.isQuiet { open() } }
        box.onClose = { [weak self] in self?.close() }
        box.onResize = { [weak self] in if let self, isThere { place() } }
        box.onMove = { [weak self] in self?.move(by: $0) }
        box.onScroll = { [weak self] in (self?.side?.preview?.textView ?? self?.side?.textView)?.enclosingScrollView?.scrollWheel(with: $0) }
        box.onCopy = { [weak self] in if let words = $0 { self?.reader.copy(words) } else { self?.copyCode() } }
        box.onSend = { [weak self] in self?.send() }
        box.onAdd = { [weak self] in self?.add() }
        box.targets.target = self
        box.targets.action = #selector(chose)
        box.text.hint = "What should it know or change? ⇧↩ for a new line"
        let menu = NSMenu()
        menu.addItem(item("Stop Offering This") { [weak self] in self?.stopOffering() })
        box.menu = menu
    }
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    // MARK: When

    /// Seconds before the quiet line shows up. Often a selection is only on its way to something else.
    static var patience = 0.2
    /// Seconds that the last line can be read.
    static var farewell = 1.6

    /// What is chosen in the code, with nothing said about it yet.
    private func look() -> AgentNote? {
        let now = reader.sideInUse
        side = now
        return reader.desk.note(on: now.selectedLines(beside: now === reader.code ? nil : reader.code.textView.rows))?.about(now.selectedPart)
    }

    /// Something was selected with the mouse. One line offers to talk about it. It leaves the keyboard alone, so that copying works as
    /// always, and goes away as soon as somebody does anything else.
    func selected(_ e: NSEvent?) {
        if isOpen { return } // Somebody is writing, and looks something up.
        close()
        guard Settings.asksWhenSelecting.value, reader.sideInUse.selectsSomething else { return }
        findAgents()
        after(Self.patience) { [weak self] in self?.offer(e?.locationInWindow) }
    }
    /// - Parameter point: Where the pointer was, in the window.
    func offer(_ point: NSPoint? = nil) {
        guard !isOpen, let new = look(), let side, lines != nil else { return }
        note = new
        box.rest(draft(on: new) == nil ? "Type to tell \(agent.name)…" : "You were saying…", wishes: Array(wishes.prefix(2)))
        stand(near: point, height: 170, above: side.selectsUpward || new.removed)
        appear()
    }

    private func stopOffering() {
        close()
        if Settings.asksWhenSelecting.value { reader.toggleAsking() }
        reader.desk.notify("It’s off. You can turn it on again in the View menu")
    }

    /// Offers it for the lines that are shown next, as after a selection. For the tour.
    func offerNext() { isNext = true }
    private var isNext = false

    /// Opens the box for what is chosen, and gives it the keyboard.
    @discardableResult
    func open(_ heading: String? = nil, near point: NSPoint? = nil, withMenu: Bool = false) -> Bool {
        if goesOn { return true }
        let isOffered = isThere && box.isQuiet
        if !isOffered { close() }
        guard let new = isOffered ? note ?? look() : look(), let side else { return false }
        timer?.invalidate()
        note = new
        side.showWhatIsChosen()
        findAgents()
        let actions = withMenu ? actions : []
        addressee = nil
        usual = heading == nil ? "Tell \(agent.who)" : nil // Changes with the one it goes to.
        box.open(heading ?? usual!, about: new.spot, wishes: wishes, actions: actions)
        box.words = draft(on: new).map { drafts[$0].comment } ?? ""
        showAgents()
        if isOffered { place() } else { stand(near: point, height: box.wanted.height, above: new.removed) }
        appear()
        if !hasKeyboard { before = window?.firstResponder as? NSView }
        window?.makeFirstResponder(box.text)
        return true
    }
    /// Somebody who looked something up in the code goes on with what is in the box.
    private var goesOn: Bool { isOpen && box.hasWords && window?.makeFirstResponder(box.text) == true }
    /// A right click. Beside what can be said, the box then has what a menu would.
    func openMenu(_ e: NSEvent?) { if !open(near: e?.locationInWindow, withMenu: true) { reader.desk.writeNote(on: nil) } }

    /// Somebody types in the code. Nothing can be written there, but to an agent it can.
    func typed(_ e: NSEvent) {
        defer { reader.tour?.used(.typing) }
        if goesOn { box.text.keyDown(with: e); return }
        let isOffered = isThere && box.isQuiet
        guard isOffered ? open() : open(Self.refusal()) else { reader.desk.typed(); return }
        if box.hasWords, box.words.last?.isWhitespace == false { box.words += " " } // Goes on with what was left there.
        box.text.keyDown(with: e)
    }
    static var refusal = { Desk.refusals.randomElement()! }
    /// What can’t be done here becomes something to say.
    func say(_ words: String, _ heading: String) {
        let isWriting = goesOn
        guard isWriting || open(heading) else { reader.desk.typed(); return }
        if !isWriting, box.hasWords, box.words.last?.isWhitespace == false { box.words += " " }
        box.text.insertText(words, replacementRange: box.text.selectedRange())
    }
    func delete() { if goesOn { box.text.deleteBackward(nil) } else { say("Remove this.", "You can’t delete here. Your agent can.") } }
    /// For an error from the terminal, for example: it lands beside the line that it is about.
    func paste() { if let words = reader.pasteboard.string(forType: .string) { say(words, "You can’t paste here. Your agent can.") } }
    var canPaste: Bool { reader.pasteboard.availableType(from: [.string]) != nil }

    /// The box goes. What was written in it is there again when the same lines are chosen.
    func close(keeps: Bool = true) {
        timer?.invalidate()
        guard isThere else { return }
        if box.isOpen, let note { keep(keeps && box.hasWords ? box.words : nil, on: note) }
        giveKeyboardBack()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        NotificationCenter.default.removeObserver(self)
        box.removeFromSuperview()
        note = nil
    }
    /// What was written about these lines before, wherever they are by now.
    private func draft(on new: AgentNote) -> Int? { drafts.firstIndex { reader.desk.upToDate($0).isSame(as: new) } }
    private func keep(_ words: String?, on note: AgentNote) {
        let now = reader.desk.upToDate(note)
        if let i = draft(on: now) { drafts.remove(at: i) }
        if let words { drafts.append(now.saying(words)) }
    }
    private weak var before: NSView?
    private func giveKeyboardBack() {
        if !hasKeyboard { return }
        window?.makeFirstResponder(before?.window === window && before?.isHiddenOrHasHiddenAncestor == false ? before : reader.code.preview?.textView ?? reader.code.textView)
    }
    private func after(_ seconds: Double, _ what: @escaping () -> Void) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in what() }
    }

    /// What was written about the files of one folder means nothing in another.
    func folderChanged() {
        leave()
        root = reader.desk.workspace?.root
        drafts = root.flatMap { Self.left.removeValue(forKey: $0) } ?? []
        (agents, chosen) = ([.clipboard], nil)
        findAgents()
    }
    private var root: String?
    /// Drafts of folders that are closed for now.
    private static var left: [String: [AgentNote]] = [:]
    /// The window closes, or shows another folder. What was being written is there again with this one.
    func leave() {
        close()
        if let root, !drafts.isEmpty { Self.left[root, default: []] += drafts }
        drafts = []
    }

    /// Other code is on screen now, or the same after an edit.
    func codeChanged() {
        if isNext { isNext = false; findAgents(); offer(); return }
        // An agent may be adding lines above. The desk knows where each line has gone.
        note = note.map(reader.desk.followed); drafts = drafts.map(reader.desk.followed)
        guard isThere, let note, box.isOpen || box.isQuiet else { return }
        if box.isOpen { if !box.hasWords, reader.desk.current != note.path { close() }; return }
        // The lines may have moved, and the offer moves along.
        if let new = look(), new.path == note.path, new.code == note.code { self.note = new; follow() } else { close() }
    }

    // MARK: What the person does meanwhile

    private func watch() {
        if monitor != nil { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] e in
            guard let self else { return e }
            return sees(e) ? nil : e
        }
        let center = NotificationCenter.default
        if let clip = (side?.preview?.textView ?? side?.textView)?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            center.addObserver(self, selector: #selector(follow), name: NSView.boundsDidChangeNotification, object: clip)
            center.addObserver(self, selector: #selector(follow), name: NSView.frameDidChangeNotification, object: clip.documentView)
        }
        center.addObserver(self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: window?.contentView)
        center.addObserver(self, selector: #selector(left), name: NSWindow.didResignKeyNotification, object: window)
        center.addObserver(self, selector: #selector(back), name: NSWindow.didBecomeKeyNotification, object: window)
    }
    /// Another app is in front. What became of the words can still be read, and it waits there until somebody is back.
    @objc private func left() { if box.isQuiet { close() } else if !isOpen { timer?.invalidate() } }
    @objc private func back() { if isThere, !box.isOpen, !box.isQuiet { after(Self.farewell) { [weak self] in self?.close() } } }
    @objc private func resized() { if isOpen { place() } else { follow() } }

    private var wokeByClick = false
    /// Looks at a key or a click before anybody else. True if that was all it was for.
    func sees(_ e: NSEvent) -> Bool {
        guard isThere, e.window === window else { if !isOpen { close() }; return false }
        if e.type == .keyDown {
            let isPlain = e.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
            if box.isOpen {
                // The box hears it itself. After looking something up, the code has the keyboard.
                guard isPlain, e.charactersIgnoringModifiers == "\u{1B}", window?.firstResponder === (side?.preview?.textView ?? side?.textView) else { return false }
                close()
                return true
            }
            switch e.charactersIgnoringModifiers {
            case "\u{1B}" where isPlain: close(); return true
            case "\r" where isPlain && box.isQuiet, "\u{3}" where isPlain && box.isQuiet: open(); return true
            default: if !(box.isQuiet && e.isText) { close() }; return false
            }
        }
        // The second click of a double click is for the quiet line too, not for a button that is there by now.
        if e.type == .leftMouseDown { if e.clickCount == 1 { wokeByClick = box.isQuiet } else if wokeByClick, box.isOpen { return true } }
        // Words stay until they are sent or Escape is pressed. Without any, a click somewhere else is enough.
        if let all = box.superview, !box.frame.contains(all.convert(e.locationInWindow, from: nil)), !(box.isOpen && box.hasWords) { close() }
        return false
    }

    // MARK: Where

    /// The corner that is next to the lines: the top left one below them, the bottom left one above them.
    private var spot = NSPoint.zero, isAbove = false
    private static let gap: CGFloat = 6

    /// Where the lines are in the window. Nil if they aren't on screen.
    private var lines: NSRect? {
        guard let all = window?.contentView, let (view, place) = side?.selectionOnScreen else { return nil }
        return all.convert(place, from: view)
    }
    /// The part of the window that the box may cover.
    private var room: NSRect {
        let all = window?.contentView?.bounds ?? .zero
        return NSRect(x: 8, y: 8, width: all.width - 16, height: all.height - TitleBar.height - 12)
    }
    /// Stands next to the lines, never on them if that can be helped.
    /// - Parameter height: What it will need once it is open, so that it doesn't have to jump to the other side then.
    private func stand(near point: NSPoint?, height: CGFloat, above: Bool) {
        let room = room, r = lines ?? NSRect(x: room.midX - AskBox.width / 2, y: room.midY + height / 2, width: 1, height: 1)
        let below = r.minY - Self.gap - room.minY, over = room.maxY - r.maxY - Self.gap
        // Room for a comment of eight lines, if one side has it.
        let full = height + 112, need = !above && max(below, over) >= full ? full : height
        isAbove = over >= need ? above || below < need : below < need && over > below
        spot = NSPoint(x: point.flatMap { window?.contentView?.convert($0, from: nil).x }.map { $0 - 24 } ?? r.minX - 10, y: isAbove ? r.maxY + Self.gap : r.minY - Self.gap)
        place()
    }
    private func place() {
        let room = room
        box.most = room.height
        let size = box.wanted
        box.frame = NSRect(origin: NSPoint(x: max(room.minX, min(spot.x, room.maxX - size.width)), y: max(room.minY, min(isAbove ? spot.y : spot.y - size.height, room.maxY - size.height))), size: size)
    }
    private func move(by d: NSSize) {
        spot = NSPoint(x: box.frame.minX + d.width, y: (isAbove ? box.frame.minY : box.frame.maxY) + d.height)
        place()
    }
    /// The quiet line goes along with its lines, and out of sight with them. An open box stays where it is.
    @objc private func follow() {
        guard isThere, box.isQuiet else { return }
        guard let r = lines else { box.isHidden = true; return }
        box.isHidden = false
        spot.y = isAbove ? r.maxY + Self.gap : r.minY - Self.gap
        place()
    }
    private func appear() {
        box.isHidden = false
        guard !isThere, let all = window?.contentView else { return }
        all.addSubview(box)
        watch()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.duration = 0.12
        box.layer?.add(fade, forKey: "appear")
    }

    // MARK: What can be said and done

    private var wishes: [AskBox.Wish] {
        guard let note, let side else { return [] }
        typealias W = AskBox.Wish
        if note.removed { return [W(title: "Why?", words: "Why did you remove this?"), W(title: "Bring It Back", words: "Put this back.")] }
        let explain = W(title: "Explain", words: "Explain what this does, and why it’s here. Don’t change anything.")
        if note.commit != nil { return [explain, W(title: "Bring It Back", words: "Bring this back the way it was in this commit.")] }
        let fix = W(title: "Fix It", words: "Something is wrong here. Find out what, and fix it.")
        return [explain, fix] + (side.document.isProse ? [W(title: "Shorten", words: "Say this in fewer words.")] : [W(title: "Simplify", words: "Make this simpler, without changing what it does."), W(title: "Add a Test", words: "Write a test that fails if this breaks.")])
            + (side.choosesChanges ? [W(title: "Undo It", words: "Undo this change, and leave everything else as it is.")] : [])
    }

    private var actions: [AskBox.Action] {
        guard let side else { return [] }
        var out: [AskBox.Action] = []
        func add(_ title: String, _ keys: String, _ run: @escaping () -> Void) { out.append(AskBox.Action(title: title, keys: keys) { [weak self] in self?.close(); run() }) }
        let reader = reader, desk = reader.desk, words = side.selectedWords
        if words != nil { add("Copy Selection", "⌘C") { [weak self] in self?.copyCode(from: side) } }
        if !side.isPreviewing {
            if let name = side.sheet.name(at: side.sheet.selection.lowerBound) {
                add("Go to Definition", "⌃⌘J") { desk.goToDefinition(of: name) }
                add("Find Uses", "⌃⌘U") { desk.findUses(of: name) }
            }
            if side === reader.code { add("Who Changed This Line", "⌃⌘B") { desk.perform(.showBlame) } }
        }
        if side === reader.code { add("Copy Link to Line", "⇧⌘C") { desk.perform(.copyLink) } }
        if let words, words.count <= 200, !words.contains(where: \.isNewline) { add("Search in All Files", "⇧⌘F") { [weak reader] in reader?.show(SideList.search); reader?.typeSearch(words) } }
        return out
    }
    private func copyCode(from chosen: CodeView? = nil) {
        guard let side = chosen ?? side else { return }
        guard let page = side.preview?.textView else { side.textView.copy(nil); return }
        reader.pasteboard.clearContents()
        page.writeSelection(to: reader.pasteboard, types: page.writablePasteboardTypes)
    }

    // MARK: Who is told

    private(set) var agents = [Agent.clipboard]
    /// Who was chosen in this window. Several can have the same name.
    private var chosen: Agent?
    /// Who the open box is for. Sessions come and go while somebody writes, and the words must not end up with another one.
    private var addressee: Agent?
    /// The heading, if it only says whom this goes to.
    private var usual: String?
    var agent: Agent { agents.first { addressee?.isSame(as: $0) == true } ?? agents.first { chosen?.isSame(as: $0) == true } ?? agents.first { $0.id == Settings.agent.value } ?? agents.first ?? .clipboard }

    // Replaced in tests, which never talk to anybody's real agent.
    static var everybody: (String) -> [Agent] = { Agent.all(for: $0) }
    static var post: (String, String) -> Bool = { ClaudeSession.post($0, to: $1) }
    static var openLink: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    static var bring: (NSRunningApplication) -> Void = { $0.activate(options: []) }

    /// Looks who is there. That takes a few milliseconds, so nothing waits for it.
    func findAgents() {
        if let t = reader.tour, !t.isOver { agents = [.kevin]; return }
        guard let root = reader.desk.workspace?.root else { return }
        let find = Self.everybody
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let all = find(root)
            DispatchQueue.main.async {
                guard let self, self.reader.desk.workspace?.root == root, self.reader.tour?.isOver != false else { return }
                self.agents = all.isEmpty ? [.clipboard] : all
                guard self.isOpen else { return }
                let isGone = self.addressee.map { a in !self.agents.contains { $0.isSame(as: a) } } ?? false
                if isGone { self.addressee = nil }
                self.showAgents()
                self.addressee = self.agent
                if isGone { self.box.complain("That one has ended. Check who gets this") }
            }
        }
    }
    private func showAgents() {
        let menu = NSMenu(), now = agent
        func header(_ title: String) {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            if #available(macOS 14, *) { menu.addItem(.sectionHeader(title: title)) }
        }
        for (i, a) in agents.enumerated() {
            if i == 0 || a.group != agents[i - 1].group { header(a.group) }
            let item = NSMenuItem(title: a.title, action: nil, keyEquivalent: "")
            item.tag = i + 1 // Headers have 0.
            item.image = a.icon.map { let small = $0.copy() as! NSImage; small.size = NSSize(width: 16, height: 16); return small }
            menu.addItem(item)
        }
        box.targets.menu = menu
        box.targets.selectItem(withTag: 1 + (agents.firstIndex { $0.isSame(as: now) } ?? 0))
        agentChanged()
    }
    @objc private func chose() {
        let i = box.targets.selectedTag() - 1
        guard agents.indices.contains(i) else { return }
        (chosen, addressee, Settings.agent.value) = (agents[i], agents[i], agents[i].id)
        agentChanged()
        window?.makeFirstResponder(box.text)
    }
    private func agentChanged() {
        box.needsWords = agent.needsWords
        box.send.toolTip = agent.help
        if let old = usual, box.title.stringValue == old { usual = "Tell \(agent.who)"; box.title.stringValue = usual! }
        box.targetsChanged(agent.verb)
    }

    /// A message is on its way.
    private var isSending = false { didSet { box.text.isEditable = !isSending } }
    private func send() {
        guard let note, box.send.isEnabled, !isSending else { return }
        let words = box.words
        hand([reader.desk.upToDate(note).saying(words)]) { [weak self] said, more, isThere in
            guard let self else { return }
            if isThere { finish(said, more, about: note); reader.desk.onUse?(.comment) } else if isOpen { box.complain(said) } else { keep(words, on: note); reader.desk.notify(said) }
        }
    }
    private func add() {
        guard let note, box.hasWords else { return }
        reader.desk.add(reader.desk.upToDate(note).saying(box.words))
        finish("Added to your review", about: note)
    }
    private func finish(_ said: String, _ more: String = "", about note: AgentNote) {
        reader.announce(said)
        keep(nil, on: note)
        guard isOpen, let now = self.note, (now.path, now.code) == (note.path, note.code) else { return }
        giveKeyboardBack()
        box.words = ""
        box.finish(said, more)
        after(more.isEmpty ? Self.farewell : 2 * Self.farewell) { [weak self] in self?.close() }
    }

    /// Hands over what was collected, the same way as a single comment.
    func sendReview() {
        let all = reader.desk.review
        if all.isEmpty || isSending { return }
        if case .clipboard = agent.way { reader.desk.perform(.copyReview); return }
        hand(all) { [weak self] said, _, isThere in isThere ? self?.reader.desk.reviewIsOver(said, all) : self?.reader.desk.notify(said) }
    }

    /// What ⇧⌘E does now.
    var reviewTitle: String {
        let n = reader.desk.review.count, to = agent
        let what: String
        switch to.way {
        case .inbox, .kevin: what = "Send Review to \(to.name)"
        case .link: what = "Open Review in \(to.name)"
        case .terminal, .clipboard: what = "Copy Review"
        }
        return n == 0 ? what : "\(what) (\(n))"
    }
    /// The collected comments, and what can be done with them.
    var reviewMenu: NSMenu {
        let menu = NSMenu(), desk = reader.desk
        let all = item(reviewTitle) { [weak self] in self?.sendReview() }
        (all.keyEquivalent, all.keyEquivalentModifierMask) = ("e", [.command, .shift])
        menu.addItem(all)
        if case .clipboard = agent.way {} else { menu.addItem(item("Copy Review") { desk.perform(.copyReview) }) }
        menu.addItem(.separator())
        for note in desk.review {
            let one = NSMenuItem(title: "\(note.place.visible)  \(note.comment.replacingOccurrences(of: "\n", with: " ").visible.shortened(50))", action: nil, keyEquivalent: ""), more = NSMenu()
            more.addItem(item("Show") { desk.show(note) })
            more.addItem(item("Remove") { desk.remove(note) })
            one.submenu = more
            menu.addItem(one)
        }
        return menu
    }
    private func item(_ title: String, _ run: @escaping () -> Void) -> NSMenuItem { let i = NSMenuItem(title: title, action: #selector(runs), keyEquivalent: ""); i.target = self; i.representedObject = Run(run); return i }
    private final class Run { let run: () -> Void; init(_ run: @escaping () -> Void) { self.run = run } }
    @objc private func runs(_ item: NSMenuItem) { (item.representedObject as? Run)?.run() }

    /// - Parameter done: What became of it, more about that, and whether the words are where they belong.
    private func hand(_ notes: [AgentNote], _ done: @escaping (_ said: String, _ more: String, _ isThere: Bool) -> Void) {
        let to = agent, desk = reader.desk, what = notes.count == 1 ? "" : "\(notes.count) comments "
        let careful = desk.careful(notes)
        let without = zip(notes, careful).contains { $0.code != $1.code } ? "Without the lines, because they may be secret" : ""
        switch to.way {
        case .kevin: done("Kevin read it. He’s thinking", "", true)
        case .clipboard: reader.copy(AgentNote.text(careful)); done("Copied. Paste it to your agent", without, true)
        case .terminal(let app):
            reader.copy(AgentNote.text(careful))
            done("Copied. Paste it into \(to.title)", without, true)
            if let app { Self.bring(app) }
        case .link(let form):
            // Nobody hears back from a link. In case the other app asks something first and loses the words, they are on the clipboard.
            reader.copy(AgentNote.text(careful))
            let root = desk.workspace?.root ?? "/", whole = form.url(folder: root, careful)
            guard let url = whole ?? form.empty(folder: root) else { done("Too long to open there. Copied instead", "", false); return }
            if !Self.openLink(url) { done("\(to.name) didn’t open. Copied instead", "", false) }
            else if whole == nil { done("Opened \(to.name). Paste it there", "It’s too long for a link, so it’s copied", true) }
            else { done("Opened in \(to.name). Press Return there to send", "Copied too, in case it doesn’t show up there", true) }
        case .inbox(let inbox):
            let text = AgentNote.text(careful), post = Self.post
            isSending = true
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let isThere = post(text, inbox)
                DispatchQueue.main.async {
                    self?.isSending = false
                    if !isThere { self?.reader.copy(text) }
                    done(isThere ? "Sent \(what)to \(to.who)" : "\(to.name) didn’t answer. Copied instead", without, isThere)
                }
            }
        }
    }
}

extension NSEvent {
    /// Whether a key writes something, instead of doing something.
    var isText: Bool {
        guard type == .keyDown, modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        // The sign for an accent says nothing yet, but the letter after it will.
        guard let c = characters?.unicodeScalars.first?.value else { return charactersIgnoringModifiers?.isEmpty == false }
        return c > 32 && c != 127 && c != 160 && !(0xF700...0xF8FF).contains(c)
    }
}
