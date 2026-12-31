import AppKit

/// A picture or diagram in a page. Never wider than the page, and never enlarged.
final class PictureCell: NSTextAttachmentCell {
    /// Nil while a diagram is being drawn.
    var picture: NSImage? { didSet { setAccessibilityLabel(picture?.accessibilityDescription ?? "Diagram, not drawn yet") } }
    /// The width its author asked for, or the part of the page it should take.
    var wanted: CGFloat?, part: CGFloat?
    /// How far it is moved in, as in a list.
    var indent: CGFloat = 0
    private weak var page: MarkdownPage?

    init(page: MarkdownPage) {
        self.page = page
        super.init(imageCell: nil)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Diagram, not drawn yet")
    }
    required init(coder: NSCoder) { fatalError() }

    /// A view asks for its size before it is placed, which happens again at every change of width.
    override func cellFrame(for container: NSTextContainer, proposedLineFragment line: NSRect, glyphPosition: NSPoint, characterIndex: Int) -> NSRect {
        let room = max(20, min(line.width, page?.width ?? .greatestFiniteMagnitude) - indent - 10)
        guard let size = picture?.size, size.width > 0 else { return NSRect(x: 0, y: 0, width: min(room, 220), height: 90) }
        let width = min(room, part.map { $0 * room } ?? wanted ?? size.width)
        return NSRect(x: 0, y: 0, width: width, height: max(1, width * size.height / size.width))
    }

    override func draw(withFrame frame: NSRect, in view: NSView?) {
        if let picture {
            picture.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        } else {
            Theme.codeBackground.setFill()
            NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6).fill()
            let text = NSAttributedString(string: "Drawing the diagram…", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]), size = text.size()
            text.draw(at: NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
        }
    }
}
