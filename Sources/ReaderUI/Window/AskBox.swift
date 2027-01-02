import AppKit
import ReaderCore

/// Where the reader tells the agent something about some lines.
///
/// After selecting with the mouse it is one quiet line beside the code that leaves the keyboard alone, so copying and the arrow keys
/// go on working. It opens as soon as somebody types, clicks on it or presses ⌘E. After a right click it also has what else can be
/// done with that place, as a menu would.
final class AskBox: NSView, NSTextViewDelegate {
    /// A request that is needed often.
    struct Wish { let title: String, words: String }
    /// Something to do with the place, other than talking about it.
    struct Action { let title: String, keys: String, run: () -> Void }

    static let width: CGFloat = 430
    private static let pad: CGFloat = 12, mostLines: CGFloat = 8
    private enum Form { case quiet, open, done }
    private var form = Form.quiet
    var isOpen: Bool { form == .open }
    var isQuiet: Bool { form == .quiet }

    private let storage = NSTextStorage(), scroll = NSScrollView()
    let text: AskText
    let eyes = Eyes(), title = NSTextField(labelWithString: ""), place = NSTextField(labelWithString: "")
    /// Where the words go.
    let targets = FlatPopUp()
    let add = FlatButton("Add to Review"), send = FlatButton("Send", isMain: true), cross = BarButton("xmark", size: 9.5, help: "Close", nil, nil)
    private(set) var wishes: [FlatButton] = [], actions: [ActionRow] = []
    private var sentences: [String] = []
    /// The size that everything in it takes.
    private(set) var wanted = NSSize.zero

    var onWake: (() -> Void)?, onSend: (() -> Void)?, onAdd: (() -> Void)?, onClose: (() -> Void)?
    /// Copies some words, or the code it is about.
    var onCopy: ((String?) -> Void)?
    /// It needs more or less room.
    var onResize: (() -> Void)?
    /// The quiet line is in the way of the wheel.
    var onScroll: ((NSEvent) -> Void)?
    /// It was pulled somewhere else.
    var onMove: ((NSSize) -> Void)?

