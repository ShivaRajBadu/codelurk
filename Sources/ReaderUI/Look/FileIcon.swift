import AppKit
import ReaderCore

/// Small coloured pictures that tell kinds of files and folders apart at a glance. All drawn here.
enum FileIcon {
    private enum Look { case letters(String, UInt32, dark: Bool), sign(String, UInt32), symbol(String, UInt32) }

    private static let blue: UInt32 = 0x3B8BD9, yellow: UInt32 = 0xE8BD36, orange: UInt32 = 0xE37933, green: UInt32 = 0x56B45D, red: UInt32 = 0xDB5A52, purple: UInt32 = 0x9067D6, teal: UInt32 = 0x35ADA5, grey: UInt32 = 0x8A929C, pink: UInt32 = 0xD4609B

    private static let kinds: [String: Look] = {
        var out: [String: Look] = [:]
        func add(_ names: String, _ look: Look) { for n in names.split(separator: " ") { out[String(n)] = look } }
        add("ts mts cts", .letters("TS", blue, dark: false)); add("js mjs cjs", .letters("JS", yellow, dark: true))
        add("tsx jsx", .symbol("atom", 0x4FB4DC)); add("vue", .letters("V", green, dark: false)); add("svelte", .letters("S", 0xE8532B, dark: false))
        add("css", .sign("#", blue)); add("scss sass less styl", .sign("#", pink)); add("html htm xhtml", .sign("<>", orange)); add("xml xsl plist xib storyboard", .sign("<>", teal))
        add("json jsonc json5 jsonl", .sign("{}", yellow)); add("yml yaml toml ini conf cfg properties", .symbol("slider.horizontal.3", purple)); add("env", .symbol("key.fill", yellow))
        add("md markdown mdx mdc", .letters("M↓", 0x4C8FD0, dark: false)); add("txt text rst adoc log", .symbol("text.alignleft", grey))
        add("py pyi ipynb", .letters("PY", 0x3F7CAC, dark: false)); add("rb erb", .letters("RB", 0xC2402F, dark: false)); add("go", .letters("GO", 0x25A4C4, dark: false)); add("rs", .letters("RS", 0xC0703C, dark: false))
        add("swift", .symbol("swift", 0xF0633A)); add("java", .letters("J", 0xD0672C, dark: false)); add("kt kts", .letters("K", purple, dark: false)); add("cs", .letters("C#", 0x5F9B3C, dark: false)); add("php", .letters("P", 0x6C78B8, dark: false))
        add("c", .letters("C", 0x4A86C5, dark: false)); add("h hpp hh", .letters("H", purple, dark: false)); add("cpp cc cxx", .letters("C+", 0x3E6FB0, dark: false)); add("m mm", .letters("M", 0x4A86C5, dark: false))
        add("dart", .letters("D", 0x2C9BC7, dark: false)); add("lua", .letters("L", 0x4058B8, dark: false)); add("ex exs", .letters("EX", 0x7B5CA0, dark: false)); add("zig", .letters("Z", 0xE8A13A, dark: true)); add("sol", .letters("S", grey, dark: false))
        add("sh bash zsh fish ps1 bat cmd", .symbol("terminal", green)); add("sql sqlite sqlite3 db prisma", .symbol("cylinder.split.1x2", pink)); add("graphql gql proto", .symbol("point.3.connected.trianglepath.dotted", pink))
        add("png jpg jpeg gif webp avif heic bmp tiff ico icns svg", .symbol("photo", teal)); add("mp4 mov webm mkv", .symbol("film", red)); add("mp3 wav ogg flac m4a", .symbol("waveform", red)); add("ttf otf woff woff2", .symbol("textformat", red))
        add("pdf", .symbol("doc.richtext", red)); add("csv tsv xlsx xls", .symbol("tablecells", green)); add("zip gz tar tgz rar 7z dmg", .symbol("archivebox", yellow)); add("lock", .symbol("lock.fill", grey))
        add("mmd mermaid", .symbol("flowchart", pink)); add("tf hcl", .letters("TF", purple, dark: false)); add("diff patch", .symbol("plusminus", green)); add("pem key crt", .symbol("key.fill", yellow))
        return out
    }()
    private static let names: [String: Look] = [
        "package.json": .symbol("shippingbox.fill", green), "package-lock.json": .symbol("shippingbox", green), "dockerfile": .symbol("cube.box.fill", blue), "docker-compose.yml": .symbol("cube.box.fill", blue),
        "makefile": .symbol("hammer.fill", orange), "readme.md": .symbol("info.circle", 0x4DA3F0), "license": .symbol("checkmark.seal", yellow), "license.md": .symbol("checkmark.seal", yellow), "tsconfig.json": .letters("TS", 0x2F6EA8, dark: false),
        ".gitignore": .symbol("arrow.triangle.branch", orange), ".gitattributes": .symbol("arrow.triangle.branch", orange), ".gitmodules": .symbol("arrow.triangle.branch", orange),
        "agents.md": .symbol("sparkles", orange), "claude.md": .symbol("sparkles", orange), "gemini.md": .symbol("sparkles", blue), ".cursorrules": .symbol("sparkles", grey),
    ]
    private static let folders: [String: UInt32] = {
        var out: [String: UInt32] = [:]
        for (names, color) in [("src source sources lib app", green), ("test tests __tests__ spec specs e2e", teal), ("docs doc documentation content", blue), ("public static www web", 0x3FA0E8), ("assets images img icons media fonts resources", yellow),
                               ("components views pages screens ui widgets layouts", 0xB9B436), ("scripts bin tools cmd", 0x8C9AA8), (".github .vscode .idea .claude .cursor config configs", 0x7B8794), ("api server routes services controllers", red),
                               ("styles css theme themes", purple), ("node_modules vendor target build dist out .next .build deriveddata venv .venv __pycache__", 0x7D8A6B), ("db database migrations models schema schemas", pink), ("utils helpers hooks shared common core", 0x6C9A3B)] {
            for n in names.split(separator: " ") { out[String(n)] = color }
        }
        return out
    }()

