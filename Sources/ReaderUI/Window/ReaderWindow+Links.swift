import AppKit
import ReaderCore

/// Links on pages.
extension ReaderWindow {
    /// Opens web links in the browser and links to files here. Anything else is ignored.
    func follow(link: URL) {
        if let scheme = link.scheme?.lowercased() {
            if ["http", "https", "mailto"].contains(scheme) { openExternally(link) } else { desk.notify("This kind of link can’t be opened") }
            return
        }
        let part = (link.fragment?.removingPercentEncoding ?? link.fragment).flatMap { $0.isEmpty ? nil : $0 }
        if link.path.isEmpty, let part {
            guard let preview = code.preview, preview.topLine != nil else { return }
            desk.rememberPlace()
            if !preview.show(part: part) { desk.notify("There is no “\(part)” in this file") }
            return
        }
        guard let root = desk.workspace?.root, let current = desk.current, let raw = link.path.removingPercentEncoding, !raw.isEmpty else { return }
        var isDirectory: ObjCBool = false
        guard let rel = PreviewFiles.resolve(raw, from: current), FileManager.default.fileExists(atPath: root + "/" + rel, isDirectory: &isDirectory), !isDirectory.boolValue else { desk.notify("“\(raw)” isn’t a file in this folder"); return }
        desk.open(rel, position: part.map { .part($0) })
    }
}
