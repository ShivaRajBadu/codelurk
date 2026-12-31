import AppKit
import Network
import ReaderCore
@testable import ReaderUI

private var page: FormattedView { code.preview as! FormattedView }
private func cells() -> [(at: Int, cell: PictureCell)] {
    var out: [(Int, PictureCell)] = []
    let all = page.page.text
    all.enumerateAttribute(.attachment, in: NSRange(location: 0, length: all.length)) { v, r, _ in if let c = (v as? NSTextAttachment)?.attachmentCell as? PictureCell { out.append((r.location, c)) } }
    return out
}
private func waitForDiagrams(_ name: String?) { wait(name, timeout: 40) { !reader.isLoading && (code.preview as? FormattedView)?.page.waiting.isEmpty == true } }
private func scrollPage(to y: CGFloat) {
    let clip = page.textView!.enclosingScrollView!.contentView
    clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: y), size: clip.bounds.size)).origin)
}
/// Where some words are on screen, measured from the top of the page view.
private func height(of words: String) -> CGFloat {
    let v = page.textView!, at = (v.string as NSString).range(of: words).location, g = v.layoutManager!.glyphIndexForCharacter(at: at)
    return v.layoutManager!.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + v.textContainerOrigin.y - v.visibleRect.minY
}
private func key(_ characters: String, to v: NSView) {
    v.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0)!)
}
private func megabytes() -> Double {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return Double(info.phys_footprint) / 1_048_576
}
/// Mermaid diagrams, in Markdown and in files of their own.
func checkDiagrams() {
    let flow = "flowchart LR\n  A[Open folder] --> B{Changed?}\n  B -- yes --> C[Show diff]\n  B -- no --> D[Show file]"
    func fenced(_ s: String) -> String { "```mermaid\n\(s)\n```\n" }
    let wide = "flowchart LR\n" + (0..<30).map { "  n\($0)[Step number \($0)] --> n\($0 + 1)[Step number \($0 + 1)]\n" }.joined()
    let filler = (1...60).map { "Paragraph number \($0) to scroll past.\n\n" }.joined()
    write("flow.md", "# Flow\n\n\(fenced(flow))\nAfter it.\n\n\(fenced("flowchart LR\n  A[ -->"))\nBetween.\n\n\(fenced(wide))\nLast.\n")
    write("many.md", (0..<205).map { "Before \($0)\n\n" + fenced("flowchart TD\n a\($0)[Number \($0)] --> b --> c") + "\n" }.joined() + "The end\n")
    write("edit.md", "Top\n\n" + fenced("flowchart TD\n a --> b") + "\n" + filler + fenced("flowchart TD\n x[Old] --> y") + "\nUnder the diagram.\n\n" + filler)
    write("one.mmd", flow + "\n"); write("bad.mermaid", "flowchart LR\n  A[ -->\n"); write("empty.mmd", "")
    write("slow.md", "Quick text\n\n" + fenced("venn-beta\n" + (0..<300).map { "  set S\($0)\n" }.joined()))
    write("long.md", fenced("flowchart LR\n" + String(repeating: "  a --> b\n", count: 6000)))
    write("plain.md", "# Nothing drawn\n")
    // Everything in a diagram that could lead out of it.
    let trap = try! NWListener(using: .tcp)
    var hits = 0, port: UInt16 = 0
    trap.newConnectionHandler = { hits += 1; $0.cancel() }
    trap.stateUpdateHandler = { if case .ready = $0 { port = trap.port!.rawValue } }
    trap.start(queue: .main)
    wait(nil) { port != 0 }
    let web = "http://127.0.0.1:\(port)/x"
    write("evil.md", """
    \(fenced("flowchart TD\n  A[\"<img src='\(web)'> picture\"] --> B[\"<script>fetch('\(web)')</script>text\"]\n  B --> C[C]\n  click A \"\(web)\" _blank\n  click B \"file:///etc/passwd\"\n  click C \"javascript:fetch('\(web)')\""))
    \(fenced("%%{init: {\"securityLevel\": \"loose\", \"themeCSS\": \"@import url(\(web)); .node rect { fill: url(\(web)) }\"}}%%\nflowchart TD\n  A@{ img: \"\(web)\", label: \"x\", h: 60 }"))
    \(fenced("sequenceDiagram\n  participant A\n  link A: Out @ \(web)\n  link A: Up @ ../../../etc/hosts\n  A->>A: hi"))
    \(fenced("---\nconfig:\n  fontFamily: \"x; src: url(\(web))\"\n---\nflowchart TD\n  a --> b"))
    <img src="\(web)" alt="tag"> <picture><source srcset="\(web)"><img src='\(web)'></picture>
    <iframe src="\(web)"></iframe><video src="\(web)" poster="\(web)"></video><link rel="stylesheet" href="\(web)">
    <style>@import url(\(web))</style><script>fetch("\(web)")</script><body background="\(web)">

    ![web](\(web)) ![svg](out.svg)

    <img src="out.svg"> <img src="../../../../etc/hosts"> <img src="file:///etc/hosts"> <img src=".env"> <img src="data:image/png;base64,AAAA">
    """)
    write("out.svg", "<svg xmlns='http://www.w3.org/2000/svg' xmlns:xlink='http://www.w3.org/1999/xlink' width='40' height='20'><style>@import url(\(web));</style><image href='\(web)' xlink:href='\(web)' width='9' height='9'/><use href='\(web)#a'/><rect width='40' height='20' fill='url(\(web)#p)'/></svg>")
    write(".env", "SECRET=1")
    Mermaid.timeLimit = 2 // Set before the script is loaded.
    openTestFolder()
    var opened: [URL] = []; reader.openExternally = { opened.append($0) }

    // On a page
    openAndWait("plain.md"); check(!Mermaid.isLoaded, "nothing is loaded for a page without diagrams")
    let before = megabytes()
    openAndWait("flow.md")
    check(page.textView!.string.contains("After it."), "the page doesn’t wait for its diagrams")
    let time = Date(); waitForDiagrams("diagrams are drawn"); print(String(format: "      three diagrams: %.0f ms, %.0f MB more", Date().timeIntervalSince(time) * 1000, megabytes() - before))
    var all = cells()
    check(all.count == 2 && all.allSatisfy { $0.cell.picture != nil }, "good diagrams show as pictures")
    check(all[0].cell.accessibilityLabel()?.contains("Open folder") == true, "VoiceOver reads the words of a diagram: \(all[0].cell.accessibilityLabel() ?? "")")
    let broken = page.textView!.string
    check(broken.contains("A[ -->\n") && broken.contains("line 2"), "a broken diagram shows its source and Mermaid’s message")
    check(broken.contains("Between.\n\u{FFFC}\n") && cells()[1].at == (broken as NSString).range(of: "Between.").location + 9, "a diagram behind a broken one is in its place")
    window.layoutIfNeeded()
    func size(_ c: (at: Int, cell: PictureCell)) -> NSSize { page.page.layout.boundingRect(forGlyphRange: NSRange(location: page.page.layout.glyphIndexForCharacter(at: c.at), length: 1), in: page.page.container).size }
    check(abs(size(all[0]).width - all[0].cell.picture!.size.width) < 2, "a small diagram isn’t enlarged")
    check(all[1].cell.picture!.size.width > page.page.width && size(all[1]).width <= page.page.width, "a wide diagram fits the page")
    shot("d1-page"); shot("d1-page-dark", dark: true)
    /// The colour inside the first box, on the left of the picture.
    func box(_ mode: NSAppearance.Name) -> NSColor {
        window.appearance = NSAppearance(named: mode)
        let v = page.textView!, image = draw(page).image, g = v.layoutManager!.glyphIndexForCharacter(at: all[0].at), line = v.layoutManager!.lineFragmentRect(forGlyphAt: g, effectiveRange: nil), sharp = CGFloat(image.pixelsWide) / page.bounds.width
        return image.colorAt(x: Int((v.textContainerOrigin.x + 25) * sharp), y: Int((line.minY + size(all[0]).height / 2 + v.textContainerOrigin.y) * sharp))!
    }
    let day = box(.aqua), night = box(.darkAqua)
    check(day.redComponent > 0.85 && day.blueComponent > 0.95 && night.redComponent < 0.3 && night.blueComponent > night.redComponent + 0.1, "dark mode changes the colours of a diagram at once")
    window.appearance = NSAppearance(named: .aqua)

    // Opened from the page
    page.textView(page.textView!, clickedOn: all[1].cell, in: .zero, at: all[1].at)
    window.layoutIfNeeded()
    check(page.zoom != nil && page.zoom!.magnification == 1 && window.firstResponder === page.zoom, "a click opens a diagram, and a very wide one at a size that can be read")
    shot("d2-open"); shot("d2-open-dark", dark: true)
    key("0", to: page.zoom!); let fitted = page.zoom!.magnification; check(fitted < 0.5, "0 fits it into the window")
    key("+", to: page.zoom!); check(page.zoom!.magnification > fitted, "+ makes it bigger")
    shot("d3-bigger")
    key("0", to: page.zoom!); check(abs(page.zoom!.magnification - fitted) < 0.001, "0 fits it again")
    page.zoom!.cancelOperation(nil); check(page.zoom == nil && window.firstResponder === page.textView && !page.textView!.isHidden, "Escape goes back to the page")
    key("\r", to: page.textView!); check(page.zoom != nil, "Return opens the first diagram on screen"); page.closePicture()

    // Edits while reading
    openAndWait("edit.md"); waitForDiagrams(nil)
    scrollPage(to: page.textView!.string.isEmpty ? 0 : height(of: "Under the diagram.") + page.textView!.visibleRect.minY - 200)
    let was = height(of: "Under the diagram.")
    reader.previewChoice["edit.md"] = true
    let edited = try! String(contentsOfFile: dir + "/edit.md", encoding: .utf8)
    write("edit.md", edited.replacingOccurrences(of: "a --> b", with: "a --> b --> c --> d --> e"))
    wait(nil) { reader.changes["edit.md"] != nil && !reader.isLoading }; waitForDiagrams(nil); spin(0.3)
    check(code.isPreviewing && abs(height(of: "Under the diagram.") - was) < 2, "a diagram that grows above doesn’t move what is read: \(was) \(height(of: "Under the diagram."))")
    all = cells(); page.openPicture(at: all[1].at); let old = all[1].cell.picture!
    write("edit.md", edited.replacingOccurrences(of: "x[Old] --> y", with: "x[New] --> y --> z"))
    wait("an open diagram follows its file") { cells().count == 2 && cells()[1].cell.picture.map { $0 !== old && $0.accessibilityDescription!.contains("New") } == true && page.zoom != nil }
    write("edit.md", edited.replacingOccurrences(of: "x[Old] --> y", with: "x[Old --> y"))
    wait("an open diagram that breaks goes back to the page") { !reader.isLoading && page.page.waiting.isEmpty && page.zoom == nil && page.textView!.string.contains("x[Old --> y") && !page.textView!.isHidden }

    // Many, slow and long ones
    openAndWait("many.md")
    let start = Date(); var longest = 0.0
    while !page.page.waiting.isEmpty, Date().timeIntervalSince(start) < 40 { let t = Date(); spin(0.001); longest = max(longest, Date().timeIntervalSince(t)) }
    print(String(format: "      200 diagrams: %.0f ms, main thread busy for at most %.0f ms", Date().timeIntervalSince(start) * 1000, longest * 1000))
    check(cells().filter { $0.cell.picture != nil }.count == 200 && page.textView!.string.contains("first 200 diagrams"), "only so many diagrams are drawn, and the page says so")
    openAndWait("long.md"); waitForDiagrams(nil); check(page.textView!.string.contains("too long to draw"), "a diagram that is too long says so")
    openAndWait("slow.md"); let ticks = Date(); check(page.textView!.string.contains("Quick text"), "text is there while a slow diagram is drawn")
    openAndWait("plain.md"); openAndWait("slow.md")
    waitForDiagrams("a diagram that takes too long is stopped"); check(page.textView!.string.contains("takes too long") && Date().timeIntervalSince(ticks) < 8, "it says so")

    // Nothing gets out
    openAndWait("evil.md"); waitForDiagrams(nil)
    draw(); shot("d5-evil"); page.openPicture(at: cells()[0].at); draw(); page.closePicture()
    spin(1); check(hits == 0 && opened.isEmpty, "diagrams and tags contact nothing (\(hits))")
    let evil = page.textView!.string
    check(!evil.contains("fetch(\"") && !evil.contains("@import") && !evil.contains("SECRET") && !evil.contains("localhost"), "scripts, styles and secrets don’t show up")
    trap.cancel()

    // Files of their own
    openAndWait("one.mmd")
    let mine = code.preview as! DiagramPreview
    wait("a diagram file opens as a picture") { mine.picture != nil }
    window.layoutIfNeeded(); shot("d4-file"); shot("d4-file-dark", dark: true)
    check(code.selectedLines()?.first == 1 && code.selectedLines()?.last == 4, "a comment is about the whole diagram")
    key("+", to: mine.picture!); let zoomed = mine.picture!.magnification
    reader.previewChoice["one.mmd"] = true
    write("one.mmd", flow.replacingOccurrences(of: "Show file", with: "Show text") + "\n")
    wait("a diagram file follows edits") { !reader.isLoading && (code.preview as? DiagramPreview)?.content?.source.contains("Show text") == true }
    spin(0.3); check(code.preview === mine && abs(mine.picture!.magnification - zoomed) < 0.001, "and stays zoomed")
    openAndWait("bad.mermaid"); wait("a broken diagram file shows its source and the message") { (code.preview as? DiagramPreview)?.textView?.string.contains("Unclosed") == true }
    shot("d6-broken-file")
    openAndWait("empty.mmd"); check(code.preview == nil, "an empty diagram file opens as source")

    // Letting go
    Mermaid.idleTime = 0.5
    openAndWait("flow.md"); _ = DispatchQueue.global().sync { Mermaid.draw("flowchart TD\n last --> one") }
    print(String(format: "      with the script loaded: %.0f MB more", megabytes() - before))
    wait("the script is let go when nothing needs it") { !Mermaid.isLoaded }
    spin(0.5); print(String(format: "      after it was let go: %.0f MB more", megabytes() - before))
    Mermaid.idleTime = 30
    closeProject()
}
