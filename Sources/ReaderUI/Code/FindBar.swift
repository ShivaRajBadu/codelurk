import AppKit
import ReaderCore

/// Finds text in the open file: a field, how many matches there are, and buttons to go through them.
/// All matches are marked in the code, and the current one is selected.
final class FindBar: NSView, NSSearchFieldDelegate {
    let field = NSSearchField()
    let count = NSTextField(labelWithString: "")
    private weak var text: CodeTextView?
    var onClose: (() -> Void)?
    /// Where the search started, so typing more of a word doesn't move further down the file.
    private var origin = 0
    private var request = 0
    static let height: CGFloat = 34
    static let maxMatches = 50_000

    init(_ text: CodeTextView) {
        self.text = text
        super.init(frame: .zero)
        field.placeholderString = "Find in this file"
        field.toolTip = "Ignores case unless you type a capital letter"
        field.delegate = self
        field.setAccessibilityLabel("Find in this file")
        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        count.textColor = .secondaryLabelColor
        func button(_ symbol: String, _ name: String, _ action: Selector) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: name)!, target: self, action: action)
            b.bezelStyle = .texturedRounded
            b.toolTip = name
            return b
        }
        let done = NSButton(title: "Done", target: self, action: #selector(close))
        done.bezelStyle = .texturedRounded
        done.controlSize = .small
        let line = NSBox()
        line.boxType = .separator
        let row = NSStackView(views: [field, count, button("chevron.up", "Previous Match", #selector(previous)), button("chevron.down", "Next Match", #selector(next)), done])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        for v in [row, line] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        field.setContentHuggingPriority(.init(1), for: .horizontal)
        field.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor), row.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Puts the cursor in the field, starting from the selected words if there are any.
    func begin() {
        guard let text else { return }
        let s = text.selectedRange(), words = s.length > 0 && s.length <= 200 ? text.substring(s) : ""
        origin = s.location
        if !words.isEmpty, !words.contains(where: \.isNewline) { field.stringValue = words }
        window?.makeFirstResponder(field)
        field.selectText(nil)
        search(jump: false)
    }

    /// Looks for the text again. Off the main thread, since a file can be large. Without `jump` the view stays where it is.
    func search(jump: Bool) {
        guard let text else { return }
        request += 1
        let id = request, units = text.text.units, words = field.stringValue
        if words.isEmpty { show([], jump: false); return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = Self.matches(of: words, in: units)
            DispatchQueue.main.async { if let self, id == self.request { self.show(found, jump: jump) } }
        }
    }

    static func matches(of words: String, in units: [UInt16]) -> [NSRange] {
        units.withUnsafeBufferPointer { p in
            guard let base = p.baseAddress else { return [] }
            let s = NSString(charactersNoCopy: UnsafeMutablePointer(mutating: base), length: units.count, freeWhenDone: false)
            let options: NSString.CompareOptions = words.contains { $0.isUppercase } ? [.literal] : [.literal, .caseInsensitive]
            var out: [NSRange] = [], from = 0
            while out.count < maxMatches {
                let r = s.range(of: words, options: options, range: NSRange(location: from, length: s.length - from))
                if r.length == 0 { break }
                out.append(r)
                from = NSMaxRange(r)
            }
            return out
        }
    }

    private func show(_ found: [NSRange], jump: Bool) {
        guard let text else { return }
        text.matches = found
        if jump, let first = found.first(where: { $0.location >= origin }) ?? found.first { go(to: first) }
        update()
    }
    private func go(to match: NSRange) {
        guard let text else { return }
        text.setSelectedRange(match)
        text.scrollRangeToVisible(match, margin: text.visibleRect.height / 4)
    }

    private func update() {
        guard let text else { return }
        let all = text.matches, here = text.selectedRange()
        let total = all.count >= Self.maxMatches ? "\(all.count.formatted())+" : all.count.formatted()
        count.stringValue = field.stringValue.isEmpty ? "" : all.isEmpty ? "No matches" : (all.firstIndex(of: here).map { "\(($0 + 1).formatted()) of " } ?? "") + total + (all.contains(here) ? "" : all.count == 1 ? " match" : " matches")
    }

    @objc func next() { step(forward: true) }
    @objc func previous() { step(forward: false) }
    /// Goes on from the cursor, and from the other end after the last match.
    private func step(forward: Bool) {
        guard let text, !text.matches.isEmpty else { NSSound.beep(); return }
        let here = text.selectedRange(), all = text.matches
        go(to: forward ? all.first { $0.location > here.location || ($0.location == here.location && here.length == 0) } ?? all[0] : all.last { $0.location < here.location } ?? all[all.count - 1])
        update()
    }

    @objc func close() {
        request += 1
        text?.matches = []
        onClose?()
    }

    // MARK: Keyboard

    func controlTextDidChange(_ n: Notification) { search(jump: true) }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? previous() : next()
        case #selector(NSResponder.cancelOperation(_:)): close()
        default: return false
        }
        return true
    }
}
