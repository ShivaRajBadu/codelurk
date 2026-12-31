import AppKit
import Network
import PDFKit
import ReaderCore
import UniformTypeIdentifiers
import WebKit

/// Another way to show a file, besides its source.
enum Preview {
    case text(NSAttributedString), web(String), svg(String), pdf(Data), table(CSVTable)

    enum Kind { case markdown, html, svg, pdf, table }
    static func kind(_ name: String) -> Kind? {
        switch (name as NSString).pathExtension.lowercased() {
        case "md", "markdown", "mdx": return .markdown
        case "html", "htm", "xhtml": return .html
        case "svg": return .svg
        case "pdf": return .pdf
        case "csv", "tsv": return .table
        default: return nil
        }
    }

    /// Follows a relative link from one file to another. Returns nil if it leads out of the folder.
    static func resolve(_ link: String, from rel: String) -> String? {
        var parts: [Substring] = []
        for p in ((link.hasPrefix("/") ? "" : (rel as NSString).deletingLastPathComponent + "/") + link).split(separator: "/") where p != "." {
            if p != ".." { parts.append(p) } else if parts.popLast() == nil { return nil }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    /// Reads a file for a preview, refusing anything outside the folder (also through links) and files that hold secrets.
    static func read(_ rel: String, root: String) -> Data? {
        guard !Workspace.isSecret(rel), let real = realpath(root + "/" + rel, nil) else { return nil }
        let path = String(cString: real)
        free(real)
        var st = stat()
        guard path.hasPrefix(root + "/"), !Workspace.isSecret(path), stat(path, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size <= 50_000_000 else { return nil }
        return FileManager.default.contents(atPath: path)
    }
}

// MARK: HTML and SVG

/// Shows a page from the opened folder. Scripts run (on macOS 14 and later), but can't reach the network,
/// so opening a file can't send anything anywhere.
final class WebPreview: NSView, WKNavigationDelegate, WKURLSchemeHandler {
    private final class Web: WKWebView {
        var lastClick = Date.distantPast
        override func mouseDown(with e: NSEvent) { lastClick = Date(); super.mouseDown(with: e) }
    }
    static let scheme = "codelurk-preview"
    /// Nothing listens here. Replaced in tests, to see what would have been sent.
    static var nowhere: NWEndpoint.Port = 1
    let root: String
    private(set) var path = ""
    private var isSVG = false
    private var web: Web?
    var webView: WKWebView? { web }
    var onLink: ((URL) -> Void)?
    private var active: Set<ObjectIdentifier> = []

    private static let rules = """
    [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^\(scheme):"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^blob:"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^about:"},"action":{"type":"ignore-previous-rules"}}]
    """

    /// Peer connections don't go through the block list. Clicks made by scripts connect early, and the proxy
    /// isn't used for the local network, so they are stopped here too. Real clicks still work.
    private static let guardScript = """
    (() => {
      for (const k of ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel']) {
        try { Object.defineProperty(window, k, {value: undefined, configurable: false, writable: false}) } catch (e) {}
      }
      const leaves = n => { const h = n && n.href, u = h && h.baseVal !== undefined ? h.baseVal : h; return !!u && !/^(#|\(scheme):|javascript:|data:|blob:|about:)/i.test(String(u)) && /^\\s*([a-z][a-z0-9+.-]*:|\\/\\/)/i.test(String(u)) };
      const link = n => { for (; n; n = n.parentNode || n.host) if (/^(a|area)$/i.test(n.localName || '')) return n; return null };
      const lock = (o, k, make) => { const f = o[k]; Object.defineProperty(o, k, {value: make(f), configurable: false, writable: false}) };
      const isClick = e => e && e.type === 'click';
      lock(HTMLElement.prototype, 'click', f => function () { if (!leaves(link(this))) return f.call(this) });
      lock(EventTarget.prototype, 'dispatchEvent', f => function (e) { return isClick(e) && leaves(link(this)) ? false : f.call(this, e) });
    })()
    """

    init(root: String) {
        self.root = root
        super.init(frame: .zero)
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "codelurk-offline-1", encodedContentRuleList: Self.rules) { [weak self] list, _ in
            // Without the block list nothing is loaded at all.
            guard let self, let list else { return }
            let c = WKWebViewConfiguration()
            c.websiteDataStore = .nonPersistent()
            // WebKit connects early when a link is clicked, before the block list or this app is asked, and a script
            // can click links. A proxy that isn't there stops that, along with the name lookup.
            if #available(macOS 14, *) {
                var nowhere = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: Self.nowhere))
                nowhere.allowFailover = false
                c.websiteDataStore.proxyConfigurations = [nowhere]
            } else { c.defaultWebpagePreferences.allowsContentJavaScript = false }
            c.setURLSchemeHandler(self, forURLScheme: Self.scheme)
            c.userContentController.add(list)
            c.userContentController.addUserScript(WKUserScript(source: Self.guardScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
            c.preferences.javaScriptCanOpenWindowsAutomatically = false
            c.mediaTypesRequiringUserActionForPlayback = .all
            let w = Web(frame: self.bounds, configuration: c)
            w.autoresizingMask = [.width, .height]
            w.navigationDelegate = self
            w.setAccessibilityLabel("Preview")
            self.addSubview(w)
            self.web = w
            if !self.path.isEmpty { self.load() }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirty: NSRect) { NSColor.white.setFill(); bounds.fill() }

    /// Ends the page's process right away rather than when it is next collected.
    func close() {
        web?.stopLoading()
        web?.navigationDelegate = nil
        web?.configuration.userContentController.removeAllContentRuleLists()
        web?.removeFromSuperview()
        web = nil
    }

    func show(_ path: String, svg: Bool) {
        let again = path == self.path
        self.path = path
        isSVG = svg
        if again, !svg, let web, web.url != nil { web.reload() } else { load() }
    }

    private static func url(_ rel: String) -> URL? {
        var u = URLComponents()
        u.scheme = scheme
        u.host = "folder"
        u.path = "/" + rel
        return u.url
    }

    private func load() {
        guard let web, let url = Self.url(path) else { return }
        if isSVG {
            // As a picture, an SVG can't run scripts.
            let src = url.absoluteString.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
            web.loadHTMLString("<style>html,body{margin:0;height:100%;background:#fff}body{display:flex;align-items:center;justify-content:center}img{max-width:90%;max-height:90%;min-width:min(240px,60%)}</style><img src=\"\(src)?\(UUID().uuidString)\">", baseURL: url)
        } else { web.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)) }
    }

