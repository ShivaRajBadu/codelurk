import AppKit
import PDFKit

extension PreviewType {
    static let pdf = PreviewType(["pdf"], hasSource: false) { input in
        input.data.starts(with: Array("%PDF".utf8)) ? input.data : nil
    } view: { _ in PDFPreview() } show: { view, data, keep in view.show(data, keepPage: keep) }
}

final class PDFPreview: PDFView, PreviewView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        autoScales = true
        displaysPageBreaks = true
        setAccessibilityLabel("PDF")
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ data: Data, keepPage: Bool) {
        let page = keepPage ? document.flatMap { d in currentPage.map { d.index(for: $0) } } : nil
        document = PDFDocument(data: data)
        layoutDocumentView()
        guard let p = document?.page(at: page ?? 0) ?? document?.page(at: 0) else { return }
        go(to: PDFDestination(page: p, at: NSPoint(x: 0, y: p.bounds(for: displayBox).maxY)))
    }
}
