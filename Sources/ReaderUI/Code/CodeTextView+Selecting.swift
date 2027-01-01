import AppKit
import ReaderCore

/// Selecting and copying, with the mouse and the keyboard.
extension CodeTextView: NSMenuItemValidation {
    func selectedRange() -> NSRange { NSRange(sheet.selection) }
    func setSelectedRange(_ range: NSRange) { sheet.select(from: range.location, to: NSMaxRange(range)); selectionChanged() }
    func selectionChanged() {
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
    @objc private func focusChanged() { link = nil; needsDisplay = true }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let i = index(at: convert(event.locationInWindow, from: nil)), flags = event.modifierFlags
        onPoint?(nil)
        if flags.contains(.control) { rightMouseDown(with: event); return }
        if flags.contains(.command), let name = sheet.name(at: i) { link = nil; onNameClick?(name, flags.contains(.shift)); return }
        if event.clickCount == 1, rows.indices.contains(row(at: i)), rows[row(at: i)].kind == .gap { onGap?(row(at: i)); return }
        press(at: i, by: event.clickCount == 1 ? .character : event.clickCount == 2 ? .word : .row, extends: flags.contains(.shift))
    }
    func press(at i: Int, by step: Sheet.Step, extends: Bool) {
        goalX = nil
        isPicking = true
        sheet.press(at: i, by: step, extends: extends)
        selectionChanged()
    }

    /// Inside the selection it is about that, and elsewhere about the word under the pointer.
    override func rightMouseDown(with event: NSEvent) {
        guard !rows.isEmpty, let asking else { super.rightMouseDown(with: event); return }
        window?.makeFirstResponder(self)
        let i = index(at: convert(event.locationInWindow, from: nil)), word = sheet.word(at: i)
        if !sheet.selection.contains(i) { setSelectedRange(text.units[word].contains { $0 > 32 } ? NSRange(word) : NSRange(location: i, length: 0)) }
        asking.openMenu(event)
    }
    /// The same from the keyboard.
    @available(macOS 15, *)
    override func showContextMenuForSelection(_ sender: Any?) { if let asking, !rows.isEmpty { asking.openMenu(nil) } else { super.showContextMenuForSelection(sender) } }

    override func mouseDragged(with event: NSEvent) {
        lastDrag = event
        drag(to: event)
        // Past the edge, keep scrolling even while the pointer rests.
        if dragTimer == nil {
            dragTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
                guard let self, let event = self.lastDrag, self.autoscroll(with: event) else { return }
                self.drag(to: event)
            }
        }
    }

    override func mouseUp(with event: NSEvent) { if endPicking() { asking?.selected(event) } }
    /// Whether anything is selected now that the button is up again.
    func endPicking() -> Bool {
        dragTimer?.invalidate()
        dragTimer = nil
        lastDrag = nil
        defer { isPicking = false }
        return isPicking && !sheet.selection.isEmpty
    }

    private func drag(to event: NSEvent) {
        sheet.drag(to: index(at: convert(event.locationInWindow, from: nil)))
        selectionChanged()
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if ["\r", "\u{3}"].contains(event.charactersIgnoringModifiers), showsCursorLine, !rows.isEmpty, rows[row(at: head)].kind == .gap { onGap?(row(at: head)) }
        else if event.charactersIgnoringModifiers == " ", event.modifierFlags.isDisjoint(with: [.command, .control, .option]) { page(forward: !event.modifierFlags.contains(.shift)) }
        else if let asking, event.isText { asking.typed(event) }
        else { interpretKeyEvents([event]) }
    }

    private static let moves: [Selector: (step: Sheet.Step, isForward: Bool, extends: Bool)] = {
        var out: [Selector: (Sheet.Step, Bool, Bool)] = [:]
        for (names, step) in [(["Left", "Backward"], Sheet.Step.character), (["WordLeft", "WordBackward"], .word), (["Up"], .row), (["ToBeginningOfLine", "ToLeftEndOfLine", "ToBeginningOfParagraph"], .rowEdge), (["ToBeginningOfDocument"], .text)] {
            for n in names { out[Selector("move\(n):")] = (step, false, false); out[Selector("move\(n)AndModifySelection:")] = (step, false, true) }
        }
        for (names, step) in [(["Right", "Forward"], Sheet.Step.character), (["WordRight", "WordForward"], .word), (["Down"], .row), (["ToEndOfLine", "ToRightEndOfLine", "ToEndOfParagraph"], .rowEdge), (["ToEndOfDocument"], .text)] {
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
        case #selector(deleteBackward(_:)) where asking != nil, #selector(deleteForward(_:)) where asking != nil: asking!.delete()
        default: super.doCommand(by: selector)
        }
    }

    /// A page less two lines, so there is something to continue from.
    private func page(forward: Bool) {
        let step = visibleRect.height - 2 * lineHeight
        scroll(NSPoint(x: visibleRect.minX, y: min(max(0, visibleRect.minY + (forward ? step : -step)), max(0, bounds.maxY - visibleRect.height))))
    }

    private func move(_ step: Sheet.Step, isForward: Bool, extends: Bool) {
        guard !rows.isEmpty else { return }
        let here = place(of: head), keptX = step == .row || step == .page ? goalX ?? here.x : nil
        var to = sheet.place(step, isForward: isForward, extends: extends)
        if let keptX {
            let distance = lineHeight * (step == .row ? 1 : max(1, (visibleRect.height / lineHeight).rounded(.down) - 2))
            var y = here.y + lineHeight / 2
            // After scrolling away by hand, go on from what is on screen.
            if !extends, y < visibleRect.minY || y > visibleRect.maxY { y = isForward ? visibleRect.minY : visibleRect.maxY }
            to = index(at: NSPoint(x: keptX, y: y + (isForward ? distance : -distance)))
        }
        sheet.select(from: extends ? sheet.anchor : to, to: to)
        selectionChanged()
        goalX = keptX
        scrollRangeToVisible(NSRange(location: to, length: 0))
    }

    // MARK: Commands

    @objc func copy(_ sender: Any?) { if selectedRange().length > 0 { onCopy?(substring(selectedRange())) } }
    @objc func paste(_ sender: Any?) { asking?.paste() }
    override func selectAll(_ sender: Any?) { setSelectedRange(NSRange(location: 0, length: text.units.count)) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): return selectedRange().length > 0
        case #selector(selectAll(_:)): return !rows.isEmpty
        case #selector(paste(_:)): return !rows.isEmpty && asking?.canPaste == true
        default: return true
        }
    }
}
