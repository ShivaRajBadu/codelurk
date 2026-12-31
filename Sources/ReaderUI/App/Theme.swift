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

enum Theme {
    private static func dynamic(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> NSColor {
        func rgb(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha)
        }
        let l = rgb(light), d = rgb(dark)
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? d : l }
    }

    static let background = dynamic(0xFFFFFF, 0x1B1D21)
    static let text = dynamic(0x24292F, 0xD6DAE0)
    static let lineNumber = dynamic(0x767C85, 0x7D848E)
    static let added = dynamic(0x1A7F37, 0x57C26E)
    static let removed = dynamic(0xCF222E, 0xF47067)
    static let modified = dynamic(0x8A5A00, 0xE0B050)
    static let codeBackground = dynamic(0xF0F2F4, 0x272A30)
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

    private static let colors: [TokenKind: NSColor] = [
        .keyword: dynamic(0xA626A4, 0xD19AE6), .type: dynamic(0x8A5A00, 0xE5C07B), .function: dynamic(0x0550AE, 0x7DB7F5),
        .string: dynamic(0x1A6E34, 0x9CCB82), .number: dynamic(0xB04A00, 0xE39B62), .comment: dynamic(0x69707A, 0x8A929E),
        .tag: dynamic(0xB3261E, 0xEE8088), .heading: dynamic(0x0550AE, 0x7DB7F5),
    ]
    static func color(_ kind: TokenKind) -> NSColor { colors[kind]! }

    static func color(_ kind: Change.Kind) -> NSColor {
        switch kind { case .added: return added; case .modified: return modified; case .deleted: return removed }
    }
    static func badge(_ kind: Change.Kind) -> String {
        switch kind { case .added: return "A"; case .modified: return "M"; case .deleted: return "D" }
    }
    static func label(_ change: Change) -> String {
        if let old = change.movedFrom { return "Moved from \(old)" }
        switch change.kind { case .added: return "New file"; case .modified: return "Modified"; case .deleted: return "Deleted" }
    }
}
