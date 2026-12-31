import AppKit
import ReaderCore

/// Everything needed to display one file. Built off the main thread.
struct Document {
    enum Marking { case content(Data), deleted, fromDisk }

    var rows: [Row] = []
    var text = NSAttributedString()
    var message: String?
    var image: NSImage?
    var preview: Preview?
    /// The earlier version, when shown side by side.
    var oldRows: [Row] = []
    var oldText = NSAttributedString()
    var added = 0
    var removed = 0
    var marking = Marking.fromDisk

    static let maxOpenSize = 20_000_000
    static let maxHighlightUnits = 1_500_000
    /// AppKit lays out very long lines (minified files) extremely slowly.
    static let maxLineUnits = 5_000

    static func load(path: String, name: String, change: Change?, baseline: Workspace.Baseline?, showChanges: Bool, previewSize: CGFloat? = nil, root: String = "", rel: String = "", sideBySide: Bool = false, attributes: [NSAttributedString.Key: Any]) -> Document {
        var doc = Document()
        var old: SourceText?
        if case .content(let d)? = baseline { old = SourceText(data: d) }
        let language = Language.forFile(name)

        var st = stat()
        guard stat(path, &st) == 0 else {
            if change?.kind == .deleted {
                doc.marking = .deleted
                guard let old else { doc.message = "This file was deleted."; return doc }
                if !old.units.isEmpty { doc.rows = (0..<old.lineCount).map { Row(kind: .removed, line: Int32($0)) } }
                doc.removed = doc.rows.count
                doc.compose(new: SourceText(""), old: old, language: language, attributes: attributes)
            } else { doc.message = "This file can’t be found. It may have been moved or deleted." }
            return doc
        }
        // Reading a pipe or device could block forever.
        guard st.st_mode & S_IFMT == S_IFREG else { doc.message = "This isn’t a regular file, so it can’t be shown."; return doc }
        guard st.st_size <= maxOpenSize else {
            doc.message = "This file is too large to show (\(ByteCountFormatter.string(fromByteCount: st.st_size, countStyle: .file)))."
            return doc
        }
        guard let data = FileManager.default.contents(atPath: path) else {
            doc.message = "You don’t have permission to read this file."
            return doc
        }
        doc.marking = .content(data)
        if imageTypes.contains((name as NSString).pathExtension.lowercased()), let (image, size) = image(from: data) {
            doc.image = image
            doc.message = "\(Int(size.width)) × \(Int(size.height)) pixels, \(ByteCountFormatter.string(fromByteCount: st.st_size, countStyle: .file))"
            return doc
        }
        let kind = previewSize == nil ? nil : Preview.kind(name)
        if kind == .pdf, data.starts(with: Array("%PDF".utf8)) { doc.preview = .pdf(data); return doc }
        guard let new = SourceText(data: data) else { doc.message = "This is a binary file, so it can’t be shown as text."; return doc }
        if let previewSize, let kind, !new.units.isEmpty {
            switch kind {
            case .markdown:
                if data.count <= Markdown.maxSize {
                    doc.preview = Markdown.render(String(decoding: new.units, as: UTF16.self), size: previewSize) { link in
                        guard let target = Preview.resolve(link, from: rel), let d = Preview.read(target, root: root) else { return nil }
                        return image(from: d)?.0 ?? ((target as NSString).pathExtension.lowercased() == "svg" ? NSImage(data: d) : nil)
                    }.map(Preview.text)
                }
            case .html: doc.preview = .web(rel)
            case .svg: doc.preview = .svg(rel)
            case .table: doc.preview = .table(CSVTable(new, isTSV: name.lowercased().hasSuffix(".tsv")))
            case .pdf: break
            }
        }
        if showChanges, let old {
            doc.rows = LineDiff.rows(old: old, new: new)
            for r in doc.rows { if r.kind == .added { doc.added += 1 } else if r.kind == .removed { doc.removed += 1 } }
        } else if !new.units.isEmpty { doc.rows = (0..<new.lineCount).map { Row(kind: .same, line: Int32($0)) } }
        if sideBySide, doc.added + doc.removed > 0, let old {
            let sides = LineDiff.sideBySide(doc.rows)
            var left = Document()
            left.rows = sides.old.map { $0.kind == .removed ? Row(kind: .same, line: $0.line) : $0 }
            left.compose(new: old, old: nil, language: language, attributes: attributes)
            doc.oldRows = sides.old
            doc.oldText = left.text
            doc.rows = sides.new
        }
        doc.compose(new: new, old: doc.removed > 0 ? old : nil, language: language, attributes: attributes)
        return doc
    }

    private static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tif", "tiff", "bmp", "ico", "icns", "avif"]

    /// Decodes at screen size, so a huge photo doesn't take hundreds of megabytes.
    private static func image(from data: Data) -> (NSImage, NSSize)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? CGFloat, let h = info[kCGImagePropertyPixelHeight] as? CGFloat,
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), 2000), kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        return (NSImage(cgImage: small, size: NSSize(width: small.width, height: small.height)), NSSize(width: w, height: h))
    }

    private mutating func compose(new: SourceText, old: SourceText?, language: Language?, attributes: [NSAttributedString.Key: Any]) {
        func tokens(_ t: SourceText?) -> [Token] {
            guard let t, let language, t.units.count <= Self.maxHighlightUnits else { return [] }
            return Highlighter.tokens(t, language)
        }
        let newTokens = tokens(new), oldTokens = tokens(old)
        var units: [UInt16] = []
        units.reserveCapacity(new.units.count + 64)
        var spans: [Token] = []
        spans.reserveCapacity(newTokens.count)
        // Rows visit each version's lines in order, so one cursor per version is enough.
        var newCursor = 0, oldCursor = 0

        func append(_ t: SourceText, _ line: Int, _ tokens: [Token], _ cursor: inout Int) {
            let r = t.lineRange(line)
            var end = min(r.upperBound, r.lowerBound + Self.maxLineUnits)
            if end < r.upperBound, t.units[end - 1] & 0xFC00 == 0xD800 { end -= 1 } // Don't split an emoji.
            let shift = units.count - r.lowerBound
            units.append(contentsOf: t.units[r.lowerBound..<end])
            while cursor < tokens.count, Int(tokens[cursor].start) < r.lowerBound { cursor += 1 }
            while cursor < tokens.count, Int(tokens[cursor].start) < r.upperBound {
                let k = tokens[cursor]
                let length = min(Int(k.length), end - Int(k.start))
                if length > 0 { spans.append(Token(start: Int32(Int(k.start) + shift), length: Int32(length), kind: k.kind)) }
                cursor += 1
            }
            if end < r.upperBound { units.append(contentsOf: Array("  … \(r.upperBound - end) more characters".utf16)) }
        }

        for (i, row) in rows.enumerated() {
            if i > 0 { units.append(10) }
            if row.kind == .filler { continue }
            if row.kind == .removed, let old { append(old, Int(row.line), oldTokens, &oldCursor) }
            else { append(new, Int(row.line), newTokens, &newCursor) }
        }
        let result = NSMutableAttributedString(string: NSString(characters: units, length: units.count) as String, attributes: attributes)
        result.beginEditing()
        for s in spans { result.addAttribute(.foregroundColor, value: Theme.color(s.kind), range: NSRange(location: Int(s.start), length: Int(s.length))) }
        result.endEditing()
        text = result
    }
}
