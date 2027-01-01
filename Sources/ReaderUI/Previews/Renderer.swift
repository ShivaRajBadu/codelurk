import AppKit
import ReaderCore

/// Shows pictures, and formatted pages where one is wanted.
struct PageRenderer: Renderer {
    /// The size of ordinary text on a page. Nil shows the source.
    let size: CGFloat?
    /// The width there is for a page.
    let width: CGFloat

    func picture(_ file: DocumentRequest, _ data: Data) -> (picture: Any, width: Int, height: Int)? {
        guard Picture.extensions.contains((file.rel as NSString).pathExtension.lowercased()), let (image, pixels) = Picture.decode(data) else { return nil }
        return (image, Int(pixels.width), Int(pixels.height))
    }
    func page(_ file: DocumentRequest, _ data: Data, _ text: SourceText?) -> Any? {
        size.flatMap { PreviewType.load(PreviewInput(root: file.root, rel: file.rel, data: data, text: text, size: $0, width: width)) }
    }
}

extension Document {
    var image: NSImage? { picture as? NSImage }
    var preview: LoadedPreview? { page as? LoadedPreview }
}
