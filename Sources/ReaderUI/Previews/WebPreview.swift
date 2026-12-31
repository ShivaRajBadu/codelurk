import AppKit
import Network
import ReaderCore
import UniformTypeIdentifiers
import WebKit

extension PreviewType {
    static let web = PreviewType(["html", "htm", "xhtml"], opensFirst: false, opensInBrowser: true, sharesView: true) { input in
        input.text.map { _ in input }
    } view: { WebPreview(host: $0) } show: { view, input, _ in view.show(input.rel, input.data, svg: false) }

    static let svg = PreviewType(["svg"], opensInBrowser: true, sharesView: true) { input in
        input.text.map { _ in input }
    } view: { WebPreview(host: $0) } show: { view, input, _ in view.show(input.rel, input.data, svg: true) }
}

/// Shows a page from the opened folder. Scripts run (on macOS 14 and later), but can't reach the network,
/// so opening a file can't send anything anywhere.
final class WebPreview: NSView, PreviewView, WKNavigationDelegate, WKURLSchemeHandler {
    private final class Web: WKWebView {
        var lastClick = Date.distantPast
        override func mouseDown(with e: NSEvent) { lastClick = Date(); super.mouseDown(with: e) }
    }
    static let scheme = "codelurk-preview"
    /// Nothing listens here. Replaced in tests, to see what would have been sent.
    static var nowhere: NWEndpoint.Port = 1
    private let host: PreviewHost
    private(set) var path = ""
    /// The page itself, which can be an earlier version than the one on disk.
    private var page = Data()
    private var isSVG = false
    private var web: Web?
    var webView: WKWebView? { web }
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

    init(host: PreviewHost) {
        self.host = host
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

    /// The page may use a style sheet, script or picture that was just edited.
    func filesChanged() { show(path, page, svg: isSVG) }

    /// Ends the page's process right away rather than when it is next collected.
    func close() {
        web?.stopLoading()
        web?.navigationDelegate = nil
        web?.configuration.userContentController.removeAllContentRuleLists()
        web?.removeFromSuperview()
        web = nil
    }

    func show(_ path: String, _ page: Data, svg: Bool) {
        let again = path == self.path
        self.path = path
        self.page = page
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
            if clicked, let link = URL(string: "/" + (target.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")) { host.onLink?(link) }
        } else if scheme == "about" { decisionHandler(.allow) }
        else {
            decisionHandler(.cancel)
            if clicked { host.onLink?(url) }
        }
    }

    func webView(_ w: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { task.didFailWithError(URLError(.badURL)); return }
        let id = ObjectIdentifier(task), rel = String(url.path.dropFirst()), root = host.root, own = rel == path ? page : nil
        active.insert(id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = own ?? PreviewFiles.read(rel, root: root)
            DispatchQueue.main.async {
                guard let self, self.active.remove(id) != nil else { return } // Stopped meanwhile.
                guard let data else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
                let type = UTType(filenameExtension: (rel as NSString).pathExtension)?.preferredMIMEType ?? "text/plain"
                let mime = ["js", "mjs"].contains((rel as NSString).pathExtension.lowercased()) ? "text/javascript" : type
                let from = Self.scheme + ":"
                let headers = ["Content-Type": mime + (mime.hasPrefix("text/") ? "; charset=utf-8" : ""), "Content-Length": "\(data.count)", "Cache-Control": "no-store",
                               "Content-Security-Policy": "default-src \(from) data: blob: 'unsafe-inline' 'unsafe-eval'; form-action 'none'"]
                task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
                task.didReceive(data)
                task.didFinish()
            }
        }
    }
    func webView(_ w: WKWebView, stop task: WKURLSchemeTask) { active.remove(ObjectIdentifier(task)) }
}
