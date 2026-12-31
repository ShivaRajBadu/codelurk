import AppKit
import ReaderCore

/// A way to show a kind of file other than as source.
/// To add one: write a `PreviewView`, describe it in an extension of this type, and list it in `all`.
struct PreviewType {
    /// File name endings, in lower case and without the dot.
    let extensions: Set<String>
    /// False for files that aren't text, which have nothing else to show.
    var hasSource = true
    /// Open the preview straight away. Changed files still open as source, to show what changed.
    var opensFirst = true
    var opensInBrowser = false
    /// The button that leaves the source.
    var action = "Show Preview"
    fileprivate let load: (PreviewInput) -> LoadedPreview?

    static let all: [PreviewType] = [.markdown, .diagram, .web, .svg, .pdf, .table]

    static func forFile(_ rel: String) -> PreviewType? {
        let ending = (rel as NSString).pathExtension.lowercased()
        return all.first { $0.extensions.contains(ending) }
    }

    /// Reads a file for its preview, off the main thread. Nil means there is nothing to preview, so the source is shown.
    static func load(_ input: PreviewInput) -> LoadedPreview? { forFile(input.rel).flatMap { $0.load(input) } }

    /// - Parameters:
    ///   - sharesView: Use one view for several files. For views that are slow to make.
    ///   - load: Reads the file, off the main thread.
    ///   - view: Makes the view.
    ///   - show: Fills the view. The last value is true when the same file is shown again after an edit, so the view should stay where it is.
    init<Content, View: PreviewView>(_ extensions: Set<String>, hasSource: Bool = true, opensFirst: Bool = true, opensInBrowser: Bool = false, action: String = "Show Preview", sharesView: Bool = false,
                                     load: @escaping (PreviewInput) -> Content?, view: @escaping (PreviewHost) -> View, show: @escaping (View, Content, Bool) -> Void) {
        self.extensions = extensions
        self.hasSource = hasSource
        self.opensFirst = opensFirst
        self.opensInBrowser = opensInBrowser
        self.action = action
        self.load = { input in
            guard let content = load(input) else { return nil }
            return LoadedPreview { old, host, isSameFile in
                let v = (isSameFile || sharesView ? old as? View : nil) ?? view(host)
                return (v, { show(v, content, isSameFile && v === old) })
            }
        }
    }
}

/// The file a preview is made from.
struct PreviewInput {
    /// The opened folder, and the file's path inside it.
    let root: String, rel: String
    let data: Data
    /// Nil for files that aren't text.
    let text: SourceText?
    /// The size of ordinary text.
    let size: CGFloat
    /// The width it is going to be shown at.
    let width: CGFloat
}

/// A file that is ready to be shown.
struct LoadedPreview {
    /// Gives the view to use, which may be the one already on screen, and what fills it once it is in place. On the main thread.
    let prepare: (_ old: PreviewView?, _ host: PreviewHost, _ isSameFile: Bool) -> (view: PreviewView, fill: () -> Void)
}

/// What a preview may use from the window around it.
final class PreviewHost {
    /// The opened folder, which previews may read from.
    var root = ""
    /// Opens a web link in the browser, or a file of this folder here.
    var onLink: ((URL) -> Void)?
}

protocol PreviewView: NSView {
    /// The text on screen, for finding and copying. Nil if it isn't in a text view.
    var textView: NSTextView? { get }
    /// The first line of the file on screen, counted from 0, for previews that know which line is where.
    var topLine: Int? { get }
    /// Scrolls to a line of the file, and marks it if the reader asked for it. Returns false if this preview can’t.
    func show(line: Int, isJump: Bool) -> Bool
    /// Scrolls to a heading or another place that links lead to, by its name.
    func show(part: String) -> Bool
    var headings: [MarkdownPage.Heading]? { get }
    /// The lines of the file that a comment would be about, and where they are on screen.
    func selectedLines() -> (lines: ClosedRange<Int>, view: NSView, place: NSRect)?
    /// Files in the folder changed, and the preview may be using them.
    func filesChanged()
    /// The view left the screen for good.
    func close()
}
extension PreviewView {
    var textView: NSTextView? { nil }
    var topLine: Int? { nil }
    func show(line: Int, isJump: Bool) -> Bool { false }
    func show(part: String) -> Bool { false }
    var headings: [MarkdownPage.Heading]? { nil }
    func selectedLines() -> (lines: ClosedRange<Int>, view: NSView, place: NSRect)? { nil }
    func filesChanged() {}
    func close() {}
}

/// Finds and reads files for previews, and keeps them inside the opened folder.
enum PreviewFiles {
    /// Follows a relative link from one file to another. Returns nil if it leads out of the folder.
    static func resolve(_ link: String, from rel: String) -> String? {
        var parts: [Substring] = []
        for p in ((link.hasPrefix("/") ? "" : (rel as NSString).deletingLastPathComponent + "/") + link).split(separator: "/") where p != "." {
            if p != ".." { parts.append(p) } else if parts.popLast() == nil { return nil }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    /// Whether a page may be using a file of this kind: a style sheet, script, picture or the like.
    static func isPagePart(_ rel: String) -> Bool {
        ["html", "htm", "css", "js", "mjs", "json", "xml", "wasm", "svg", "png", "jpg", "jpeg", "gif", "webp", "avif", "ico", "bmp", "woff", "woff2", "ttf", "otf", "mp4", "webm", "mp3", "wav"].contains((rel as NSString).pathExtension.lowercased())
    }

    /// Refuses anything outside the folder (also through links) and files that hold secrets.
    static func read(_ rel: String, root: String) -> Data? {
        guard !Workspace.isSecret(rel), let real = realpath(root + "/" + rel, nil) else { return nil }
        let path = String(cString: real)
        free(real)
        var st = stat()
        guard path.hasPrefix(root + "/"), !Workspace.isSecret(path), stat(path, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size <= 50_000_000 else { return nil }
        return FileManager.default.contents(atPath: path)
    }
}
