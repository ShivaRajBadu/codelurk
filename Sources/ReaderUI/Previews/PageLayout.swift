import AppKit

/// The area for the text of a page. It flows around pictures that were put on the left or right.
final class PageContainer: NSTextContainer {
    struct Side {
        /// Its place in the text, and the first letter of the line that it begins beside.
        var at: Int, from: Int
        let cell: PictureCell, isRight: Bool
        /// Known as soon as that line is laid out.
        fileprivate(set) var frame: NSRect?
    }
    static let most = 200
    private(set) var sides: [Side] = []
    /// Lines that begin below all of those before them.
    private var ends: Set<Int> = []
    /// The size of letters, and how wide the text may be. A table can be wider.
    var letters: CGFloat = 14, column: CGFloat = 600
    private var gap: CGFloat { letters * 1.25 }

    func add(_ cell: PictureCell, isRight: Bool, at: Int, from: Int) { sides.append(Side(at: at, from: from, cell: cell, isRight: isRight)) }
    func end(at: Int) { ends.insert(at) }
    /// The text is laid out anew.
    func reset() { for i in sides.indices { sides[i].frame = nil } }
    /// The text behind a place has moved.
    func move(after place: Int, by n: Int) {
        for i in sides.indices {
            if sides[i].at > place { sides[i].at += n }
            if sides[i].from > place { sides[i].from += n }
        }
        ends = Set(ends.map { $0 > place ? $0 + n : $0 })
    }

    /// Keeps the layout manager from moving finished lines up or down, where there may be less room.
    override var isSimpleRectangularTextContainer: Bool { sides.isEmpty }

    override func lineFragmentRect(forProposedRect proposed: NSRect, at index: Int, writingDirection: NSWritingDirection, remaining: UnsafeMutablePointer<NSRect>?) -> NSRect {
        var line = super.lineFragmentRect(forProposedRect: proposed, at: index, writingDirection: writingDirection, remaining: remaining)
        guard !sides.isEmpty, !line.isEmpty else { return line }
        for i in sides.indices {
            // What comes later gets its place when its line does, also if everything is laid out again.
            if sides[i].from > index { sides[i].frame = nil } else if sides[i].frame == nil { sides[i].frame = place(i, from: line.minY) }
        }
        if ends.contains(index) {
            line.origin.y = sides.reduce(line.minY) { max($0, $1.frame.map { $0.maxY + letters * 0.4 } ?? 0) }
            return line
        }
        while true {
            var left = line.minX, right = line.maxX, bottom = CGFloat.infinity
            for s in sides {
                guard let f = s.frame, f.minY < line.maxY, f.maxY > line.minY else { continue }
                if s.isRight { right = min(right, f.minX - gap + lineFragmentPadding) } else { left = max(left, f.maxX + gap - lineFragmentPadding) }
                bottom = min(bottom, f.maxY)
            }
            if bottom == .infinity || left == line.minX && right == line.maxX { return line }
            if right - left > letters * 8 { return NSRect(x: left, y: line.minY, width: right - left, height: line.height) }
            line.origin.y = bottom // Too narrow for words.
        }
    }

    /// The next free place on its side, and never above the one before. Browsers do the same.
    private func place(_ i: Int, from top: CGFloat) -> NSRect {
        let edges = lineFragmentPadding...max(lineFragmentPadding + 1, column - lineFragmentPadding), size = sides[i].cell.size(in: edges.upperBound - edges.lowerBound), before = sides[..<i]
        var y = before.reduce(top) { max($0, $1.frame?.minY ?? 0) }
        while true {
            var left = edges.lowerBound, right = edges.upperBound, bottom = CGFloat.infinity
            for s in before {
                guard let f = s.frame, f.minY < y + size.height, f.maxY > y else { continue }
                if s.isRight { right = min(right, f.minX - gap) } else { left = max(left, f.maxX + gap) }
                bottom = min(bottom, f.maxY)
            }
            if bottom == .infinity || right - left >= size.width { return NSRect(x: sides[i].isRight ? right - size.width : left, y: y, width: size.width, height: size.height) }
            y = bottom
        }
    }
}

/// Draws the boxes behind words that are code only as wide as those are. AppKit lets them go on to the edge of the page where a line ends.
final class PageLayout: NSLayoutManager {
    private var origin = NSPoint.zero

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        self.origin = origin
        super.drawBackground(forGlyphRange: glyphs, at: origin)
    }

    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        // The selection is drawn here too.
        guard let text = textStorage, range.length > 0, NSMaxRange(range) <= text.length, color == Theme.codeBackground, text.attribute(.backgroundColor, at: range.location, effectiveRange: nil) as? NSColor == color,
              let font = text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else {
            super.fillBackgroundRectArray(rects, count: count, forCharacterRange: range, color: color)
            return
        }
        color.setFill()
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil), side = font.pointSize * 0.2
        enumerateLineFragments(forGlyphRange: glyphs) { line, _, container, inLine, _ in
            let part = NSIntersectionRange(inLine, glyphs)
            guard part.length > 0 else { return }
            let box = self.boundingRect(forGlyphRange: part, in: container), baseline = line.minY + self.location(forGlyphAt: part.location).y
            let r = NSRect(x: box.minX - side, y: baseline - font.ascender - 1, width: box.width + 2 * side, height: font.ascender - font.descender + 2).offsetBy(dx: self.origin.x, dy: self.origin.y)
            NSBezierPath(roundedRect: r, xRadius: font.pointSize * 0.3, yRadius: font.pointSize * 0.3).fill()
        }
    }
}
