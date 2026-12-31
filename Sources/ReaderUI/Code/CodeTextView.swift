import AppKit
import ReaderCore

/// The code itself. Text is made of rows: lines of the file, and lines that were removed from it.
final class CodeTextView: NSTextView {
    private(set) var rows: [Row] = []
    /// Where each row starts in the text.
    private var starts: [Int32] = []
    var lineHeight: CGFloat = 18

    func show(_ rows: [Row], starts: [Int32], text: NSAttributedString) {
        self.rows = rows
        self.starts = starts
        setSelectedRange(NSRange(location: 0, length: 0))
        textStorage?.setAttributedString(text)
    }

    // MARK: Rows

    /// Every line has the same height and never wraps, so row positions are plain arithmetic.
    func rowRange(in rect: NSRect) -> Range<Int> {
        let top = Int(max(0, (rect.minY - textContainerOrigin.y) / lineHeight))
        let bottom = Int(max(0, ((rect.maxY - textContainerOrigin.y) / lineHeight).rounded(.up)))
        return min(top, rows.count)..<max(min(top, rows.count), min(bottom, rows.count))
    }
    func y(ofRow row: Int) -> CGFloat { textContainerOrigin.y + CGFloat(row) * lineHeight }

    /// The row that holds a character. Rows start in order, so this halves the search each time.
    func row(at index: Int) -> Int {
        var low = 0, high = starts.count
        while high - low > 1 { let mid = (low + high) / 2; if Int(starts[mid]) <= index { low = mid } else { high = mid } }
        return low
    }
    /// The characters of a row, without its line ending.
    func characters(ofRow row: Int) -> NSRange {
        let start = Int(starts[row]), end = row + 1 < starts.count ? Int(starts[row + 1]) - 1 : (string as NSString).length
        return NSRange(location: start, length: end - start)
    }
    /// The row that shows a line of the current file, or the next one if that line isn't shown.
    func row(ofLine line: Int32) -> Int? { rows.firstIndex { $0.isCurrent && $0.line >= line } }

    // MARK: Names

    /// ⌘-click asks for a definition, ⇧⌘-click for uses.
    var onNameClick: ((_ name: String, _ uses: Bool) -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let name = name(at: characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))) {
            onNameClick?(name, event.modifierFlags.contains(.shift))
        } else { super.mouseDown(with: event) }
    }

    /// The identifier around a character position.
    func name(at index: Int) -> String? {
        let s = string as NSString
        func isWord(_ i: Int) -> Bool {
            let c = s.character(at: i)
            return (c | 32) &- 97 < 26 || c &- 48 < 10 || c == 95 || c == 36 || c > 127
        }
        var a = min(index, s.length), b = a
        while a > 0, isWord(a - 1) { a -= 1 }
        while b < s.length, isWord(b) { b += 1 }
        guard b > a, b - a <= 200, s.character(at: a) &- 48 >= 10 else { return nil }
        return s.substring(with: NSRange(location: a, length: b - a))
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        for i in rowRange(in: rect) where rows[i].kind != .same {
            (rows[i].kind == .added ? Theme.addedRow : rows[i].kind == .removed ? Theme.removedRow : Theme.fillerRow).setFill()
            NSRect(x: rect.minX, y: y(ofRow: i), width: rect.width, height: lineHeight).fill(using: .sourceOver)
        }
    }
}