    private static var made: [String: NSImage] = [:]
    /// Only on the main thread.
    static func file(_ path: String) -> NSImage {
        let name = path.lastComponent.lowercased(), ending = (name as NSString).pathExtension
        let look = names[name] ?? kinds[ending] ?? (name.hasPrefix(".env") ? kinds["env"] : name.hasPrefix("dockerfile") ? names["dockerfile"] : name.contains("lock") ? kinds["lock"] : nil) ?? .symbol("doc.text", grey)
        return image(look)
    }
    /// The picture as a part of a line of text.
    static func inText(_ image: NSImage, size: CGFloat = 14, below: CGFloat = 3) -> NSAttributedString {
        let a = NSTextAttachment()
        a.image = image
        a.bounds = NSRect(x: 0, y: -below, width: size, height: size)
        return NSAttributedString(attachment: a)
    }
    static func folder(_ name: String, isOpen: Bool = false) -> NSImage {
        let color = folders[name.lowercased()] ?? 0x8593A3
        return keep("folder \(color) \(isOpen)") { r in
            let c = rgb(color), back = NSBezierPath()
            back.move(to: NSPoint(x: 1, y: 3.5)); back.appendArc(from: NSPoint(x: 1, y: 2.5), to: NSPoint(x: 2, y: 2.5), radius: 1)
            back.appendRoundedRect(NSRect(x: 1, y: 2.5, width: 14, height: 9.5), xRadius: 1.5, yRadius: 1.5)
            back.appendRoundedRect(NSRect(x: 1, y: 9, width: 6.5, height: 5), xRadius: 1.5, yRadius: 1.5)
            c.blended(withFraction: isOpen ? 0.25 : 0, of: .black)!.setFill(); back.fill()
            if isOpen {
                let front = NSBezierPath()
                front.move(to: NSPoint(x: 1.2, y: 2.5)); front.line(to: NSPoint(x: 13.2, y: 2.5)); front.line(to: NSPoint(x: 15.6, y: 9)); front.line(to: NSPoint(x: 3.8, y: 9)); front.close()
                front.lineJoinStyle = .round; c.setFill(); front.fill()
            }
        }
    }

    private static func rgb(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    private static func keep(_ key: String, _ draw: @escaping (NSRect) -> Void) -> NSImage {
        if let i = made[key] { return i }
        let i = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { draw($0); return true }
        made[key] = i
        return i
    }
    private static func image(_ look: Look) -> NSImage {
        func write(_ s: String, _ font: NSFont, _ color: NSColor, in r: NSRect) {
            let t = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .kern: -0.3]), size = t.size()
            t.draw(at: NSPoint(x: r.midX - size.width / 2 + 0.15, y: r.midY - size.height / 2))
        }
        switch look {
        case .letters(let s, let color, let dark):
            return keep("letters \(s) \(color)") { r in
                rgb(color).setFill()
                NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1.5), xRadius: 2.5, yRadius: 2.5).fill()
                write(s, .systemFont(ofSize: s.count > 1 ? 8 : 9.5, weight: .heavy), dark ? NSColor(white: 0.12, alpha: 1) : .white, in: r)
            }
        case .sign(let s, let color): return keep("sign \(s) \(color)") { write(s, .monospacedSystemFont(ofSize: s.count > 1 ? 10.5 : 14, weight: .bold), rgb(color), in: $0) }
        case .symbol(let name, let color):
            return keep("symbol \(name) \(color)") { r in
                guard let i = (NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil))?
                    .withSymbolConfiguration(.init(pointSize: 11.5, weight: .medium).applying(.init(paletteColors: [rgb(color)]))) else { return }
                let k = min(1, 15 / max(i.size.width, i.size.height)), size = NSSize(width: i.size.width * k, height: i.size.height * k)
                i.draw(in: NSRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height))
            }
        }
    }
}