    init() {
        let layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        text = AskText(frame: .zero, textContainer: container)
        super.init(frame: .zero)
        wantsLayer = true
        shadow = NSShadow()
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: 5)
        text.delegate = self
        text.onFocus = { [weak self] in self?.onWake?(); self?.needsDisplay = true }
        scroll.documentView = text
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        place.font = .systemFont(ofSize: 11)
        place.textColor = Theme.quietText
        for (l, cut) in [(title, NSLineBreakMode.byTruncatingTail), (place, .byTruncatingHead)] { l.lineBreakMode = cut; l.maximumNumberOfLines = 1 }
        targets.cell?.setAccessibilityLabel("Where it goes") // The cell is what is read out.
        for (b, action) in [(add, #selector(adds)), (send, #selector(sends)), (cross, #selector(closes))] as [(NSButton, Selector)] { b.target = self; b.action = action }
        add.keys = "⌘↩"
        add.toolTip = "Collect several comments, and hand them over together with ⇧⌘E"
        send.keys = "↩"
        for v in [eyes, title, place, scroll, targets, add, send, cross] as [NSView] { addSubview(v) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Comment for your agent")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// What is written in it.
    var words: String {
        get { text.string }
        set { text.string = newValue; text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0)); changes.removeAllActions(); update(); arrange(); text.scrollRangeToVisible(text.selectedRange()) }
    }
    var hasWords: Bool { words.contains { !$0.isWhitespace } }
    /// Whether code alone is of no use where it goes.
    var needsWords = false { didSet { update() } }
    private func update() { send.isEnabled = hasWords || !needsWords; add.isEnabled = hasWords }
    /// How high it may become.
    var most = CGFloat.greatestFiniteMagnitude { didSet { if most != oldValue, isOpen { arrange() } } }
    /// Only what was done in this box can be undone in it.
    private let changes = UndoManager()
    func undoManager(for view: NSTextView) -> UndoManager? { changes }

    // MARK: What it shows

    /// One line that says it is there, with what is wished for most.
    func rest(_ hint: String, wishes: [Wish] = []) { eyes.mood = .calm; fill(wishes, []); show(.quiet, hint, "") }
    /// What became of the words, after they have gone.
    func finish(_ what: String, _ more: String = "") { eyes.mood = .happy; fill([], []); show(.done, what, more) }
    func open(_ heading: String, about lines: String, wishes: [Wish], actions: [Action] = []) {
        eyes.mood = .calm
        fill(wishes, actions)
        show(.open, heading, lines)
        update()
        let all = [text, targets, add, send] + self.wishes + self.actions as [NSView]
        for (a, b) in zip(all, all.dropFirst() + [text]) { a.nextKeyView = b }
    }
    /// Something went wrong. What was written stays.
    func complain(_ what: String) { eyes.mood = .wide; title.stringValue = what; arrange() }
    private func fill(_ wishes: [Wish], _ actions: [Action]) {
        for v in self.wishes as [NSView] + self.actions { v.removeFromSuperview() }
        self.wishes = wishes.map { FlatButton($0.title, target: self, action: #selector(wished(_:))) }
        sentences = wishes.map(\.words)
        self.actions = actions.map(ActionRow.init)
        for v in self.wishes as [NSView] + self.actions { addSubview(v) }
    }
    private func show(_ form: Form, _ heading: String, _ lines: String) {
        self.form = form
        title.stringValue = heading
        title.textColor = form == .open ? Theme.text : Theme.panelText
        title.font = .systemFont(ofSize: 13, weight: form == .open ? .semibold : .regular)
        place.stringValue = lines
        for v in [scroll, targets, add, send, cross] as [NSView] { v.isHidden = form != .open }
        place.isHidden = lines.isEmpty
        arrange()
        window?.invalidateCursorRects(for: self)
    }

    @objc private func wished(_ b: NSButton) {
        guard let i = wishes.firstIndex(where: { $0 === b }) else { return }
        let wish = sentences[i]
        if isQuiet { onWake?() }
        window?.makeFirstResponder(text)
        let now = words.trimmingCharacters(in: .whitespacesAndNewlines)
        // A second one is said in place of the first. Each can be undone.
        text.breakUndoCoalescing()
        text.insertText(now.isEmpty || sentences.contains(now) ? wish : now + "\n" + wish, replacementRange: NSRange(location: 0, length: text.string.utf16.count))
    }
    @objc func sends() { onSend?() }
    @objc func adds() { onAdd?() }
    @objc private func closes() { onClose?() }

    // MARK: Size

    /// As high as what is written, up to some lines. From there on it scrolls.
    private func textHeight(_ room: CGFloat) -> CGFloat {
        let layout = text.layoutManager!, line = layout.defaultLineHeight(for: text.font!), edge = 2 * text.textContainerInset.height
        layout.ensureLayout(for: text.textContainer!)
        return max(line, min(layout.usedRect(for: text.textContainer!).height, Self.mostLines * line, room - edge)).rounded(.up) + edge
    }
    private var field: NSRect { scroll.frame.insetBy(dx: -1, dy: -1) }

    /// Puts everything in its place, from the top down. All of it ends at the same two edges.
    private func arrange() {
        let pad = Self.pad, inner = Self.width - 2 * pad, old = wanted
        title.sizeToFit()
        place.sizeToFit()
        if form == .done, !place.isHidden {
            eyes.frame = NSRect(x: pad, y: 11, width: 26, height: 26)
            title.frame.origin = NSPoint(x: eyes.frame.maxX + 10, y: 7)
            place.frame.origin = NSPoint(x: title.frame.minX, y: title.frame.maxY + 1)
            wanted = NSSize(width: max(title.frame.maxX, place.frame.maxX) + pad, height: 48)
        } else if form != .open {
            eyes.frame = NSRect(x: 8, y: 7, width: 20, height: 20)
            title.frame = NSRect(x: 35, y: ((34 - title.frame.height) / 2).rounded(), width: title.frame.width, height: title.frame.height)
            var right = title.frame.maxX + 12
            for b in wishes { b.frame = NSRect(origin: NSPoint(x: right, y: 6), size: NSSize(width: b.intrinsicContentSize.width, height: 22)); right = b.frame.maxX + 6 }
            wanted = NSSize(width: right, height: 34)
        } else {
            eyes.frame = NSRect(x: pad, y: pad, width: 32, height: 32)
            let x = eyes.frame.maxX + 10
            title.frame = NSRect(x: x, y: pad - 1, width: Self.width - pad - 24 - x, height: title.frame.height)
            place.frame = NSRect(x: x, y: title.frame.maxY + 1, width: title.frame.width, height: place.frame.height)
            cross.frame = NSRect(x: Self.width - pad - 20, y: pad - 3, width: 20, height: 20)
            scroll.frame.size.width = inner - 2
            text.frame.size.width = scroll.contentSize.width
            var y = eyes.frame.maxY + 10
            let height: CGFloat = 25, wish = wishes.first.map { $0.intrinsicContentSize.height + 14 } ?? 2, below = 2 + 8 + wish + height + pad
            // In a low window there is room for what else can be done, or for one more line of text, but not for everything.
            let list = actions.isEmpty ? 0 : CGFloat(actions.count) * 25 + 12, hasList = list > 0 && y + 2 * 32 + below + list <= most
            scroll.frame = NSRect(x: pad + 1, y: y + 1, width: inner - 2, height: textHeight(most - y - below - (hasList ? list : 0)))
            y = field.maxY + 8
            var left = pad
            for b in wishes { b.frame = NSRect(origin: NSPoint(x: left, y: y), size: b.intrinsicContentSize); left = b.frame.maxX + 6 }
            y += wish
            let right = Self.width - pad, sending = send.intrinsicContentSize.width + 8, adding = add.intrinsicContentSize.width
            send.frame = NSRect(x: right - sending, y: y, width: sending, height: height)
            add.frame = NSRect(x: send.frame.minX - 8 - adding, y: y, width: adding, height: height)
            targets.frame = NSRect(x: pad, y: y, width: min(targets.tight, add.frame.minX - 10 - pad), height: height)
            y += height + pad
            for a in actions { a.isHidden = !hasList }
            if hasList {
                y += 6
                for a in actions { a.frame = NSRect(x: 6, y: y, width: Self.width - 12, height: 25); y += 25 }
                y += 6
            }
            wanted = NSSize(width: Self.width, height: y)
        }
        needsDisplay = true
        if wanted != old { onResize?() }
    }
    /// Another way to send was chosen, or the list of them has changed.
    func targetsChanged(_ verb: String) { send.title = verb; if isOpen { arrange() } }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    private var radius: CGFloat { min(10, bounds.height / 3, bounds.width / 2) }

    override func draw(_ dirty: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        Theme.panel.setFill(); box.fill()
        Theme.border.setStroke(); box.stroke()
        guard isOpen else { return }
        let hasKeyboard = window?.firstResponder === text, edge = NSBezierPath(roundedRect: field.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        Theme.background.setFill(); edge.fill()
        (hasKeyboard ? Theme.accent : Theme.border).setStroke(); edge.stroke()
        if let first = actions.first, !first.isHidden { Theme.border.setFill(); NSRect(x: 0, y: first.frame.minY - 6, width: bounds.width, height: 1).fill() }
    }

    // MARK: Mouse

    private var pulled: NSPoint?
    override func mouseDown(with event: NSEvent) {
        if form == .quiet { onWake?() } else if isOpen { pulled = event.locationInWindow; window?.makeFirstResponder(text) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let last = pulled else { return }
        pulled = event.locationInWindow
        onMove?(NSSize(width: event.locationInWindow.x - last.x, height: event.locationInWindow.y - last.y))
    }
    override func mouseUp(with event: NSEvent) { pulled = nil }
    override func rightMouseDown(with event: NSEvent) { if isQuiet { super.rightMouseDown(with: event) } } // Never through to the code.
    override func menu(for event: NSEvent) -> NSMenu? { isQuiet ? menu : nil }
    override func scrollWheel(with event: NSEvent) { isOpen ? super.scrollWheel(with: event) : onScroll?(event) }
    /// The quiet line can be clicked anywhere.
    override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return isOpen || v == nil || v is FlatButton ? v : self }
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: form == .quiet ? .iBeam : .arrow) }

    // MARK: Keyboard

    func textDidChange(_ n: Notification) { update(); arrange() }
    func textView(_ v: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        // macOS calls it the same with and without Shift.
        case #selector(insertNewline(_:)): if text.lastKey?.modifierFlags.contains(.shift) == true { v.insertNewlineIgnoringFieldEditor(nil) } else if text.lastKey?.isARepeat != true { sends() }
        case #selector(insertTab(_:)): window?.selectKeyView(following: v)
        case #selector(insertBacktab(_:)): window?.selectKeyView(preceding: v)
        case #selector(cancelOperation(_:)): closes()
        default: return false
        }
        return true
    }
    override func cancelOperation(_ sender: Any?) { closes() }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if isOpen, e.charactersIgnoringModifiers == "\r", e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command { adds(); return true }
        // On some keyboards these are letters, such as the ż of ⌥Z. The menu would take them.
        if isOpen, window?.firstResponder === text, e.modifierFlags.contains(.option), e.isText { text.keyDown(with: e); return true }
        return super.performKeyEquivalent(with: e)
    }
}

