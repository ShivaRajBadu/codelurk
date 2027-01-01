import AppKit
import ReaderCore

/// Both versions of a file, side by side.
extension ReaderWindow {
    func showOld(_ doc: Document) {
        let split = !doc.oldRows.isEmpty && doc.preview == nil
        if split, oldCode == nil, let parent = code.superview {
            let v = CodeView()
            v.showsMarks = false
            v.gutter.numbersRemoved = true
            v.textView.setAccessibilityLabel("Earlier version")
            v.textView.onNameClick = code.textView.onNameClick
            v.textView.onCopy = code.textView.onCopy
            v.textView.onGap = code.textView.onGap
            v.textView.asking = asking
            v.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(v, positioned: .below, relativeTo: code) // Under what lies on the code.
            splitConstraints = [v.leadingAnchor.constraint(equalTo: parent.leadingAnchor), v.topAnchor.constraint(equalTo: code.topAnchor), v.bottomAnchor.constraint(equalTo: code.bottomAnchor),
                                code.leadingAnchor.constraint(equalTo: v.trailingAnchor, constant: 1), v.widthAnchor.constraint(equalTo: code.widthAnchor)]
            v.onScroll = { [weak self, weak v] in if let v { self?.sync(from: v) } }
            code.onScroll = { [weak self] in if let self { sync(from: code) } }
            oldCode = v
        }
        guard let oldCode else { return }
        oldCode.isHidden = !split
        if split { codeLeading.isActive = false; NSLayoutConstraint.activate(splitConstraints) }
        else { NSLayoutConstraint.deactivate(splitConstraints); codeLeading.isActive = true }
        code.textView.partner = split ? oldCode.textView : nil
        oldCode.textView.partner = code.textView
        var left = Document()
        left.isProse = doc.isProse
        left.indentation = doc.indentation
        if split { left.rows = doc.oldRows; left.text = doc.oldText }
        isSyncing = true
        oldCode.show(left, position: .top)
        isSyncing = false
    }

    /// Scrolls the other side to the same place.
    func sync(from source: CodeView) {
        guard !isSyncing, let oldCode, !oldCode.isHidden else { return }
        isSyncing = true
        (source === code ? oldCode : code).match(scrollOf: source)
        isSyncing = false
    }

    /// The side with the keyboard, or the current version. While somebody writes, it is the side that is about.
    var sideInUse: CodeView {
        guard let oldCode, !oldCode.isHidden, window?.firstResponder === oldCode.textView || asking.hasKeyboard && asking.side === oldCode else { return code }
        return oldCode
    }
}
