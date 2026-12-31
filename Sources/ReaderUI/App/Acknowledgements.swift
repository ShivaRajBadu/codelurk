import AppKit

/// The licences of the parts of the app that others made.
enum Acknowledgements {
    /// Made at first use, and kept while the app runs.
    static let window: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
        w.title = "Acknowledgements"
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 360, height: 240)
        let scroll = NSTextView.scrollableTextView(), text = scroll.documentView as! NSTextView
        text.isEditable = false
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.textColor = Theme.text
        text.backgroundColor = Theme.background
        text.textContainerInset = NSSize(width: 16, height: 16)
        text.string = Resource.url("Acknowledgements.txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "This part of the app is missing."
        text.setAccessibilityLabel("Acknowledgements")
        w.contentView = scroll
        w.initialFirstResponder = text
        w.center()
        return w
    }()
}
