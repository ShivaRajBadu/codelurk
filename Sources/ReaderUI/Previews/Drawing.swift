import AppKit

/// Shapes and words, read from the SVG that Mermaid writes.
/// NSImage reads SVG too, but it ignores bold, slanted, coloured and shifted words, and gets several kinds of colour wrong.
/// Knows what Mermaid uses and nothing else: it never loads anything a drawing refers to.
final class Drawing: NSObject, XMLParserDelegate {
    private(set) var size = CGSize.zero
    /// Its words, in the order they are drawn.
    private(set) var words: [String] = []
    private var title: [String] = []
    /// What to draw, in order. Everything is worked out beforehand, so drawing again at another size is quick.
    private var steps: [(CGContext) -> Void] = []

    /// Nil if it isn't a drawing.
    init?(svg: String) {
        super.init()
        let parser = XMLParser(data: Data(svg.utf8))
        parser.delegate = self
        guard parser.parse(), size.width > 0, size.height > 0 else { return nil }
    }

    /// What VoiceOver says: the title and description its author gave it, and its words.
    var spoken: String { (title + words).joined(separator: ", ") }

    /// Draws into a context whose vertical axis points down.
    func draw(in rect: CGRect, _ c: CGContext) {
        c.saveGState()
        c.translateBy(x: rect.minX, y: rect.minY)
        c.scaleBy(x: rect.width / size.width, y: rect.height / size.height)
        for step in steps { step(c) }
        c.restoreGState()
    }

    // MARK: Reading

    /// The open elements. Each starts with the look of the one around it.
    private struct Element { let name: String; var look: [String: String]; var restores = false, layered = false }
    private var open: [Element] = []
    private var gradients: [String: Gradient] = [:]
    private struct Gradient { let inBox: Bool, from: CGFloat, to: CGFloat; var colors: [CGColor] = [], stops: [CGFloat] = [] }
    private var gradient: String?
    /// The line of words being read, and where it starts.
    private var line = NSMutableAttributedString(), pen = CGPoint.zero, struck: [NSRange] = []

    /// Values that children take over from the element around them.
    private static let inherited: Set<String> = ["fill", "fill-opacity", "fill-rule", "stroke", "stroke-width", "stroke-opacity", "stroke-dasharray", "stroke-dashoffset", "stroke-linecap", "stroke-linejoin", "stroke-miterlimit",
                                                "color", "font-family", "font-size", "font-weight", "font-style", "text-anchor", "dominant-baseline", "text-decoration", "letter-spacing", "xml:space"]

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        var own = attributes
        for part in own.removeValue(forKey: "style")?.split(separator: ";") ?? [] {
            let pair = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2 { own[pair[0]] = pair[1] }
        }
        let parent = open.last?.look ?? [:]
        if let size = own["font-size"] { own["font-size"] = "\(Self.length(size, of: Self.number(parent["font-size"], 16)))" }
        var e = Element(name: name, look: parent.merging(own.filter { Self.inherited.contains($0.key) }) { $1 })
        func n(_ key: String, _ other: CGFloat = 0) -> CGFloat { Self.number(own[key], other) }

        let move = own["transform"].map(Self.transform), opacity = n("opacity", 1), blend = Self.blends[own["mix-blend-mode"] ?? ""]
        if move != nil || opacity < 1 || blend != nil {
            e.restores = true
            e.layered = opacity < 1 || blend != nil
            steps.append { c in
                c.saveGState()
                if let move { c.concatenate(move) }
                if opacity < 1 || blend != nil { c.setAlpha(opacity); c.setBlendMode(blend ?? .normal); c.beginTransparencyLayer(auxiliaryInfo: nil) }
            }
        }
        open.append(e)

