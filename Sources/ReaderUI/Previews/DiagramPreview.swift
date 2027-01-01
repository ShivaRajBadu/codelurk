import AppKit
import ReaderCore

extension PreviewType {
    static let diagram = PreviewType(["mmd", "mermaid"]) { input in
        input.text.map { DiagramPreview.Content(source: String(decoding: $0.units, as: UTF16.self), lineCount: $0.lineCount, size: input.size, width: input.width) }
    } view: { DiagramPreview(host: $0) } show: { view, content, keep in view.show(content, keepPlace: keep) }
}

/// A file with one Mermaid diagram. If it can't be drawn, its source and what is wrong with it.
final class DiagramPreview: NSView, PreviewView {
    struct Content { let source: String, lineCount: Int, size: CGFloat, width: CGFloat }
    private let host: PreviewHost, message = NSTextField(labelWithString: "")
    private(set) var picture: ZoomView?
    private(set) var problem: FormattedView?
    private(set) var content: Content?
    var textView: NSTextView? { problem?.textView }

    init(host: PreviewHost) {
        self.host = host
        super.init(frame: .zero)
        message.textColor = .secondaryLabelColor
        message.translatesAutoresizingMaskIntoConstraints = false
        addSubview(message)
        NSLayoutConstraint.activate([message.centerXAnchor.constraint(equalTo: centerXAnchor), message.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirty: NSRect) { Theme.background.setFill(); bounds.fill() }

    func show(_ c: Content, keepPlace: Bool) {
        content = c
        if let known = Mermaid.known(c.source) { show(known, keepPlace); return }
        // The picture before an edit stays until the new one is ready.
        if picture == nil, problem == nil { message.stringValue = "Drawing the diagram…" }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = Mermaid.draw(c.source)
            DispatchQueue.main.async { if let self, self.content?.source == c.source { self.show(outcome, keepPlace) } }
        }
    }

    private func show(_ outcome: Mermaid.Outcome, _ keepPlace: Bool) {
        guard let content else { return }
        message.stringValue = ""
        switch outcome {
        case .picture(let image):
            problem?.removeFromSuperview()
            problem = nil
            let v = picture ?? place(ZoomView(frame: bounds))
            v.show(image, keepPlace: keepPlace && picture != nil)
            picture = v
        case .problem(let text):
            picture?.removeFromSuperview()
            picture = nil
            let page = MarkdownPage(size: content.size)
            page.text.setAttributedString(Markdown.broken(.init(source: content.source, lines: 0...max(0, content.lineCount - 1), firstLine: 0, indent: 0, inside: [], place: 0), text, size: content.size))
            page.layOut(width: FormattedView.column(content.width))
            let v = problem ?? place(FormattedView(host: host))
            v.show(page, keepPosition: keepPlace)
            problem = v
        }
    }
    private func place<V: NSView>(_ v: V) -> V {
        v.frame = bounds
        v.autoresizingMask = [.width, .height]
        addSubview(v)
        return v
    }

    /// A comment is about the whole diagram.
    func selectedLines() -> (lines: ClosedRange<Int>, view: NSView, place: NSRect?)? {
        problem?.selectedLines() ?? content.map { (0...max(0, $0.lineCount - 1), self, NSRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)) }
    }
}
