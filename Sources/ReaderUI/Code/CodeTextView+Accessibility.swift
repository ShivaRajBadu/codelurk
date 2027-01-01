import AppKit
import ReaderCore

/// What VoiceOver needs to read the text.
extension CodeTextView {
    /// The whole text.
    var string: String { String(decoding: text.units, as: UTF16.self) }
    private var visibleCharacters: NSRange {
        let shown = rowRange(in: visibleRect)
        guard let first = shown.first, let last = shown.last else { return NSRange() }
        let start = characters(ofRow: first).location
        return NSRange(location: start, length: NSMaxRange(characters(ofRow: last)) - start)
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    override func accessibilityPerformShowMenu() -> Bool { guard let asking, !rows.isEmpty else { return false }; asking.openMenu(nil); return true }
    override func accessibilityValue() -> Any? { string }
    override func accessibilityNumberOfCharacters() -> Int { text.units.count }
    override func accessibilitySelectedText() -> String? { substring(selectedRange()) }
    override func accessibilitySelectedTextRange() -> NSRange { selectedRange() }
    override func setAccessibilitySelectedTextRange(_ range: NSRange) { setSelectedRange(clamp(range)); scrollRangeToVisible(selectedRange()) }
    override func accessibilityVisibleCharacterRange() -> NSRange { visibleCharacters }
    override func accessibilityInsertionPointLineNumber() -> Int { row(at: head) }
    override func accessibilityLine(for index: Int) -> Int { row(at: index) }
    override func accessibilityRange(forLine line: Int) -> NSRange {
        guard rows.indices.contains(line) else { return NSRange() }
        let r = characters(ofRow: line)
        return NSRange(location: r.location, length: min(r.length + 1, text.units.count - r.location))
    }
    override func accessibilityString(for range: NSRange) -> String? { substring(clamp(range)) }
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? { NSAttributedString(string: substring(clamp(range))) }
    override func accessibilityRange(for index: Int) -> NSRange {
        guard text.units.indices.contains(index) else { return NSRange() }
        let r = characters(ofRow: row(at: index))
        guard index < NSMaxRange(r) else { return NSRange(location: index, length: 1) }
        let c = (substring(r) as NSString).rangeOfComposedCharacterSequence(at: index - r.location)
        return NSRange(location: r.location + c.location, length: c.length)
    }
    override func accessibilityRange(for point: NSPoint) -> NSRange {
        guard let window else { return NSRange() }
        return accessibilityRange(for: index(at: convert(window.convertPoint(fromScreen: point), from: nil)))
    }
    override func accessibilityFrame(for range: NSRange) -> NSRect {
        let r = rects(for: clamp(range)).reduce(NSRect.null) { $0.union($1) }
        return r.isNull ? .zero : NSAccessibility.screenRect(fromView: self, rect: r)
    }
    private func clamp(_ range: NSRange) -> NSRange {
        let a = min(max(0, range.location), text.units.count)
        return NSRange(location: a, length: min(max(0, range.length), text.units.count - a))
    }
}
