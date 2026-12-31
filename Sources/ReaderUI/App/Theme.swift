import AppKit
import ReaderCore

extension NSTextField {
    /// Attributed text brings its own wrapping rules, so a label's truncation setting alone is ignored.
    func setSingleLine(_ text: NSAttributedString, truncating mode: NSLineBreakMode) {
        let s = NSMutableAttributedString(attributedString: text), p = NSMutableParagraphStyle()
        p.lineBreakMode = mode
        s.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: s.length))
        maximumNumberOfLines = 1
        attributedStringValue = s
    }
}

/// A table row with one centred line of text, and maybe a quieter one at its end.
final class LabelCell: NSTableCellView {
    let end = NSTextField(labelWithString: "")
    static func reuse(in table: NSTableView) -> LabelCell {
        let id = NSUserInterfaceItemIdentifier("label")
        if let c = table.makeView(withIdentifier: id, owner: nil) as? LabelCell { return c }
        let c = LabelCell(), l = NSTextField(labelWithString: "")
        c.identifier = id
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        l.translatesAutoresizingMaskIntoConstraints = false
        c.end.font = .systemFont(ofSize: 12)
        c.end.textColor = .secondaryLabelColor
        c.end.setContentHuggingPriority(.required, for: .horizontal)
        c.end.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(l)
        c.addSubview(c.end)
        c.textField = l
        NSLayoutConstraint.activate([
            l.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2), l.trailingAnchor.constraint(equalTo: c.end.leadingAnchor),
            c.end.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -4), c.end.centerYAnchor.constraint(equalTo: c.centerYAnchor),
            l.centerYAnchor.constraint(equalTo: c.centerYAnchor),
        ])
        return c
    }
}

extension String {
    /// For names and words that come from the opened folder, or from git: hidden characters in them can be seen.
    var visible: String { HiddenCharacters.safe(self) }
}

enum Theme {
    private static func dynamic(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> NSColor {
        func rgb(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha)
        }
        let l = rgb(light), d = rgb(dark)
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? d : l }
    }

    static let background = dynamic(0xFFFFFF, 0x121314)
    /// Around the code: the sidebar, the bars and the tabs.
    static let panel = dynamic(0xF6F7F8, 0x191A1B)
    static let border = dynamic(0xDFE1E4, 0x2A2B2C)
    /// The chosen file in a list, and the chosen icon.
    static let chosen = dynamic(0xE2E5E9, 0x2C2D2F)
    static let hover = dynamic(0x808890, 0x9AA0A8, alpha: 0.14)
    static let panelText = dynamic(0x3B4149, 0xC4C7CC)
    static let quietText = dynamic(0x646B75, 0x8E9299)
    static let accent = dynamic(0x0A66C2, 0x3994F0)
    /// Behind white words.
    static let mainButton = dynamic(0x0A62B8, 0x0F69C4)
    static let guide = dynamic(0x808890, 0x9AA0A8, alpha: 0.24)
    static let text = dynamic(0x24292F, 0xD9DCE0)
    static let lineNumber = dynamic(0x767C85, 0x858889)
    static let added = dynamic(0x1A7F37, 0x57C26E)
    static let removed = dynamic(0xCF222E, 0xF47067)
    static let modified = dynamic(0x8A5A00, 0xE0B050)
    static let codeBackground = dynamic(0xF0F2F4, 0x202224)
    static let addedRow = dynamic(0x2DA44E, 0x3FB950, alpha: 0.15)
    /// The line that commands apply to.
    static let cursorLine = dynamic(0x0969DA, 0x6CA4F8, alpha: 0.08)
    static let match = dynamic(0xFFD33D, 0xE3B341, alpha: 0.45)
    static let currentMatch = dynamic(0xBC4C00, 0xFFB86B)
    static let fillerRow = dynamic(0x808890, 0x808890, alpha: 0.10)
    static let removedRow = dynamic(0xE5534B, 0xF85149, alpha: 0.15)
    /// Behind the words that differ. Solid and close to the row in brightness, so the code on top stays readable.
    static let addedWord = dynamic(0xABF2BC, 0x135026)
    static let removedWord = dynamic(0xFFC7C2, 0x6B2A27)

    /// Signs for characters that can't be seen, and what is behind them.
    static let hidden = dynamic(0xB3261E, 0xFF9B8F)
    static let hiddenBack = dynamic(0xFF8A00, 0xFF8A00, alpha: 0.22)

    /// Dark or light enough to read on ordinary, added and removed rows. A check works out the contrast.
    private static let colors: [TokenKind: NSColor] = {
        let name = dynamic(0x7A3EB8, 0xD2A8FF), value = dynamic(0x0550AE, 0x79C0FF)
        return [.keyword: dynamic(0xBE1F3A, 0xFF7B72), .type: dynamic(0x176530, 0x7EE0A6), .function: name, .definition: name, .heading: dynamic(0x0550AE, 0x79C0FF),
                .string: dynamic(0x0A3069, 0xA5D6FF), .number: value, .constant: value, .comment: dynamic(0x5B626C, 0x959DA9), .tag: dynamic(0x176530, 0x7EE787),
                .property: dynamic(0x0F6674, 0x9CDCEB), .variable: dynamic(0x8A4500, 0xFFB077), .attribute: dynamic(0x5D55A0, 0xC5B8F5),
                .added: dynamic(0x17702F, 0x57C26E), .removed: dynamic(0xBE1F2A, 0xF67F77)]
    }()
    /// Pairs of brackets, by how deep they are.
    static let brackets = [dynamic(0x7A5600, 0xFFD75E), dynamic(0xA626A4, 0xE08BDB), dynamic(0x0A5FB0, 0x4FB3FF)]
    static func color(_ kind: TokenKind) -> NSColor { colors[kind]! }

    static func color(_ kind: Change.Kind) -> NSColor {
        switch kind { case .added: return added; case .modified: return modified; case .deleted: return removed }
    }
    static func badge(_ kind: Change.Kind) -> String {
        switch kind { case .added: return "A"; case .modified: return "M"; case .deleted: return "D" }
    }
    static func label(_ change: Change) -> String {
        if let old = change.movedFrom { return "Moved from \(old.visible)" }
        switch change.kind { case .added: return "New file"; case .modified: return "Modified"; case .deleted: return "Deleted" }
    }
}
