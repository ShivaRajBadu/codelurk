import AppKit
import JavaScriptCore

/// Draws Mermaid diagrams. Mermaid is a script. It runs in the script engine of macOS, which has no network, no files and no page.
enum Mermaid {
    /// The picture, or what is wrong with the text.
    enum Outcome { case picture(NSImage), problem(String) }
    static let maxLength = 50_000

    /// One diagram at a time, and never on the main thread.
    private static let queue = DispatchQueue(label: "Mermaid", qos: .userInitiated)
    /// Loaded for the first diagram, and let go of when none was needed for a while, since it takes about 50 MB.
    private static var script: JSContext?
    private static var uses = 0
    /// Seconds without use until the script goes. Shorter in tests.
    static var idleTime = 30.0
    /// Seconds until a diagram is given up. Shorter in tests.
    static var timeLimit = 5.0
    static var isLoaded: Bool { queue.sync { script != nil } }

    /// Pictures already drawn, up to a total length of their sources, so an edit to one part of a page doesn't draw the others again.
    private final class Kept { let outcome: Outcome; init(_ o: Outcome) { outcome = o } }
    private static let kept: NSCache<NSString, Kept> = { let c = NSCache<NSString, Kept>(); c.countLimit = 400; c.totalCostLimit = 400_000; return c }()
    /// What came of a diagram, or nil if it wasn't drawn yet.
    static func known(_ source: String) -> Outcome? { kept.object(forKey: source as NSString)?.outcome }

    /// Waits for the picture, so not for the main thread.
    static func draw(_ source: String) -> Outcome {
        if let known = known(source) { return known }
        guard source.utf16.count <= maxLength else { return .problem("This diagram is too long to draw: \(source.utf16.count.formatted()) characters, and \(maxLength.formatted()) is the most.") }
        return queue.sync {
            if let known = known(source) { return known }
            let result = autoreleasepool { run(source) }
            kept.setObject(Kept(result), forKey: source as NSString, cost: source.utf16.count)
            uses += 1
            let use = uses
            queue.asyncAfter(deadline: .now() + idleTime) { if use == uses { script = nil } }
            return result
        }
    }

    private static func run(_ source: String) -> Outcome {
        guard let js = script ?? load() else { return .problem("Diagrams can’t be drawn, because a part of the app is missing.") }
        script = js
        var outcome: Outcome?
        let done: @convention(block) (JSValue, JSValue) -> Void = { light, dark in
            outcome = light.isString ? picture(source, light.toString(), dark.toString()) : .problem(dark.toString())
        }
        js.objectForKeyedSubscript("draw").call(withArguments: [source, done])
        // Stopped halfway, so what it kept in memory can't be trusted.
        if outcome == nil { script = nil }
        return outcome ?? .problem("This diagram takes too long to draw.")
    }

    private static func load() -> JSContext? {
        guard let url = Resource.url("mermaid.js.lzma"), let packed = NSData(contentsOf: url), let text = try? packed.decompressed(using: .lzma), let js = JSContext(virtualMachine: JSVirtualMachine()) else { return nil }
        // Stops a diagram that takes too long. The function isn't in the public headers, so do without it if it ever goes away.
        typealias SetLimit = @convention(c) (JSContextGroupRef, Double, UnsafeRawPointer?, UnsafeRawPointer?) -> Void
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit") { unsafeBitCast(f, to: SetLimit.self)(JSContextGetGroup(js.jsGlobalContextRef), timeLimit, nil, nil) }
        js.evaluateScript(String(decoding: text as Data, as: UTF8.self))
        // Every diagram is drawn for light and for dark at once, so switching between them is instant.
        js.evaluateScript("""
        mermaid.initialize({ startOnLoad: false, output: { cssVariables: false } })
        // Labels that cover a line need the colour of the page, and Mermaid's own dark theme has white weekends.
        const light = { theme: 'default' }, dark = { theme: 'dark', themeVariables: { background: '#1B1D21', excludeBkgColor: '#33363D' } }
        function draw(text, done) {
            Promise.all([light, dark].map(config => mermaid.render('d', text, { config })))
                // Colours that darken each other can't be seen on dark paper.
                .then(r => done(r[0].svg, r[1].svg.replaceAll('mix-blend-mode:multiply', 'mix-blend-mode:screen')), e => done(null, String(e?.message ?? e)))
        }
        """)
        return js
    }

    private static func picture(_ source: String, _ lightSVG: String, _ darkSVG: String) -> Outcome {
        // An author who picks a theme gets it in both modes, on paper that suits it.
        let theme = source.range(of: #"\btheme["']?\s*:\s*["']?[\w-]+"#, options: .regularExpression).map { source[$0] }
        let paper: NSAppearance.Name? = theme == nil && lightSVG != darkSVG ? nil : theme?.hasSuffix("dark") == true ? .darkAqua : .aqua
        guard let light = Drawing(svg: paper == .darkAqua ? darkSVG : lightSVG), let dark = Drawing(svg: paper == .aqua ? lightSVG : darkSVG) else { return .problem("This diagram can’t be shown.") }
        let image = NSImage(size: light.size, flipped: true) { rect in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let mode = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua])
            if let paper, paper != mode { NSAppearance(named: paper)?.performAsCurrentDrawingAppearance { Theme.background.setFill(); NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill() } }
            (mode == .darkAqua ? dark : light).draw(in: rect, c)
            return true
        }
        image.cacheMode = .never // Shapes and words are drawn anew at every size, so they stay sharp.
        image.accessibilityDescription = "Diagram: " + (light.spoken.count > 2000 ? light.spoken.prefix(2000) + "…" : light.spoken)
        return .picture(image)
    }
}

/// Files that come with the app.
enum Resource {
    static func url(_ name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: nil) { return url }
        #if DEBUG
        // A test build has no app around it. A real one must never take files from the folder it was started in, which may be anyone's.
        return URL(fileURLWithPath: "Resources/" + name)
        #else
        return nil
        #endif
    }
}
