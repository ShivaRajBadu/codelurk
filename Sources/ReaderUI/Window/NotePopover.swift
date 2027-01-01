import AppKit
import ReaderCore

/// Small box for writing a comment about the selected lines.
final class NotePopover: NSViewController, NSTextFieldDelegate {
    let field = NSTextField()
    private let place: String
    private let onCopy: (String) -> Void
    private let onAdd: (String) -> Void
    let popover = NSPopover()

    init(place: String, onCopy: @escaping (String) -> Void, onAdd: @escaping (String) -> Void) {
        self.place = place; self.onCopy = onCopy; self.onAdd = onAdd
        super.init(nibName: nil, bundle: nil)
        popover.contentViewController = self
        popover.behavior = .semitransient
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let title = NSTextField(labelWithString: place.visible)
        title.font = .systemFont(ofSize: 11)
        title.textColor = .secondaryLabelColor
        title.lineBreakMode = .byTruncatingHead
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.placeholderString = "What should your agent know or change?"
        field.delegate = self
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.setAccessibilityLabel("Comment")
        let add = NSButton(title: "Add to Review", target: self, action: #selector(addNote))
        add.toolTip = "Collect several comments, then copy them together with ⇧⌘E"
        let copy = NSButton(title: "Copy", target: self, action: #selector(copyNote))
        copy.keyEquivalent = "\r"
        let space = NSView()
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [space, add, copy])
        let stack = NSStackView(views: [title, field, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        NSLayoutConstraint.activate([
            stack.widthAnchor.constraint(equalToConstant: 380), field.widthAnchor.constraint(equalToConstant: 356), field.heightAnchor.constraint(equalToConstant: 64),
            buttons.widthAnchor.constraint(equalTo: field.widthAnchor), title.widthAnchor.constraint(lessThanOrEqualTo: field.widthAnchor),
        ])
        view = stack
    }

    @objc func copyNote() { popover.close(); onCopy(field.stringValue) }
    @objc func addNote() { popover.close(); onAdd(field.stringValue) }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        if command == #selector(NSResponder.insertNewline(_:)) { copyNote(); return true }
        return false
    }
}
