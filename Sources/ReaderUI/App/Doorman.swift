import AppKit

/// The window that keeps CodeLurk closed while there are editors around.
final class Doorman: NSWindowController {
    private let rivals: Rivals
    private(set) var found: [Rival]
    /// Called once, when CodeLurk may open.
    private let onPass: () -> Void
    private var hasPassed = false

    let headline = NSTextField(labelWithString: ""), text = NSTextField(wrappingLabelWithString: ""), problem = NSTextField(wrappingLabelWithString: "")
    let list = NSStackView()
    private(set) var buttons: [NSButton] = []
    let openButton = HandButton(title: "Open CodeLurk", target: nil, action: nil), skipButton = HandButton(title: "", target: nil, action: nil)

    /// Nil if there is nothing to complain about, or the person has said that they are keeping their editors.
    init?(_ rivals: Rivals = .real, onPass: @escaping () -> Void) {
        found = Settings.keepsEditors.value ? [] : rivals.find()
        if found.isEmpty { return nil }
        self.rivals = rivals
        self.onPass = onPass
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 400), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = "CodeLurk"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        super.init(window: window)

        let icon = NSImageView(image: NSApp.applicationIconImage)
        headline.font = .systemFont(ofSize: 22, weight: .bold)
        text.alignment = .center
        text.textColor = .secondaryLabelColor
        problem.alignment = .center
        problem.textColor = .systemRed
        problem.isHidden = true
        list.orientation = .vertical
        list.spacing = 10
        let scroll = NSScrollView(), inside = Flipped()
        inside.translatesAutoresizingMaskIntoConstraints = false
        list.translatesAutoresizingMaskIntoConstraints = false
        inside.addSubview(list)
        scroll.documentView = inside
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        openButton.target = self
        openButton.action = #selector(pass)
        openButton.keyEquivalent = "\r"
        openButton.controlSize = .large
        skipButton.target = self
        skipButton.action = #selector(skip)
        skipButton.isBordered = false
        skipButton.attributedTitle = NSAttributedString(string: "I’m keeping them. Let me in anyway", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .underlineStyle: NSUnderlineStyle.single.rawValue])
        skipButton.toolTip = "Opens CodeLurk and never asks again. Your editors stay where they are"
        let all = NSStackView(views: [icon, headline, text, scroll, problem, openButton, skipButton])
        all.orientation = .vertical
        all.spacing = 12
        all.setCustomSpacing(18, after: text)
        all.setCustomSpacing(18, after: scroll)
        all.edgeInsets = NSEdgeInsets(top: 36, left: 32, bottom: 20, right: 32)
        window.contentView = all
        // Up to five apps are shown at once.
        let height = scroll.heightAnchor.constraint(equalTo: list.heightAnchor)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 72), icon.heightAnchor.constraint(equalToConstant: 72), all.widthAnchor.constraint(equalToConstant: 520),
            text.widthAnchor.constraint(equalToConstant: 420), problem.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            scroll.widthAnchor.constraint(equalToConstant: 456), height, scroll.heightAnchor.constraint(lessThanOrEqualToConstant: 220),
            inside.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), inside.heightAnchor.constraint(equalTo: list.heightAnchor),
            list.leadingAnchor.constraint(equalTo: inside.leadingAnchor), list.trailingAnchor.constraint(equalTo: inside.trailingAnchor), list.topAnchor.constraint(equalTo: inside.topAnchor),
        ])
        update()
        window.center()
    }
    required init?(coder: NSCoder) { fatalError() }
    private final class Flipped: NSView { override var isFlipped: Bool { true } }

    /// Drawn right away. An image view would show an empty box until macOS has the icon ready.
    static func icon(of app: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: app.path), size = NSSize(width: 34, height: 34)
        guard let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 68, pixelsHigh: 68, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return icon }
        pixels.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
        icon.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(pixels)
        return image
    }

    private func update() {
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buttons = []
        for r in found {
            let icon = NSImageView(image: Doorman.icon(of: r.url))
            let name = NSTextField(labelWithString: r.name.visible), remark = NSTextField(labelWithString: r.remark)
            name.font = .systemFont(ofSize: 13, weight: .semibold)
            remark.font = .systemFont(ofSize: 11)
            remark.textColor = .secondaryLabelColor
            let words = NSStackView(views: [name, remark])
            words.orientation = .vertical
            words.alignment = .leading
            words.spacing = 1
            let button = HandButton(title: "Move to Trash", target: self, action: #selector(remove(_:)))
            button.tag = buttons.count
            button.setAccessibilityLabel("Move \(r.name) to the Trash")
            button.setContentHuggingPriority(.required, for: .horizontal)
            buttons.append(button)
            let row = NSStackView(views: [icon, words, button])
            row.distribution = .fill
            words.setContentHuggingPriority(.defaultLow, for: .horizontal)
            list.addArrangedSubview(row)
            NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 34), icon.heightAnchor.constraint(equalToConstant: 34), row.widthAnchor.constraint(equalTo: list.widthAnchor)])
        }
        let isClear = found.isEmpty
        headline.stringValue = isClear ? "Just us now." : "It’s them or me."
        text.stringValue = isClear ? "Your AI writes, you lurk. If you ever miss them, they’re in the Trash."
            : "CodeLurk found \(found.count == 1 ? "an app" : "\(found.count) apps") on this Mac that can edit code, and refuses to work under these conditions."
        openButton.isEnabled = isClear
        openButton.toolTip = isClear ? nil : "Not while they’re here"
        skipButton.isHidden = isClear
        list.enclosingScrollView?.isHidden = isClear
        fit()
    }

    /// The window is as tall as what it says, and grows downwards.
    private func fit() {
        guard let window, let all = window.contentView else { return }
        all.layoutSubtreeIfNeeded()
        let top = window.frame.maxY
        window.setContentSize(NSSize(width: 520, height: all.fittingSize.height))
        window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
    }

    private func say(_ s: String?) { problem.stringValue = s ?? ""; problem.isHidden = s == nil; fit() }

    @objc private func remove(_ sender: NSButton) {
        guard found.indices.contains(sender.tag) else { return }
        let r = found[sender.tag]
        // It may hold unsaved work, so it is the person who closes it.
        if rivals.isOpen(r) { say("\(r.name) is open. Save your work there and quit it first."); return }
        say(nil)
        buttons.forEach { $0.isEnabled = false }
        rivals.remove(r) { [weak self] error in
            guard let self else { return }
            if error == nil { self.found.removeAll { $0 == r } }
            self.update()
            if error != nil { self.say("macOS didn’t allow that. You can drag \(r.name) to the Trash yourself, in Finder.") }
        }
    }

    @objc private func skip() {
        Settings.keepsEditors.value = true
        pass()
    }
    @objc private func pass() {
        if hasPassed { return }
        hasPassed = true
        onPass() // Opens its window first, or closing the last one would end the app.
        close()
    }
}
