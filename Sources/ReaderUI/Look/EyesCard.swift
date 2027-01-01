import AppKit

/// A card on which the eyes have something to say: a step of the tour, or news about the app.
final class EyesCard: NSView {
    let eyes = Eyes(), title = NSTextField(wrappingLabelWithString: ""), text = NSTextField(wrappingLabelWithString: ""), count = NSTextField(labelWithString: "")
    let main = FlatButton("", isMain: true, isLarge: true), other = FlatButton("", isLarge: true), skip: BarButton
    /// For the Escape key.
    var onCancel: (() -> Void)?

    /// - Parameters:
    ///   - label: What a screen reader calls the card.
    ///   - link: The words at the left, which can be clicked too.
    init(label: String, link: String) {
        skip = BarButton(nil, title: link, help: link, nil, nil)
        super.init(frame: .zero)
        wantsLayer = true
        shadow = NSShadow()
        layer?.shadowOpacity = 0.35
        layer?.shadowRadius = 18
        layer?.shadowOffset = CGSize(width: 0, height: -6)
        title.font = .systemFont(ofSize: 15, weight: .bold)
        title.textColor = Theme.text
        text.font = .systemFont(ofSize: 13)
        text.textColor = Theme.panelText
        text.isSelectable = false
        title.isSelectable = false
        count.font = .systemFont(ofSize: 11)
        count.textColor = Theme.quietText
        let words = NSStackView(views: [title, text]), space = NSView(), row = NSStackView(views: [count, skip, space, other, main])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 5
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        for v in [eyes, words, row] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            eyes.widthAnchor.constraint(equalToConstant: 54), eyes.heightAnchor.constraint(equalToConstant: 54),
            eyes.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), eyes.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            words.leadingAnchor.constraint(equalTo: eyes.trailingAnchor, constant: 14), words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), words.topAnchor.constraint(equalTo: topAnchor, constant: 15), text.widthAnchor.constraint(equalTo: words.widthAnchor), title.widthAnchor.constraint(equalTo: words.widthAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -13),
            row.topAnchor.constraint(greaterThanOrEqualTo: words.bottomAnchor, constant: 14), row.topAnchor.constraint(greaterThanOrEqualTo: eyes.bottomAnchor, constant: 12),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Without words for a button, it is hidden.
    func say(_ title: String, _ text: String, _ main: String?, _ other: String? = nil) {
        self.title.stringValue = title
        self.text.stringValue = text
        self.main.title = main ?? ""
        self.main.isHidden = main == nil
        self.other.title = other ?? ""
        self.other.isHidden = other == nil
        needsLayout = true
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: title + " " + text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    override func mouseDown(with event: NSEvent) {} // Not through to the code.
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: .arrow) } // Nor its cursor.
    override func cancelOperation(_ sender: Any?) { if let onCancel { onCancel() } else { nextResponder?.tryToPerform(#selector(cancelOperation(_:)), with: sender) } }
    override func draw(_ dirty: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 12, yRadius: 12)
        Theme.panel.setFill(); box.fill()
        Theme.accent.withAlphaComponent(0.7).setStroke(); box.lineWidth = 1.5; box.stroke()
    }
}