        switch name {
        case "svg":
            let box = (own["viewBox"] ?? "").split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }
            guard box.count == 4 else { break }
            if open.count == 1 { size = CGSize(width: box[2], height: box[3]) }
            let x = n("x") - box[0], y = n("y") - box[1]
            open[open.count - 1].restores = true
            steps.append { c in c.saveGState(); c.translateBy(x: x, y: y) }
        case "path": shape(Self.path(own["d"] ?? ""))
        case "rect":
            let r = CGRect(x: n("x"), y: n("y"), width: max(0, n("width")), height: max(0, n("height")))
            let rx = own["rx"] == nil ? n("ry") : n("rx"), ry = own["ry"] == nil ? n("rx") : n("ry")
            shape(CGPath(roundedRect: r, cornerWidth: min(max(0, rx), r.width / 2), cornerHeight: min(max(0, ry), r.height / 2), transform: nil))
        case "circle", "ellipse":
            let rx = name == "circle" ? n("r") : n("rx"), ry = name == "circle" ? n("r") : n("ry")
            shape(CGPath(ellipseIn: CGRect(x: n("cx") - rx, y: n("cy") - ry, width: rx * 2, height: ry * 2), transform: nil))
        case "line": shape(Self.path("M\(n("x1")) \(n("y1"))L\(n("x2")) \(n("y2"))"))
        case "polygon": shape(Self.path("M\(own["points"] ?? "")Z"))
        case "polyline": shape(Self.path("M\(own["points"] ?? "")"))
        case "image":
            // Only pictures inside the text itself. Others would have to be loaded.
            let area = CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height"))
            guard let href = own["href"], href.hasPrefix("data:image/"), let comma = href.firstIndex(of: ","), let data = Data(base64Encoded: String(href[href.index(after: comma)...])),
                  let image = Picture.decode(data)?.image, let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { break }
            let scale = min(area.width / image.size.width, area.height / image.size.height), size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            steps.append { c in
                c.saveGState()
                c.translateBy(x: area.midX, y: area.midY)
                c.scaleBy(x: 1, y: -1)
                c.draw(picture, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
                c.restoreGState()
            }
        case "linearGradient":
            gradient = own["id"]
            if let gradient { gradients[gradient] = Gradient(inBox: own["gradientUnits"] != "userSpaceOnUse", from: n("x1"), to: n("x2", 1)) }
        case "stop":
            if let gradient, let color = Self.color(own["stop-color"] ?? "") {
                gradients[gradient]?.colors.append(color.copy(alpha: color.alpha * n("stop-opacity", 1)) ?? color)
                gradients[gradient]?.stops.append(Self.length(own["offset"] ?? "0", of: 1))
            }
        case "text", "tspan":
            if own["x"] != nil || own["y"] != nil { finishLine(); pen = CGPoint(x: n("x", pen.x), y: n("y", pen.y)) }
            pen.x += n("dx")
            pen.y += n("dy")
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) {
        guard let e = open.last else { return }
        if e.name == "title" || e.name == "desc" { if open.count == 2 { title.append(text) }; return }
        guard e.name == "text" || e.name == "tspan" else { return }
        var text = text
        if e.look["xml:space"] != "preserve" {
            text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            if line.length == 0 || line.string.hasSuffix(" "), text.hasPrefix(" ") { text.removeFirst() }
        }
        let decoration = e.look["text-decoration"] ?? ""
        var attributes: [NSAttributedString.Key: Any] = [.font: Self.font(e.look), .kern: Self.number(e.look["letter-spacing"], 0)]
        attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = paint("fill", e.look).color ?? CGColor(gray: 0, alpha: 0)
        if decoration.contains("underline") { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if decoration.contains("line-through") { struck.append(NSRange(location: line.length, length: text.utf16.count)) }
        line.append(NSAttributedString(string: text, attributes: attributes))
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "text" { finishLine(); pen = .zero }
        if name == "linearGradient" { gradient = nil }
        let e = open.removeLast()
        if e.restores { steps.append { c in if e.layered { c.endTransparencyLayer() }; c.restoreGState() } }
    }

    /// Places the words read so far. They can only be placed once all are known, since a line may be centred.
    private func finishLine() {
        defer { line = NSMutableAttributedString(); struck = [] }
        guard line.length > 0, let look = open.last?.look else { return }
        let word = line.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !word.isEmpty { words.append(word) }
        let set = CTLineCreateWithAttributedString(line), font = Self.font(look)
        let width = CGFloat(CTLineGetTypographicBounds(set, nil, nil, nil)) - CTLineGetTrailingWhitespaceWidth(set)
        var at = pen
        switch look["text-anchor"] { case "middle": at.x -= width / 2; case "end": at.x -= width; default: break }
        switch look["dominant-baseline"] {
        case "middle": at.y += CTFontGetXHeight(font) / 2
        case "central": at.y += (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2
        case "hanging": at.y += CTFontGetAscent(font) * 0.8
        case "text-before-edge": at.y += CTFontGetAscent(font)
        default: break
        }
        let lines = struck.map { r in (CTLineGetOffsetForStringIndex(set, r.location, nil), CTLineGetOffsetForStringIndex(set, NSMaxRange(r), nil)) }
        let color = paint("fill", look).color, middle = CTFontGetXHeight(font) / 2, thickness = max(1, CTFontGetUnderlineThickness(font))
        steps.append { c in
            c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            c.textPosition = at
            CTLineDraw(set, c)
            if let color { for (from, to) in lines { c.setFillColor(color); c.fill([CGRect(x: at.x + from, y: at.y - middle, width: to - from, height: thickness)]) } }
        }
    }

    private func shape(_ path: CGPath) {
        guard let look = open.last?.look, !path.isEmpty else { return }
        let fill = paint("fill", look), stroke = paint("stroke", look), width = Self.number(look["stroke-width"], 1)
        let rule: CGPathFillRule = look["fill-rule"] == "evenodd" ? .evenOdd : .winding
        let dash = (look["stroke-dasharray"] ?? "").split { $0 == " " || $0 == "," }.compactMap { Double($0.replacingOccurrences(of: "px", with: "")) }.map { CGFloat($0) }
        let phase = Self.number(look["stroke-dashoffset"], 0), miter = Self.number(look["stroke-miterlimit"], 4)
        let cap: CGLineCap = look["stroke-linecap"] == "round" ? .round : look["stroke-linecap"] == "square" ? .square : .butt
        let join: CGLineJoin = look["stroke-linejoin"] == "round" ? .round : look["stroke-linejoin"] == "bevel" ? .bevel : .miter
        steps.append { c in
            if fill.isVisible {
                c.addPath(path)
                fill.fill(c, box: path.boundingBoxOfPath, rule: rule)
            }
            guard stroke.isVisible, width > 0 else { return }
            c.setLineWidth(width)
            c.setLineCap(cap)
            c.setLineJoin(join)
            c.setMiterLimit(miter)
            c.setLineDash(phase: phase, lengths: dash.contains { $0 > 0 } ? dash : [])
            c.addPath(path)
            stroke.stroke(c, box: path.boundingBoxOfPath)
        }
    }

    // MARK: Colours

    /// One colour, or a change from one to another across the shape.
    private struct Paint {
        var color: CGColor?, gradient: Gradient?
        var isVisible: Bool { gradient != nil || (color?.alpha ?? 0) > 0 }

        func fill(_ c: CGContext, box: CGRect, rule: CGPathFillRule) {
            if let color { c.setFillColor(color); c.fillPath(using: rule); return }
            c.saveGState()
            c.clip(using: rule)
            drawGradient(c, box)
            c.restoreGState()
        }
        func stroke(_ c: CGContext, box: CGRect) {
            if let color { c.setStrokeColor(color); c.strokePath(); return }
            c.saveGState()
            c.replacePathWithStrokedPath()
            c.clip()
            drawGradient(c, box)
            c.restoreGState()
        }
        private func drawGradient(_ c: CGContext, _ box: CGRect) {
            guard let g = gradient, let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: g.colors as CFArray, locations: g.stops) else { return }
            func x(_ v: CGFloat) -> CGFloat { g.inBox ? box.minX + v * box.width : v }
            c.drawLinearGradient(shade, start: CGPoint(x: x(g.from), y: 0), end: CGPoint(x: x(g.to), y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    private func paint(_ key: String, _ look: [String: String]) -> Paint {
        let value = look[key] ?? (key == "fill" ? "#000" : "none"), alpha = Self.length(look[key + "-opacity"] ?? "1", of: 1)
        if value.hasPrefix("url(#"), var gradient = gradients[String(value.dropFirst(5).dropLast())] {
            gradient.colors = gradient.colors.map { $0.copy(alpha: $0.alpha * alpha) ?? $0 }
            return Paint(gradient: gradient)
        }
        guard let color = Self.color(value == "currentColor" ? look["color"] ?? "#000" : value) else { return Paint() }
        return Paint(color: color.copy(alpha: color.alpha * alpha))
    }

    private static let blends: [String: CGBlendMode] = ["multiply": .multiply, "screen": .screen, "overlay": .overlay, "darken": .darken, "lighten": .lighten]

    /// Reads a colour as style sheets write it. Nil for none, and for the few kinds it doesn't know.
    static func color(_ s: String) -> CGColor? {
        let s = s.trimmingCharacters(in: .whitespaces).lowercased()
        func make(_ hex: Substring) -> CGColor? {
            let digits = hex.compactMap(\.hexDigitValue).map { CGFloat($0) }, short = hex.count < 6
            guard digits.count == hex.count, [3, 4, 6, 8].contains(hex.count) else { return nil }
            let v = short ? digits.map { $0 * 17 / 255 } : stride(from: 0, to: digits.count, by: 2).map { (digits[$0] * 16 + digits[$0 + 1]) / 255 }
            return CGColor(srgbRed: v[0], green: v[1], blue: v[2], alpha: v.count == 4 ? v[3] : 1)
        }
        if s.hasPrefix("#") { return make(s.dropFirst()) }
        if let hex = names[s.replacingOccurrences(of: "grey", with: "gray")] { return make(hex) }
        guard s.hasSuffix(")"), let start = s.firstIndex(of: "(") else { return nil }
        let v = s[s.index(after: start)...].dropLast().split { " ,/".contains($0) }.map(String.init), kind = s[..<start]
        guard v.count == 3 || v.count == 4 else { return nil }
        let alpha = v.count == 4 ? length(v[3], of: 1) : 1
        switch kind {
        case "rgb", "rgba": return CGColor(srgbRed: length(v[0], of: 255) / 255, green: length(v[1], of: 255) / 255, blue: length(v[2], of: 255) / 255, alpha: alpha)
        case "hsl", "hsla":
            let hue = number(v[0], 0) / 30, saturation = number(v[1], 0) / 100, light = number(v[2], 0) / 100, k = saturation * min(light, 1 - light)
            let rgb = [0, 8, 4].map { (o: CGFloat) -> CGFloat in
                let t = (o + hue).truncatingRemainder(dividingBy: 12), turn = t < 0 ? t + 12 : t
                return light - k * max(-1, min(turn - 3, 9 - turn, 1))
            }
            return CGColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: alpha)
        default: return nil
        }
    }

    // MARK: Numbers, fonts and paths

    /// The number that a value such as `2px` starts with.
    private static func number(_ s: String?, _ other: CGFloat) -> CGFloat {
        guard let s else { return other }
        return s.withCString { start in
            var end: UnsafeMutablePointer<CChar>?
            let v = strtod(start, &end)
            return end.map { UnsafePointer($0) } == start || !v.isFinite ? other : CGFloat(v)
        }
    }
    /// A number that may be a part of something else, such as `50%` or `1.2em`.
    private static func length(_ s: String, of whole: CGFloat) -> CGFloat {
        let v = number(s, 0)
        return s.hasSuffix("%") ? v / 100 * whole : s.hasSuffix("em") ? v * whole : v
    }

    private static func font(_ look: [String: String]) -> CTFont {
        let size = max(1, number(look["font-size"], 16)), weight = look["font-weight"] ?? ""
        let isBold = weight.hasPrefix("bold") || number(weight, 400) >= 600
        var traits: CTFontSymbolicTraits = []
        if isBold { traits.insert(.traitBold) }
        if ["italic", "oblique"].contains(look["font-style"]) { traits.insert(.traitItalic) }
        // Emoji are wider than the letters around them in small sizes, which would push words out of their boxes. So the font is a large one, made smaller.
        var shrink = CGAffineTransform(scaleX: 0.25, y: 0.25)
        for family in (look["font-family"] ?? "").split(separator: ",") {
            let name = family.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            let wanted = ["sans-serif": "Helvetica", "serif": "Times New Roman", "monospace": "Menlo", "system-ui": "Helvetica Neue"][name] ?? name
            let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: wanted, kCTFontTraitsAttribute: [kCTFontSymbolicTrait: traits.rawValue]] as CFDictionary)
            if let found = CTFontDescriptorCreateMatchingFontDescriptor(descriptor, Set([kCTFontFamilyNameAttribute as String]) as CFSet) { return CTFontCreateWithFontDescriptor(found, size * 4, &shrink) }
        }
        return CTFontCreateWithName("Helvetica" as CFString, size * 4, &shrink)
    }

    private static func transform(_ s: String) -> CGAffineTransform {
        var all = CGAffineTransform.identity
        for part in s.split(separator: ")") {
            let pair = part.split(separator: "(")
            guard pair.count == 2 else { continue }
            let v = pair[1].split { $0 == "," || $0 == " " }.map { number(String($0), 0) }
            func n(_ i: Int, _ other: CGFloat = 0) -> CGFloat { i < v.count ? v[i] : other }
            let t: CGAffineTransform
            switch pair[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,")) {
            case "translate": t = CGAffineTransform(translationX: n(0), y: n(1))
            case "scale": t = CGAffineTransform(scaleX: n(0, 1), y: n(1, n(0, 1)))
            case "rotate": t = CGAffineTransform(translationX: n(1), y: n(2)).rotated(by: n(0) * .pi / 180).translatedBy(x: -n(1), y: -n(2))
            case "skewX": t = CGAffineTransform(a: 1, b: 0, c: tan(n(0) * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewY": t = CGAffineTransform(a: 1, b: tan(n(0) * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            case "matrix": t = CGAffineTransform(a: n(0, 1), b: n(1), c: n(2), d: n(3, 1), tx: n(4), ty: n(5))
            default: continue
            }
            all = t.concatenating(all)
        }
        return all
    }

    /// Reads the outline of a `<path>`. Stops at the first mistake, and keeps what came before it.
    static func path(_ d: String) -> CGPath {
        let path = CGMutablePath(), s = Array(d.utf8)
        var i = 0, command: UInt8 = 0, at = CGPoint.zero, start = CGPoint.zero, control = CGPoint.zero, previous: UInt8 = 0
        func skip() { while i < s.count, s[i] <= 32 || s[i] == 44 { i += 1 } }
        func number() -> CGFloat? {
            skip()
            let from = i
            var dots = 0
            while i < s.count {
                let c = s[i]
                if c == 46 { dots += 1; if dots > 1 { break } }
                else if c == 45 || c == 43 { if i > from, s[i - 1] | 32 != 101 { break } }
                else if c | 32 == 101 { dots = 1 }
                else if c < 48 || c > 57 { break }
                i += 1
            }
            guard i > from, let v = Double(String(decoding: s[from..<i], as: UTF8.self)), abs(v) < 1e7 else { return nil }
            return CGFloat(v)
        }
        /// The two switches of an arc may be written without a space after them.
        func flag() -> Bool? { skip(); guard i < s.count, s[i] == 48 || s[i] == 49 else { return nil }; i += 1; return s[i - 1] == 49 }
        func point(_ relative: Bool) -> CGPoint? {
            guard let x = number(), let y = number() else { return nil }
            return relative ? CGPoint(x: at.x + x, y: at.y + y) : CGPoint(x: x, y: y)
        }
        /// The control point that continues the last curve smoothly.
        func mirrored(_ kinds: String) -> CGPoint { kinds.utf8.contains(previous) ? CGPoint(x: 2 * at.x - control.x, y: 2 * at.y - control.y) : at }

        while true {
            skip()
            guard i < s.count else { return path }
            if s[i] | 32 >= 97, s[i] | 32 <= 122 { command = s[i]; i += 1 }
            let relative = command >= 97
            guard !path.isEmpty || command | 32 == 109 else { return path }
            switch command | 32 {
            case 109: // m
                guard let p = point(relative) else { return path }
                path.move(to: p); at = p; start = p
                command = relative ? 108 : 76 // More points after a move are lines.
            case 108: // l
                guard let p = point(relative) else { return path }
                path.addLine(to: p); at = p
            case 104: // h
                guard let x = number() else { return path }
                at.x = relative ? at.x + x : x; path.addLine(to: at)
            case 118: // v
                guard let y = number() else { return path }
                at.y = relative ? at.y + y : y; path.addLine(to: at)
            case 99, 115: // c, s
                guard let a = command | 32 == 99 ? point(relative) : mirrored("cs"), let b = point(relative), let p = point(relative) else { return path }
                path.addCurve(to: p, control1: a, control2: b); control = b; at = p
            case 113, 116: // q, t
                guard let a = command | 32 == 113 ? point(relative) : mirrored("qt"), let p = point(relative) else { return path }
                path.addQuadCurve(to: p, control: a); control = a; at = p
            case 97: // a
                guard let rx = number(), let ry = number(), let turn = number(), let isLarge = flag(), let isClockwise = flag(), let p = point(relative) else { return path }
                arc(path, from: at, to: p, rx: abs(rx), ry: abs(ry), turn: turn * .pi / 180, isLarge: isLarge, isClockwise: isClockwise); at = p
            case 122: path.closeSubpath(); at = start // z
            default: return path
            }
            previous = command | 32
            if previous == 122 { command = 0 }
        }
    }

    /// An arc is given by its two ends; this finds its centre, as described in the SVG standard (F.6.5).
    private static func arc(_ path: CGMutablePath, from: CGPoint, to: CGPoint, rx: CGFloat, ry: CGFloat, turn: CGFloat, isLarge: Bool, isClockwise: Bool) {
        guard rx > 0, ry > 0, from != to else { path.addLine(to: to); return }
        // Turned and stretched until the ellipse is a circle of size 1, where the centre is easy to find.
        let toCircle = CGAffineTransform(scaleX: 1 / rx, y: 1 / ry).rotated(by: -turn)
        var a = from.applying(toCircle), b = to.applying(toCircle), scale: CGFloat = 1
        let half = hypot(b.x - a.x, b.y - a.y) / 2
        if half > 1 { scale = half; a = CGPoint(x: a.x / half, y: a.y / half); b = CGPoint(x: b.x / half, y: b.y / half) } // Too small to reach both ends, so it grows.
        let d = hypot(b.x - a.x, b.y - a.y), side = sqrt(max(0, 1 - d * d / 4)) / d * (isLarge == isClockwise ? -1 : 1)
        let center = CGPoint(x: (a.x + b.x) / 2 - side * (b.y - a.y), y: (a.y + b.y) / 2 + side * (b.x - a.x))
        path.addArc(center: center, radius: 1, startAngle: atan2(a.y - center.y, a.x - center.x), endAngle: atan2(b.y - center.y, b.x - center.x), clockwise: !isClockwise,
                    transform: CGAffineTransform(scaleX: scale, y: scale).concatenating(toCircle.inverted()))
    }

    /// The colours that have names in style sheets.
    private static let names: [String: Substring] = Dictionary(uniqueKeysWithValues: """
    aliceblue f0f8ff antiquewhite faebd7 aqua 00ffff aquamarine 7fffd4 azure f0ffff beige f5f5dc bisque ffe4c4 black 000000 blanchedalmond ffebcd blue 0000ff blueviolet 8a2be2 brown a52a2a burlywood deb887 \
    cadetblue 5f9ea0 chartreuse 7fff00 chocolate d2691e coral ff7f50 cornflowerblue 6495ed cornsilk fff8dc crimson dc143c cyan 00ffff darkblue 00008b darkcyan 008b8b darkgoldenrod b8860b darkgray a9a9a9 \
    darkgreen 006400 darkkhaki bdb76b darkmagenta 8b008b darkolivegreen 556b2f darkorange ff8c00 darkorchid 9932cc darkred 8b0000 darksalmon e9967a darkseagreen 8fbc8f darkslateblue 483d8b \
    darkslategray 2f4f4f darkturquoise 00ced1 darkviolet 9400d3 deeppink ff1493 deepskyblue 00bfff dimgray 696969 dodgerblue 1e90ff firebrick b22222 floralwhite fffaf0 forestgreen 228b22 fuchsia ff00ff \
    gainsboro dcdcdc ghostwhite f8f8ff gold ffd700 goldenrod daa520 gray 808080 green 008000 greenyellow adff2f honeydew f0fff0 hotpink ff69b4 indianred cd5c5c indigo 4b0082 ivory fffff0 khaki f0e68c \
    lavender e6e6fa lavenderblush fff0f5 lawngreen 7cfc00 lemonchiffon fffacd lightblue add8e6 lightcoral f08080 lightcyan e0ffff lightgoldenrodyellow fafad2 lightgray d3d3d3 lightgreen 90ee90 \
    lightpink ffb6c1 lightsalmon ffa07a lightseagreen 20b2aa lightskyblue 87cefa lightslategray 778899 lightsteelblue b0c4de lightyellow ffffe0 lime 00ff00 limegreen 32cd32 linen faf0e6 magenta ff00ff \
    maroon 800000 mediumaquamarine 66cdaa mediumblue 0000cd mediumorchid ba55d3 mediumpurple 9370db mediumseagreen 3cb371 mediumslateblue 7b68ee mediumspringgreen 00fa9a mediumturquoise 48d1cc \
    mediumvioletred c71585 midnightblue 191970 mintcream f5fffa mistyrose ffe4e1 moccasin ffe4b5 navajowhite ffdead navy 000080 oldlace fdf5e6 olive 808000 olivedrab 6b8e23 orange ffa500 orangered ff4500 \
    orchid da70d6 palegoldenrod eee8aa palegreen 98fb98 paleturquoise afeeee palevioletred db7093 papayawhip ffefd5 peachpuff ffdab9 peru cd853f pink ffc0cb plum dda0dd powderblue b0e0e6 purple 800080 \
    rebeccapurple 663399 red ff0000 rosybrown bc8f8f royalblue 4169e1 saddlebrown 8b4513 salmon fa8072 sandybrown f4a460 seagreen 2e8b57 seashell fff5ee sienna a0522d silver c0c0c0 skyblue 87ceeb \
    slateblue 6a5acd slategray 708090 snow fffafa springgreen 00ff7f steelblue 4682b4 tan d2b48c teal 008080 thistle d8bfd8 tomato ff6347 turquoise 40e0d0 violet ee82ee wheat f5deb3 white ffffff \
    whitesmoke f5f5f5 yellow ffff00 yellowgreen 9acd32
    """.split(separator: " ").pairs)
}

private extension Array where Element == Substring {
    /// The first and second, the third and fourth, and so on.
    var pairs: [(String, Substring)] { stride(from: 0, to: count - 1, by: 2).map { (String(self[$0]), self[$0 + 1]) } }
}
