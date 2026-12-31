import AppKit
import ReaderCore

/// Selecting and copying, with the mouse and the keyboard.
extension CodeTextView: NSMenuItemValidation {
    enum Step { case character, word, row, rowEdge, page, text }

    func selectedRange() -> NSRange { NSRange(location: min(anchor, head), length: abs(anchor - head)) }
    func setSelectedRange(_ range: NSRange) { select(from: range.location, to: NSMaxRange(range)) }

    private func select(from anchor: Int, to head: Int) {
        self.anchor = min(max(0, anchor), text.units.count)
        self.head = min(max(0, head), text.units.count)
        showsCursorLine = true
        needsDisplay = true
        NSAccessibility.post(element: self, notification: .selectedTextChanged)
    }

    // MARK: Focus

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    var isActive: Bool { window?.isKeyWindow == true && window?.firstResponder === self }

    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        let names = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification]
        for name in names { NotificationCenter.default.removeObserver(self, name: name, object: nil) }
        if let new { for name in names { NotificationCenter.default.addObserver(self, selector: #selector(focusChanged), name: name, object: new) } }
    }
    /// A selection looks different in a window that isn't in use.
    @objc private func focusChanged() { needsDisplay = true }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let i = index(at: convert(event.locationInWindow, from: nil)), flags = event.modifierFlags
        if flags.contains(.command), let name = name(at: i) { onNameClick?(name, flags.contains(.shift)); return }
        if event.clickCount == 1, rows.indices.contains(row(at: i)), rows[row(at: i)].kind == .gap { onGap?(row(at: i)); return }
        goalX = nil
        dragStep = event.clickCount == 1 ? .character : event.clickCount == 2 ? .word : .row
        if flags.contains(.shift) {
            dragStart = NSRange(location: anchor, length: 0)
            extend(to: i)
        } else {
            dragStart = unit(dragStep, around: i)
            setSelectedRange(dragStart)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        lastDrag = event
        extend(to: index(at: convert(event.locationInWindow, from: nil)))
        // Past the edge, keep scrolling even while the pointer rests.
        if dragTimer == nil {
            dragTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
                guard let self, let event = self.lastDrag, self.autoscroll(with: event) else { return }
                self.extend(to: self.index(at: self.convert(event.locationInWindow, from: nil)))
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        dragTimer?.invalidate()
        dragTimer = nil
        lastDrag = nil
    }

    /// Grows the selection by whole words or rows after a double or triple click.
    private func extend(to index: Int) {
        let end = unit(dragStep, around: index)
        if end.location < dragStart.location { select(from: NSMaxRange(dragStart), to: end.location) }
        else { select(from: dragStart.location, to: max(NSMaxRange(end), NSMaxRange(dragStart))) }
    }

    private func unit(_ step: Step, around index: Int) -> NSRange {
        guard !rows.isEmpty else { return NSRange() }
        switch step {
        case .word: return word(at: index)
        case .row:
            let r = characters(ofRow: row(at: index))
            return NSRange(location: r.location, length: min(r.length + 1, text.units.count - r.location))
        default: return NSRange(location: index, length: 0)
        }
    }

    // MARK: Words

    private enum Class { case name, space, other }
    private func kind(_ i: Int) -> Class {
        let c = text.units[i]
        if (c | 32) &- 97 < 26 || c &- 48 < 10 || c == 95 || c == 36 || c > 127 { return .name }
        return c == 32 || c == 9 ? .space : .other
    }

    /// The name, gap or single sign at a place, inside its row.
    private func word(at index: Int) -> NSRange {
        let r = characters(ofRow: row(at: index))
        guard r.length > 0 else { return r }
        // Just behind a name still means that name.
        let i = index == NSMaxRange(r) || (index > r.location && kind(index) != .name && kind(index - 1) == .name) ? index - 1 : index
        let k = kind(i)
        if k == .other { return NSRange(location: i, length: 1) }
        var a = i, b = i + 1
        while a > r.location, kind(a - 1) == k { a -= 1 }
        while b < NSMaxRange(r), kind(b) == k { b += 1 }
        return NSRange(location: a, length: b - a)
    }

    /// The identifier around a place.
    func name(at index: Int) -> String? {
        guard !rows.isEmpty else { return nil }
        let r = word(at: index)
        guard r.length > 0, r.length <= 200, kind(r.location) == .name, text.units[r.location] &- 48 >= 10 else { return nil }
        return substring(r)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if ["\r", "\u{3}"].contains(event.charactersIgnoringModifiers), showsCursorLine, !rows.isEmpty, rows[row(at: head)].kind == .gap { onGap?(row(at: head)) }
        else if event.charactersIgnoringModifiers == " ", event.modifierFlags.isDisjoint(with: [.command, .control, .option]) { page(forward: !event.modifierFlags.contains(.shift)) }
        else { interpretKeyEvents([event]) }
    }
    /// Nothing can be typed here. Whoever tries is told.
    override func insertText(_ string: Any) { if let onType { onType() } else { NSSound.beep() } }

    private static let moves: [Selector: (step: Step, isForward: Bool, extends: Bool)] = {
        var out: [Selector: (Step, Bool, Bool)] = [:]
        for (names, step) in [(["Left", "Backward"], Step.character), (["WordLeft", "WordBackward"], .word), (["Up"], .row), (["ToBeginningOfLine", "ToLeftEndOfLine", "ToBeginningOfParagraph"], .rowEdge), (["ToBeginningOfDocument"], .text)] {
            for n in names { out[Selector("move\(n):")] = (step, false, false); out[Selector("move\(n)AndModifySelection:")] = (step, false, true) }
        }
        for (names, step) in [(["Right", "Forward"], Step.character), (["WordRight", "WordForward"], .word), (["Down"], .row), (["ToEndOfLine", "ToRightEndOfLine", "ToEndOfParagraph"], .rowEdge), (["ToEndOfDocument"], .text)] {
            for n in names { out[Selector("move\(n):")] = (step, true, false); out[Selector("move\(n)AndModifySelection:")] = (step, true, true) }
        }
        for (n, forward) in [("Up", false), ("Down", true)] { out[Selector("page\(n)AndModifySelection:")] = (.page, forward, true) }
        return out
    }()

    override func doCommand(by selector: Selector) {
        if let m = Self.moves[selector] { move(m.step, isForward: m.isForward, extends: m.extends); return }
        switch selector {
        case #selector(scrollPageUp(_:)), #selector(pageUp(_:)): page(forward: false)
        case #selector(scrollPageDown(_:)), #selector(pageDown(_:)): page(forward: true)
        case #selector(scrollToBeginningOfDocument(_:)): scroll(NSPoint(x: visibleRect.minX, y: 0))
        case #selector(scrollToEndOfDocument(_:)): scroll(NSPoint(x: visibleRect.minX, y: bounds.maxY - visibleRect.height))
        default: super.doCommand(by: selector)
        }
    }

    /// A page less two lines, so there is something to continue from.
    private func page(forward: Bool) {
        let step = visibleRect.height - 2 * lineHeight
        scroll(NSPoint(x: visibleRect.minX, y: min(max(0, visibleRect.minY + (forward ? step : -step)), max(0, bounds.maxY - visibleRect.height))))
    }

    private func move(_ step: Step, isForward: Bool, extends: Bool) {
        guard !rows.isEmpty else { return }
        let here = place(of: head), keptX = step == .row || step == .page ? goalX ?? here.x : nil
        var to = head
        switch step {
        case .character:
            // Without Shift, the first press only lets go of the selection, on the side it moves to.
            to = !extends && anchor != head ? (isForward ? max(anchor, head) : min(anchor, head)) : character(from: head, isForward)
        case .word: to = word(from: head, isForward)
        case .rowEdge: let r = characters(ofRow: row(at: head)); to = isForward ? NSMaxRange(r) : r.location
        case .text: to = isForward ? text.units.count : 0
        case .row, .page:
            let distance = lineHeight * (step == .row ? 1 : max(1, (visibleRect.height / lineHeight).rounded(.down) - 2))
            var y = here.y + lineHeight / 2
            // After scrolling away by hand, go on from what is on screen.
            if !extends, y < visibleRect.minY || y > visibleRect.maxY { y = isForward ? visibleRect.minY : visibleRect.maxY }
            to = index(at: NSPoint(x: keptX!, y: y + (isForward ? distance : -distance)))
        }
        select(from: extends ? anchor : to, to: to)
        goalX = keptX
        scrollRangeToVisible(NSRange(location: to, length: 0))
    }

    /// The next place, skipping the inside of characters made of several parts, such as emoji. Hidden ones count as their signs.
    func character(from index: Int, _ isForward: Bool) -> Int {
        let i = isForward ? index : index - 1
        guard text.units.indices.contains(i) else { return index }
        let around = characters(ofRow: row(at: i)), s = String(decoding: text.shown[around.location..<NSMaxRange(around)], as: UTF16.self) as NSString
        guard i < NSMaxRange(around) else { return isForward ? index + 1 : index - 1 } // A line ending
        let c = s.rangeOfComposedCharacterSequence(at: i - around.location)
        return around.location + (isForward ? NSMaxRange(c) : c.location)
    }
    private func word(from index: Int, _ isForward: Bool) -> Int {
        var i = index
        func next() -> Class? { let k = isForward ? i : i - 1; return text.units.indices.contains(k) ? kind(k) : nil }
        while let k = next(), k != .name { i += isForward ? 1 : -1 }
        while next() == .name { i += isForward ? 1 : -1 }
        return i
    }

    // MARK: Commands

    @objc func copy(_ sender: Any?) { if selectedRange().length > 0 { onCopy?(substring(selectedRange())) } }
    override func selectAll(_ sender: Any?) { setSelectedRange(NSRange(location: 0, length: text.units.count)) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): return selectedRange().length > 0
        case #selector(selectAll(_:)): return !rows.isEmpty
        default: return true
        }
    }
}
