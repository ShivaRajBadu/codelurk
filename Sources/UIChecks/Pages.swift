import AppKit
import Network
import PDFKit
import ReaderCore
@testable import ReaderUI

/// HTML, SVG, PDF, tables and pictures, and that none of them reach the network.
func checkPreviews() {
    // Servers on this Mac that count connections, to prove that previews make none. Each route has its own, so a leak names itself.
    var hits: [String: Int] = [:], servers: [NWListener] = []
    func trap(_ name: String) -> UInt16 {
        var port: UInt16 = 0
        let s = try! NWListener(using: .tcp)
        s.newConnectionHandler = { c in hits[name, default: 0] += 1; c.cancel() }
        s.stateUpdateHandler = { if case .ready = $0 { port = s.port!.rawValue } }
        s.start(queue: .main)
        servers.append(s)
        while port == 0 { spin(0.01) }
        return port
    }
    func at(_ name: String) -> String { "http://127.0.0.1:\(trap(name))/x" }
    let probe = NWConnection(host: "127.0.0.1", port: .init(rawValue: trap("probe"))!, using: .tcp); probe.start(queue: .main)
    wait("test server counts connections") { hits["probe"] != nil }
    probe.cancel(); hits = [:]
    WebPreview.nowhere = .init(rawValue: trap("proxy"))!

    let outside = dir + "-outside.js"
    try! "window.escaped = 1".write(toFile: outside, atomically: true, encoding: .utf8)
    write("site/style.css", "h1 { color: rgb(1, 2, 3) }")
    write("site/app.js", "document.getElementById('js').textContent = 'script ran'")
    write("site/dot.svg", "<svg xmlns='http://www.w3.org/2000/svg' width='40' height='20'><rect width='40' height='20' fill='red'/></svg>")
    write("site/.env", "SECRET=1")
    write("site/next.html", "<p>next</p>")
    write("site/a b#c.html", "<p id=x>odd name</p>")
    try! fm.createSymbolicLink(atPath: dir + "/site/link.js", withDestinationPath: outside)
    write("site/index.html", """
<!doctype html><meta charset=utf-8><link rel=stylesheet href=style.css><link rel=stylesheet href="\(at("x"))">
<h1>Hello é</h1><p id=js>no script</p><img id=dot src=dot.svg><img src="\(at("x"))"><a id=next href=next.html>next</a> <a id=web href="\(at("click"))">web</a> <a id=here href="#spot" onclick="log.here = 1">here</a>
<iframe src="\(at("frame"))"></iframe><script src=app.js></script><script src=link.js></script><script src="\(at("x"))"></script>
<form id=f action="\(at("form"))" method=post><input name=a></form>
<script>
window.log = {}
fetch('\(at("fetch"))').then(() => log.net = 'reached', () => log.net = 'blocked')
fetch('.env').then(r => r.text()).then(t => log.env = t, () => log.env = 'blocked')
fetch('../../../../../../etc/hosts').then(r => r.text()).then(t => log.up = t, () => log.up = 'blocked')
fetch('file:///etc/hosts').then(r => r.text()).then(t => log.file = t, () => log.file = 'blocked')
try { new WebSocket('\(at("websocket").replacingOccurrences(of: "http", with: "ws"))') } catch (e) {}
try { navigator.sendBeacon('\(at("beacon"))', 'x') } catch (e) {}
try { new EventSource('\(at("events"))') } catch (e) {}
log.rtc = typeof RTCPeerConnection
document.getElementById('web').click()
document.getElementById('web').dispatchEvent(new MouseEvent('click', {bubbles: true}))
const loose = document.createElement('a'); loose.href = '\(at("loose link"))'; loose.click()
document.getElementById('here').click()
document.getElementById('f').submit()
setTimeout(() => { location.href = '\(at("redirect"))' }, 50)
window.open('\(at("popup"))')
</script>
""")
    write("data.csv", "name,qty,note\nPen,10,\"red, blue\"\nInk,9,\"say \"\"hi\"\"\"\nCap,,\"two\nlines\"\n")
    write("nan.csv", "n,v\na,3\nb,NaN\nc,1\nd,nan\ne,-inf\nf,2\ng,x\n")
    write("data.tsv", "a\tb\n1,5\t2\n")
    write("icon.svg", "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 10 10'><script>fetch('\(at("svg"))')</script><image href='\(at("svg"))'/><circle cx='5' cy='5' r='4' fill='green'/></svg>")
    write("empty.html", ""); write("empty.csv", ""); write("fake.pdf", "not a pdf"); write("broken.svg", "<svg")
    write("doc.md", "# Doc\n\n![dot](site/dot.svg)\n\n![out](../../x.png)\n\n![remote](\(at("md")))\n")
    let sheet = NSMutableData(); var box = CGRect(x: 0, y: 0, width: 300, height: 200)
    let pen = CGContext(consumer: CGDataConsumer(data: sheet)!, mediaBox: &box, nil)!
    for _ in 0..<3 { pen.beginPDFPage(nil); pen.fill([CGRect(x: 20, y: 20, width: 50, height: 50)]); pen.endPDFPage() }; pen.closePDF()
    sheet.write(toFile: dir + "/paper.pdf", atomically: true)
    var wide = "id,value\n"; for i in 0..<60_000 { wide += "\(i),item \(i % 977)\n" }; write("wide.csv", wide)
    openTestFolder()
    var opened: [URL] = []; reader.openExternally = { opened.append($0) }

    // HTML
    var web: WebPreview? { code.preview as? WebPreview }
    func js(_ s: String) -> String {
        var out: String?
        web?.webView?.evaluateJavaScript("String(" + s + ")") { v, e in out = (v as? String) ?? "error: \(e?.localizedDescription ?? "")" }
        wait(nil, timeout: 3) { out != nil }
        return out ?? "nothing"
    }
    openAndWait("site/index.html")
    check(web == nil && !reader.formatButton.isHidden && reader.formatButton.title == "Show Preview", "HTML opens as source, with a preview button")
    reader.togglePreview()
    let pageTime = wait("HTML preview loads") { web?.webView?.isLoading == false && web?.webView?.url != nil && js("document.getElementById('js')?.textContent") == "script ran" }
    print(String(format: "      HTML preview: %.0f ms", pageTime))
    check(js("getComputedStyle(document.querySelector('h1')).color") == "rgb(1, 2, 3)", "style sheet from the folder is used")
    check(js("document.getElementById('dot').naturalWidth") == "40", "picture from the folder is shown")
    check(js("document.querySelector('h1').textContent") == "Hello é", "accents are right")
    wait("page finished trying the network") { js("log.net && log.env && log.up && log.file") != "undefined" }
    spin(1.5)
    check(js("log.net") == "blocked", "page can't fetch from the network")
    check(js("log.env") == "blocked", "page can't read .env")
    check(js("log.up") == "blocked", "page can't read above the folder: \(js("log.up").prefix(40))")
    check(js("log.file") == "blocked", "page can't read other files on the Mac")
    check(js("window.escaped") == "undefined", "page can't follow a link file out of the folder")
    check(js("log.rtc") == "undefined", "peer connections are off")
    check(hits.isEmpty, "nothing reached the network \(hits)")
    check(js("log.here") == "1", "links within the page still work for scripts")
    check(opened.isEmpty && reader.current == "site/index.html", "a script can't open the browser or another file")
    check(js("document.querySelector('h1').textContent") == "Hello é", "page stays in place")
    shot("16-html")
    write("site/style.css", "h1 { color: rgb(9, 8, 7) }")
    wait("editing the style sheet updates the page") { js("getComputedStyle(document.querySelector('h1')).color") == "rgb(9, 8, 7)" }
    func realClick(_ id: String) {
        let p = js("(() => { const r = document.getElementById('\(id)').getBoundingClientRect(); return (r.x + r.width / 2) + ' ' + (r.y + r.height / 2) })()").split(separator: " ").compactMap { Double($0) }
        guard p.count == 2, let v = web?.webView else { return }
        let spot = v.convert(NSPoint(x: p[0], y: v.isFlipped ? p[1] : v.bounds.height - p[1]), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let e = NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
            if type == .leftMouseDown { v.mouseDown(with: e) } else { v.mouseUp(with: e) }
            spin(0.05)
        }
    }
    write("site/index.html", "<p style='margin-top:40px'><a id=web href='https://example.invalid/page'>web link</a></p><p><a id=next href=next.html>next</a></p>")
    wait("editing the page updates the preview") { js("document.querySelector('h1') === null && document.getElementById('web') !== null") == "true" }
    realClick("web"); wait("a real click on a web link opens the browser") { opened.map(\.absoluteString) == ["https://example.invalid/page"] }
    spin(0.5); check(hits.keys.allSatisfy { $0 == "proxy" }, "early connection for a clicked link ends at the missing proxy \(hits)"); hits = [:]
    realClick("next"); wait("a real click on a file link opens that file here") { reader.current == "site/next.html" }
    openAndWait("site/index.html"); if !code.isPreviewing { reader.togglePreview(); wait(nil) { !reader.isLoading } }
    reader.togglePreview(); wait("back to HTML source") { !reader.isLoading && code.preview == nil && text.string.contains("web link") }
    openAndWait("site/a b#c.html"); reader.togglePreview()
    wait("file name with spaces and # previews") { js("document.getElementById('x')?.textContent") == "odd name" }
    openAndWait("empty.html"); reader.togglePreview(); wait(nil) { !reader.isLoading }; check(true, "empty HTML does not crash")

    // SVG
    openAndWait("icon.svg")
    wait("SVG opens as a picture") { js("document.images[0]?.naturalWidth > 0") == "true" }
    shot("17-svg")
    openAndWait("broken.svg"); spin(0.3); check(web != nil, "broken SVG does not crash")
    check(hits.isEmpty, "SVG contacts nothing \(hits)")

    // PDF
    openAndWait("paper.pdf")
    check((code.preview as? PDFPreview)?.document?.pageCount == 3 && reader.formatButton.isHidden, "PDF opens with its pages")
    let pdf = code.preview as! PDFPreview
    spin(0.3)
    check(pdf.currentPage.map { pdf.document!.index(for: $0) } == 0 && pdf.convert(pdf.document!.page(at: 0)!.bounds(for: pdf.displayBox), from: pdf.document!.page(at: 0)!).maxY <= pdf.bounds.maxY + 1, "PDF starts at the top of page one")
    // PDF pages are drawn by the graphics chip, so they are only visible in a capture of the real window.
    if let shots {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let image = unsafeBitCast(f, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue() {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: shots + "/18-pdf.png"))
        }
    }
    openAndWait("fake.pdf"); check(code.preview == nil && text.string == "not a pdf", "a file that only claims to be a PDF opens as text")

    // Tables
    openAndWait("data.csv")
    let grid = code.preview as! TablePreview
    check(grid.table.tableColumns.map(\.title) == ["name", "qty", "note"] && grid.table.numberOfRows == 3, "CSV opens as a table")
    check(grid.cell(0, 2) == "red, blue" && grid.cell(1, 2) == "say \"hi\"" && grid.cell(2, 2) == "two\nlines", "quoted cells are read correctly")
    check(grid.note.stringValue == "3 rows, 3 columns", "table size shown: \(grid.note.stringValue)")
    grid.table.sortDescriptors = [NSSortDescriptor(key: "1", ascending: true)]
    check((0..<3).map { grid.cell($0, 0) } == ["Ink", "Pen", "Cap"], "numbers sort as numbers")
    grid.board = NSPasteboard(name: .init("codelurk-tests-\(getpid())"))
    grid.table.selectRowIndexes([0], byExtendingSelection: false); grid.copyRows()
    check(grid.board.string(forType: .string) == "Ink\t9\tsay \"hi\"", "rows can be copied"); grid.board.releaseGlobally()
    shot("19-table"); shot("19-table-dark", dark: true)
    openAndWait("nan.csv")
    let odd = code.preview as! TablePreview
    func sorted(_ up: Bool) -> String { odd.table.sortDescriptors = [NSSortDescriptor(key: "1", ascending: up)]; return (0..<7).map { odd.cell($0, 0) }.joined() }
    check(["ecfabdg", "ecfadbg"].contains(sorted(true)) && ["gbdafce", "gdbafce"].contains(sorted(false)), "NaN sorts with the words, behind all numbers: \(sorted(true)) \(sorted(false))")
    openAndWait("data.tsv"); check((code.preview as? TablePreview)?.cell(0, 0) == "1,5", "TSV uses tabs")
    openAndWait("empty.csv"); check(true, "empty CSV does not crash")
    let wideStart = Date(); openAndWait("wide.csv")
    let wideTime = Date().timeIntervalSince(wideStart) * 1000
    print(String(format: "      60,000-row CSV: %.0f ms", wideTime))
    check((code.preview as? TablePreview)?.table.numberOfRows == 60_000, "large CSV opens whole")
    write("data.csv", "name,qty\nNew,1\n"); wait(nil) { reader.changes["data.csv"] != nil }
    openAndWait("data.csv"); check(code.preview == nil && code.document.added > 0, "changed CSV opens as source, to show the changes")

    // Pictures in Markdown
    openAndWait("doc.md")
    var pictures = 0
    code.preview!.textView!.textStorage!.enumerateAttribute(.attachment, in: NSRange(location: 0, length: code.preview!.textView!.textStorage!.length)) { v, _, _ in if v is NSTextAttachment { pictures += 1 } }
    check(pictures == 1 && code.preview!.textView!.string.contains("remote"), "Markdown shows pictures from the folder and only names the others")
    shot("20-markdown-picture")
    spin(0.5); check(hits.isEmpty, "no preview made a connection \(hits)")
    openAndWait("site/app.js"); check(code.preview == nil && !code.isPreviewing, "preview is removed for plain code")
    servers.forEach { $0.cancel() }
    reader.workspace!.stop(wait: true)
    try? fm.removeItem(atPath: outside); try? fm.removeItem(atPath: dir)
}