    func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let scheme = url.scheme?.lowercased() ?? ""
        let isFrame = action.targetFrame?.isMainFrame == false
        if isFrame { decisionHandler([Self.scheme, "about", "data", "blob"].contains(scheme) ? .allow : .cancel); return }
        // A script can fake a click, so a link only leaves the page just after a real one.
        let clicked = action.navigationType == .linkActivated && Date().timeIntervalSince(web?.lastClick ?? .distantPast) < 1.5
        if scheme == Self.scheme {
            let target = String(url.path.dropFirst())
            if target == path { decisionHandler(.allow); return }
            decisionHandler(.cancel)
            if clicked, let link = URL(string: "/" + (target.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")) { onLink?(link) }
        } else if scheme == "about" { decisionHandler(.allow) }
        else {
            decisionHandler(.cancel)
            if clicked { onLink?(url) }
        }
    }

    func webView(_ w: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { task.didFailWithError(URLError(.badURL)); return }
        let id = ObjectIdentifier(task), rel = String(url.path.dropFirst()), root = root
        active.insert(id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = Preview.read(rel, root: root)
            DispatchQueue.main.async {
                guard let self, self.active.remove(id) != nil else { return } // Stopped meanwhile.
                guard let data else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
                let type = UTType(filenameExtension: (rel as NSString).pathExtension)?.preferredMIMEType ?? "text/plain"
                let mime = ["js", "mjs"].contains((rel as NSString).pathExtension.lowercased()) ? "text/javascript" : type
                let own = Self.scheme + ":"
                let headers = ["Content-Type": mime + (mime.hasPrefix("text/") ? "; charset=utf-8" : ""), "Content-Length": "\(data.count)", "Cache-Control": "no-store",
                               "Content-Security-Policy": "default-src \(own) data: blob: 'unsafe-inline' 'unsafe-eval'; form-action 'none'"]
                task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
                task.didReceive(data)
                task.didFinish()
            }
        }
    }
    func webView(_ w: WKWebView, stop task: WKURLSchemeTask) { active.remove(ObjectIdentifier(task)) }
}

// MARK: Tables

final class TablePreview: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private final class CopyingTable: NSTableView {
        var onCopy: (() -> Void)?
        @objc func copy(_ sender: Any?) { onCopy?() }
    }
    private let view = CopyingTable()
    var table: NSTableView { view }
    let note = NSTextField(labelWithString: "")
    private(set) var data: CSVTable?
    private var order: [Int] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        view.dataSource = self
        view.delegate = self
        view.style = .plain
        view.usesAlternatingRowBackgroundColors = true
        view.gridStyleMask = [.solidVerticalGridLineMask]
        view.columnAutoresizingStyle = .noColumnAutoresizing
        view.allowsMultipleSelection = true
        view.rowHeight = 22
        view.onCopy = { [weak self] in self?.copyRows() }
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        for v in [scroll, note] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: note.topAnchor, constant: -5), note.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), note.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirty: NSRect) { Theme.background.setFill(); bounds.fill() }

    func show(_ t: CSVTable) {
        data = t
        order = Array(t.rows.indices.dropFirst())
        let header = t.rows.first ?? []
        if view.tableColumns.map(\.title) != (0..<t.columnCount).map({ $0 < header.count ? header[$0] : "" }) {
            view.tableColumns.forEach(view.removeTableColumn)
            for c in 0..<t.columnCount {
                let column = NSTableColumn(identifier: .init("\(c)"))
                column.title = c < header.count ? header[c] : ""
                let longest = t.rows.prefix(100).map { c < $0.count ? min($0[c].count, 40) : 0 }.max() ?? 0
                column.width = max(60, CGFloat(longest) * 7.5 + 20)
                column.sortDescriptorPrototype = NSSortDescriptor(key: "\(c)", ascending: true)
                view.addTableColumn(column)
            }
        }
        sort()
        let n = max(0, t.rows.count - 1)
        note.stringValue = "\(n.formatted()) \(n == 1 ? "row" : "rows"), \(t.columnCount) \(t.columnCount == 1 ? "column" : "columns")" + (t.isPartial ? ". Only the first part of this file is shown." : "")
    }

    private func sort() {
        guard let data else { return }
        order = Array(data.rows.indices.dropFirst())
        if let d = view.sortDescriptors.first, let key = d.key, let c = Int(key), c < data.columnCount {
            let cells = data.rows.map { c < $0.count ? $0[c] : "" }, numbers = cells.map(Double.init)
            order.sort { a, b in
                let up: Bool
                if let x = numbers[a], let y = numbers[b] { if x == y { return a < b }; up = x < y }
                else if cells[a] == cells[b] { return a < b }
                else if (numbers[a] == nil) != (numbers[b] == nil) { up = numbers[a] != nil } // Numbers before words
                else { let o = cells[a].localizedStandardCompare(cells[b]); if o == .orderedSame { return a < b }; up = o == .orderedAscending }
                return d.ascending ? up : !up
            }
        }
        view.reloadData()
    }

    func cell(_ row: Int, _ column: Int) -> String {
        guard let r = data?.rows[order[row]], column < r.count else { return "" }
        return r[column]
    }

    /// Replaced in tests, so they leave the real clipboard alone.
    var board = NSPasteboard.general
    func copyRows() {
        let text = view.selectedRowIndexes.compactMap { order.indices.contains($0) ? data?.rows[order[$0]].joined(separator: "\t") : nil }.joined(separator: "\n")
        guard !text.isEmpty else { return }
        board.clearContents()
        board.setString(text, forType: .string)
    }

    func numberOfRows(in t: NSTableView) -> Int { order.count }
    func tableView(_ t: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) { sort() }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let id = column?.identifier.rawValue, let c = Int(id) else { return nil }
        let v = LabelCell.reuse(in: t), text = cell(row, c)
        v.textField?.lineBreakMode = .byTruncatingTail
        v.textField?.maximumNumberOfLines = 1
        v.textField?.stringValue = text.replacingOccurrences(of: "\n", with: " ")
        v.toolTip = text.count > 30 ? text : nil
        return v
    }
}
