import AppKit

/// A picture or diagram in a page. Never wider than the page, and never enlarged.
final class PictureCell: NSTextAttachmentCell {
    /// Nil while a diagram is being drawn.
    var picture: NSImage? { didSet { setAccessibilityLabel(picture?.accessibilityDescription ?? "Diagram, not drawn yet") } }
    /// The one to show instead where the background is dark.
    var dark: NSImage?
    /// It's at the side, where the page draws it, and takes no room in its line.
    var isAside = false
    /// The size its author asked for, or the part of the page it should take.
    var wanted: NSSize?, part: CGFloat?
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
        isAside ? .zero : NSRect(origin: .zero, size: size(in: min(line.width, page?.width ?? .greatestFiniteMagnitude) - indent - 10))
    }
    func size(in room: CGFloat) -> NSSize {
        let room = max(20, room)
        guard let size = picture?.size, size.width > 0 else { return NSSize(width: min(room, 220), height: 90) }
        let whole = wanted ?? size, width = min(room, part.map { $0 * room } ?? whole.width)
        return NSSize(width: width, height: max(1, width * whole.height / whole.width))
    }

    /// The picture for the way a view looks.
    func picture(in view: NSView?) -> NSImage? {
        guard let dark, (view?.effectiveAppearance ?? .currentDrawing()).bestMatch(from: [.aqua, .darkAqua]) == .darkAqua else { return picture }
        return dark
    }

    override func draw(withFrame frame: NSRect, in view: NSView?) {
        if frame.isEmpty { return }
        if let picture = picture(in: view) {
            picture.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        } else {
            Theme.codeBackground.setFill()
            NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6).fill()
            let text = NSAttributedString(string: "Drawing the diagram…", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]), size = text.size()
            text.draw(at: NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
        }
    }
}
