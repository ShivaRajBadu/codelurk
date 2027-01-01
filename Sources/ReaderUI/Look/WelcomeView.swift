import AppKit
import ReaderCore

/// Fills the window while no file is open. Without a folder it offers some, and otherwise it says what can be done.
final class WelcomeView: NSView {
    let eyes = Eyes(), title = NSTextField(labelWithString: "CodeLurk"), line = NSTextField(labelWithString: "Your AI writes. You lurk.")
    let openButton = FlatButton("Open Folder…", isMain: true, isLarge: true), tourButton = FlatButton("Meet Kevin", isLarge: true)
    let recents = NSStackView(), hints = NSStackView()
    private let start = NSStackView(), all = NSStackView()
    var onOpen: ((URL) -> Void)?
    private var shown: (hasFolder: Bool, paths: [String])?

    init() {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 28, weight: .bold)
        title.textColor = Theme.text
        line.font = .systemFont(ofSize: 14)
        line.textColor = Theme.quietText
        openButton.keys = "⌘O"
        tourButton.toolTip = "A two-minute tour with a pretend AI"
        let buttons = NSStackView(views: [openButton, tourButton])
        buttons.spacing = 10
        for s in [recents, hints, start, all] { s.orientation = .vertical }
        recents.alignment = .leading
        recents.spacing = 2
        hints.spacing = 9
        for (what, keys) in [("Find a file by name", "⌘P"), ("Show the changes", "⌘2"), ("Search in all files", "⇧⌘F"), ("Follow your agent live", "⌘L")] {
            let l = NSTextField(labelWithString: what), k = NSTextField(labelWithString: keys)
            for t in [l, k] { t.font = .systemFont(ofSize: 13) }
            l.textColor = Theme.quietText
            l.alignment = .right
            k.textColor = Theme.panelText
            let row = NSStackView(views: [l, k])
            row.spacing = 14
            l.widthAnchor.constraint(equalToConstant: 170).isActive = true
            k.widthAnchor.constraint(equalToConstant: 110).isActive = true
            hints.addArrangedSubview(row)
        }
        for v in [title, line, buttons, recents] as [NSView] { start.addArrangedSubview(v) }
        start.spacing = 8
        start.setCustomSpacing(22, after: line)
        start.setCustomSpacing(26, after: buttons)
        for v in [eyes, start, hints] as [NSView] { all.addArrangedSubview(v) }
        all.spacing = 20
        all.translatesAutoresizingMaskIntoConstraints = false
        addSubview(all)
        let middle = all.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -20)
        middle.priority = .init(490) // Less than what keeps the window at its size.
        NSLayoutConstraint.activate([all.centerXAnchor.constraint(equalTo: centerXAnchor), middle, all.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 12), eyes.widthAnchor.constraint(equalToConstant: 92), eyes.heightAnchor.constraint(equalToConstant: 92)])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirty: NSRect) { Theme.background.setFill(); dirty.fill() }

    func update(hasFolder: Bool) {
        let paths = hasFolder ? [] : Array(Settings.recentFolders.value.lazy.filter { FileManager.default.fileExists(atPath: $0) }.prefix(5))
        if let shown, shown == (hasFolder, paths) { return }
        shown = (hasFolder, paths)
        start.isHidden = hasFolder
        hints.isHidden = !hasFolder
        recents.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for path in paths {
            let b = BarButton(nil, title: path.lastComponent.visible, help: path.visible, self, #selector(openRecent))
            b.image = FileIcon.folder(path.lastComponent)
            b.keepsColors = true
            b.identifier = .init(path)
            b.font = .systemFont(ofSize: 13)
            b.setAccessibilityLabel("Open \(path.lastComponent)")
            let where_ = NSTextField(labelWithString: ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath.visible)
            where_.font = .systemFont(ofSize: 12)
            where_.textColor = Theme.quietText
            where_.lineBreakMode = .byTruncatingMiddle
            where_.widthAnchor.constraint(lessThanOrEqualToConstant: 260).isActive = true
            recents.addArrangedSubview(NSStackView(views: [b, where_]))
        }
        recents.isHidden = paths.isEmpty
    }
    @objc private func openRecent(_ b: NSButton) { if let p = b.identifier?.rawValue { onOpen?(URL(fileURLWithPath: p)) } }
}