/// The words in the box. Nothing in them is corrected or made prettier, since code may be quoted there.
final class AskText: NSTextView {
    /// Shown while nothing is written.
    var hint = "" { didSet { setAccessibilityPlaceholderValue(hint); needsDisplay = true } }
    var onFocus: (() -> Void)?

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        isRichText = false
        allowsUndo = true
        font = .systemFont(ofSize: 13)
        textColor = Theme.text
        insertionPointColor = Theme.text
        drawsBackground = false
        textContainerInset = NSSize(width: 9, height: 8)
        isVerticallyResizable = true
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        setAccessibilityLabel("Comment")
    }
    required init?(coder: NSCoder) { fatalError() }

    private(set) var lastKey: NSEvent?
    override func keyDown(with event: NSEvent) { lastKey = event; super.keyDown(with: event) }

    /// The code can still be copied while the box is open.
    private var box: AskBox? { superview?.superview?.superview as? AskBox }
    override func copy(_ sender: Any?) { box?.onCopy?(selectedRange().length > 0 ? (string as NSString).substring(with: selectedRange()) : nil) }
    override func cut(_ sender: Any?) { if selectedRange().length > 0 { copy(sender); delete(sender) } }
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool { item.action == #selector(copy(_:)) ? selectedRange().length > 0 || box?.onCopy != nil : super.validateUserInterfaceItem(item) }

    override func becomeFirstResponder() -> Bool { let did = super.becomeFirstResponder(); if did { onFocus?() }; return did }
    override func resignFirstResponder() -> Bool { let did = super.resignFirstResponder(); box?.needsDisplay = true; return did }
    override func draw(_ dirty: NSRect) {
        super.draw(dirty)
        if string.isEmpty { (hint as NSString).draw(at: textContainerOrigin, withAttributes: [.font: font!, .foregroundColor: Theme.quietText]) }
    }
}

/// A line in the box that does something at once, with its keys at the right.
final class ActionRow: HoverButton {
    private let run: () -> Void, keys: String

    init(_ a: AskBox.Action) {
        (run, keys) = (a.run, a.keys)
        super.init(frame: .zero)
        isBordered = false
        title = a.title
        target = self
        action = #selector(go)
        setButtonType(.momentaryChange)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func go() { run() }
    override func draw(_ dirty: NSRect) {
        if isInside || isHighlighted { Theme.chosen.setFill(); shape.fill() }
        let cut = NSMutableParagraphStyle(), size: CGFloat = 13
        cut.lineBreakMode = .byTruncatingMiddle
        let right = NSAttributedString(string: keys, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: isInside || isHighlighted ? Theme.panelText : Theme.quietText])
        let left = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: Theme.panelText, .paragraphStyle: cut]), x = bounds.maxX - 6 - right.size().width
        // The words begin and end where the field above does.
        left.draw(in: NSRect(x: 6, y: ((bounds.height - left.size().height) / 2).rounded(), width: x - 14, height: left.size().height))
        right.draw(at: NSPoint(x: x, y: ((bounds.height - right.size().height) / 2).rounded()))
    }
}
