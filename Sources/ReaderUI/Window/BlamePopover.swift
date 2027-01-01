import AppKit
import ReaderCore

/// Small box that says who changed a line last, and why.
final class BlamePopover: NSViewController {
    let popover = NSPopover()
    private let blame: Blame
    private let onShow: () -> Void, onCopy: () -> Void
    private(set) var labels: [NSTextField] = []

    init(_ blame: Blame, onShow: @escaping () -> Void, onCopy: @escaping () -> Void) {
        self.blame = blame; self.onShow = onShow; self.onCopy = onCopy
        super.init(nibName: nil, bundle: nil)
        popover.contentViewController = self
        popover.behavior = .semitransient
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        func label(_ text: String, _ font: NSFont, _ color: NSColor, lines: Int) -> NSTextField {
            let l = NSTextField(wrappingLabelWithString: text.visible)
            l.font = font
            l.textColor = color
            l.maximumNumberOfLines = lines
            l.cell?.truncatesLastVisibleLine = true
            l.preferredMaxLayoutWidth = 336
            return l
        }
        var views: [NSView] = []
        if let commit = blame.commit {
            labels = [label(commit.subject.isEmpty ? "No message" : commit.subject, .systemFont(ofSize: 13, weight: .medium), .labelColor, lines: 4),
                      label(commit.about, .systemFont(ofSize: 12), .secondaryLabelColor, lines: 2)]
            if blame.isCutOff { labels.append(label("The history here starts with this commit, so the line may be older.", .systemFont(ofSize: 12), .secondaryLabelColor, lines: 2)) }
            let copy = HandButton(title: "Copy Hash", target: self, action: #selector(copyHash)), show = HandButton(title: "Show Commit", target: self, action: #selector(showCommit))
            show.keyEquivalent = "\r"
            let space = NSView()
            space.setContentHuggingPriority(.init(1), for: .horizontal)
            views = labels + [NSStackView(views: [space, copy, show])]
        } else {
            labels = [NSTextField(labelWithString: "This line isn’t committed yet.")]
            views = labels
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        if blame.commit != nil {
            stack.setCustomSpacing(12, after: labels.last!)
            NSLayoutConstraint.activate([stack.widthAnchor.constraint(equalToConstant: 360), views.last!.widthAnchor.constraint(equalToConstant: 336)])
        } else { stack.widthAnchor.constraint(equalTo: labels[0].widthAnchor, constant: 24).isActive = true }
        view = stack
    }

    @objc func showCommit() { popover.close(); onShow() }
    @objc func copyHash() { popover.close(); onCopy() }
    override func cancelOperation(_ sender: Any?) { popover.close() }
}
