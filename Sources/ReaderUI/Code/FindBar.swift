import AppKit
import ReaderCore

/// Finds text in the open file: a field, how many matches there are, and buttons to go through them.
/// All matches are marked in the code, and the current one is selected.
final class FindBar: NSView, NSSearchFieldDelegate {
    let field = NSSearchField()
    let count = NSTextField(labelWithString: "")
    private weak var text: CodeTextView?
    private let finding: Finding
    var onClose: (() -> Void)?
    static let height: CGFloat = 34

    init(_ text: CodeTextView) {
        self.text = text
        finding = Finding(text.sheet)
        super.init(frame: .zero)
        field.placeholderString = "Find in this file"
        field.toolTip = "Ignores case unless you type a capital letter"
        field.delegate = self
        field.setAccessibilityLabel("Find in this file")
        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        count.textColor = .secondaryLabelColor
        func button(_ symbol: String, _ name: String, _ action: Selector) -> NSButton {
            let b = HandButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: name)!, target: self, action: action)
            b.bezelStyle = .texturedRounded
            b.toolTip = name
            return b
        }
        let done = HandButton(title: "Done", target: self, action: #selector(close))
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
        if let words = finding.begin() { field.stringValue = words }
        window?.makeFirstResponder(field)
        field.selectText(nil)
        search(jump: false)
    }

    /// Looks for the text again. Without `jump` the view stays where it is.
    func search(jump: Bool) {
        finding.search(field.stringValue) { [weak self] first in
            self?.text?.needsDisplay = true
            if jump, let first { self?.go(to: first) }
            self?.update()
        }
    }

    private func go(to match: Range<Int>) {
        guard let text else { return }
        text.setSelectedRange(NSRange(match))
        text.scrollRangeToVisible(NSRange(match), margin: text.visibleRect.height / 4)
    }
    private func update() { count.stringValue = finding.count }

    @objc func next() { step(forward: true) }
    @objc func previous() { step(forward: false) }
    private func step(forward: Bool) {
        guard let match = finding.next(forward) else { NSSound.beep(); return }
        go(to: match)
        update()
    }

    @objc func close() {
        finding.end()
        text?.needsDisplay = true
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
