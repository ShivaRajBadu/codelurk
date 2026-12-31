import AppKit
import ReaderCore

private final class BackgroundView: NSView {
    override func draw(_ dirty: NSRect) { Theme.background.setFill(); dirty.fill() }
}

final class ReaderWindow: NSWindowController, NSMenuItemValidation {
    let sidebar = Sidebar()
    let code = CodeView()
    private(set) lazy var quickOpen = {
        let q = QuickOpen { [weak self] in self?.open($0) }
        q.onLine = { [weak self] line in if let self, let current = self.current { self.open(current, position: .match(line: line, text: "")) } }
        return q
    }()
    private(set) var workspace: Workspace?
    private(set) var current: String?
    private(set) var changes: [String: Change] = [:]
    private(set) var isLoading = false
    private(set) var follow = false
    private(set) var showChanges = true
    /// Compare with the last commit instead of the last time you read each file.
    private(set) var sinceCommit = false
    private var unread: [String: Change] = [:]
    private var gitRequest = 0
    private(set) var isCheckingGit = false
    private(set) var tabs: [Tab] = []
    let tabBar = TabBar()
    /// Files switched by hand between preview and source.
    private var previewChoice: [String: Bool] = [:]
    let formatButton = NSButton(title: "Source", target: nil, action: nil)
    private struct Place { let path: String; let line: Int32 }
    private var back: [Place] = [], forward: [Place] = []
    private(set) var review: [AgentNote] = []
    private(set) var note: NotePopover?
    private var definitionJob: FileSearch?
    private var noticeID = 0
    private var tabHeight: NSLayoutConstraint!
    private var codeLeading: NSLayoutConstraint!
    /// The earlier version, made the first time side by side is used.
    private(set) var oldCode: CodeView?
    private var splitConstraints: [NSLayoutConstraint] = []
    private(set) var sideBySide = UserDefaults.standard.bool(forKey: "sideBySide")
    private var isSyncing = false
    private var shownChange: Change?
    private var lastFollowed = Date.distantPast
    private var generation = 0
    private var loadingPosition: CodeView.Position?
    let status = NSTextField(labelWithString: "")
    private let path = NSTextField(labelWithString: "")
    let markButton = NSButton(title: "Mark as Read", target: nil, action: nil)
    let openButton = NSButton(title: "Open Folder…", target: nil, action: nil)

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: window)
        window.title = "CodeLurk"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 560, height: 320)

        let main = NSViewController()
        main.view = BackgroundView(frame: NSRect(x: 0, y: 0, width: 850, height: 720))
        path.lineBreakMode = .byTruncatingHead
        path.font = .systemFont(ofSize: 12, weight: .medium)
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        markButton.target = self
        markButton.action = #selector(markRead)
        markButton.controlSize = .small
        openButton.target = nil
        openButton.action = #selector(AppDelegate.openFolder)
        openButton.controlSize = .large
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        formatButton.target = self
        formatButton.action = #selector(togglePreview)
        formatButton.controlSize = .small
        let header = NSStackView(views: [path, status, spacer, formatButton, markButton])
        header.spacing = 12
        header.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        let line = NSBox()
        line.boxType = .separator
        for v in [tabBar, header, line, code, openButton] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; main.view.addSubview(v) }
        codeLeading = code.leadingAnchor.constraint(equalTo: main.view.leadingAnchor)
        tabHeight = tabBar.heightAnchor.constraint(equalToConstant: 0)
        let top = main.view.safeAreaLayoutGuide.topAnchor
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: top), tabBar.leadingAnchor.constraint(equalTo: main.view.leadingAnchor), tabBar.trailingAnchor.constraint(equalTo: main.view.trailingAnchor), tabHeight,
            header.topAnchor.constraint(equalTo: tabBar.bottomAnchor), header.heightAnchor.constraint(equalToConstant: 34), header.leadingAnchor.constraint(equalTo: main.view.leadingAnchor), header.trailingAnchor.constraint(equalTo: main.view.trailingAnchor),
            line.topAnchor.constraint(equalTo: header.bottomAnchor), line.leadingAnchor.constraint(equalTo: main.view.leadingAnchor), line.trailingAnchor.constraint(equalTo: main.view.trailingAnchor),
            code.topAnchor.constraint(equalTo: line.bottomAnchor), codeLeading, code.trailingAnchor.constraint(equalTo: main.view.trailingAnchor), code.bottomAnchor.constraint(equalTo: main.view.bottomAnchor),
            openButton.centerXAnchor.constraint(equalTo: main.view.centerXAnchor), openButton.topAnchor.constraint(equalTo: code.message.bottomAnchor, constant: 16),
        ])

        let split = NSSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: sidebar)
        side.minimumThickness = 230
        side.maximumThickness = 480
        side.canCollapse = true
        split.addSplitViewItem(side)
        let mainItem = NSSplitViewItem(viewController: main)
        mainItem.minimumThickness = 320
        split.addSplitViewItem(mainItem)
        window.contentViewController = split
        window.setContentSize(NSSize(width: 1100, height: 720))
        window.center()
        sidebar.onOpen = { [weak self] in self?.open($0) }
        sidebar.search.onOpen = { [weak self] m, query in self?.open(m.path, position: .match(line: m.line, text: query)) }
        sidebar.onKeep = { [weak self] in self?.keep($0) }
        tabBar.onSelect = { [weak self] in self?.open($0) }
        tabBar.onKeep = { [weak self] in self?.keep($0) }
        tabBar.onClose = { [weak self] in self?.close($0) }
        code.onLink = { [weak self] in self?.follow(link: $0) }
        sidebar.onCompare = { [weak self] in self?.setSinceCommit($0) }
        code.textView.onNameClick = { [weak self] name, uses in uses ? self?.findUses(of: name) : self?.goToDefinition(of: name) }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshGit), name: NSWindow.didBecomeKeyNotification, object: window)
        sidebar.search.provider = { [weak self] use in
            guard let ws = self?.workspace else { return }
            ws.files { files, partial in use(ws.root, files, partial) }
        }
        code.show(message: "Open a folder to start reading.")
        updateHeader()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Folder

    func openFolder(_ path: String, thenFile file: String? = nil) {
        workspace?.stop()
        let ws = Workspace(root: path)
        workspace = ws
        changes = [:]
        unread = [:]
        sinceCommit = false
        gitRequest += 1
        isCheckingGit = false
        definitionJob?.cancel()
        note?.popover.close()
        review = []
        tabs = []
        previewChoice = [:]
        back = []
        forward = []
        current = nil
        shownChange = nil
        lastFollowed = Date()
        generation += 1
        isLoading = false
        window?.title = (ws.root as NSString).lastPathComponent
        window?.representedURL = URL(fileURLWithPath: ws.root)
        sidebar.setRoot(ws.root)
        code.root = ws.root
        sidebar.search.reset()
        showOld(Document())
        code.show(message: "Choose a file on the left, or press ⌘P to find one by name.")
        updateHeader()
        ws.onChange = { [weak self, weak ws] changes, folders in
            guard let self, let ws, ws === self.workspace else { return }
            self.received(changes, folders)
        }
        ws.onGitChange = { [weak self, weak ws] in if let self, let ws, ws === self.workspace { self.refreshGit() } }
        ws.start()
        if let file { open(file) }
    }

    private func received(_ new: [String: Change], _ folders: Set<String>) {
        // A page may use the style sheet, script or picture that was just edited.
        if new != unread { code.refreshWebPreview() }
        unread = new
        if sinceCommit { sidebar.update(changes: changes, folders: folders); refreshGit() }
        else { changes = new; sidebar.update(changes: new, folders: folders) }
        if follow, let newest = new.filter({ $0.value.kind != .deleted }).max(by: { $0.value.date < $1.value.date })?.key, new[newest]!.date > lastFollowed {
            lastFollowed = new[newest]!.date
            open(newest, position: .firstChange)
            return
        }
        if let current, changes[current] != shownChange { open(current, position: .keep) }
        updateHeader()
    }

    // MARK: Comparing with git

    func setSinceCommit(_ on: Bool) {
        guard workspace != nil else { return }
        sinceCommit = on
        sidebar.setCompare(sinceCommit: on, isRepository: true)
        if on { refreshGit() } else {
            gitRequest += 1
            isCheckingGit = false
            apply(unread)
        }
    }

    private func apply(_ new: [String: Change]) {
        changes = new
        sidebar.update(changes: new, folders: [])
        if let current { open(current, position: .keep) }
        updateHeader()
    }

    /// Waits for a quiet moment, so a burst of edits asks git once.
    @objc private func refreshGit() {
        guard sinceCommit, let root = workspace?.root else { return }
        gitRequest += 1
        isCheckingGit = true
        let id = gitRequest
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, id == self.gitRequest else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let found = Git.changes(root: root)
                DispatchQueue.main.async {
                    guard id == self.gitRequest else { return }
                    self.isCheckingGit = false
                    self.sidebar.setCompare(sinceCommit: true, isRepository: found != nil)
                    // The committed side can change without the file changing, so always redraw a listed file.
                    if found ?? [:] != self.changes || self.current.map({ found?[$0] != nil }) == true { self.apply(found ?? [:]) }
                }
            }
        }
    }

    // MARK: File

    func open(_ rel: String, position requested: CodeView.Position? = nil, remember: Bool = true) {
        guard let workspace else { return }
        let change = changes[rel]
        let remembered = tabs.first { $0.path == rel }?.line ?? 0
        var position = requested ?? (rel == current ? .keep : change?.kind == .modified ? .firstChange : remembered > 0 ? .restore(line: remembered) : .top)
        // A line number only means something in the source.
        if case .match = position { previewChoice[rel] = false }
        showInTab(rel)
        // A live edit that lands mid-load must not lose the place this load was heading for.
        if case .keep = position {} else if remember, let current {
            let here = Place(path: current, line: code.topLine)
            if back.last?.path != here.path || back.last?.line != here.line { back.append(here) }
            if back.count > 200 { back.removeFirst() }
            forward = []
        }
        if case .keep = position, isLoading, rel == current, let loadingPosition { position = loadingPosition }
        loadingPosition = position
        current = rel
        shownChange = change
        generation += 1
        isLoading = true
        let target = position
        let id = generation, previewSize = isPreviewed(rel) ? code.fontSize + 1 : nil
        let root = workspace.root, full = root + "/" + rel, attributes = code.attributes, showChanges = showChanges, sideBySide = sideBySide
        let finish: (Workspace.Baseline?) -> Void = { [weak self] baseline in
            DispatchQueue.global(qos: .userInitiated).async {
                let doc = Document.load(path: full, name: (rel as NSString).lastPathComponent, change: change, baseline: baseline, showChanges: showChanges, previewSize: previewSize, root: root, rel: rel, sideBySide: sideBySide, attributes: attributes)
                DispatchQueue.main.async {
                    // A newer request replaces this one, so fast clicking never shows the wrong file.
                    guard let self, id == self.generation else { return }
                    self.isLoading = false
                    self.showOld(doc)
                    self.code.show(doc, position: target)
                    self.sync(from: self.code)
                    self.updateHeader()
                }
            }
        }
        // Unchanged files skip the workspace queue, so they open at once even while a big folder is being indexed.
        if change == nil { finish(nil) }
        else if sinceCommit {
            DispatchQueue.global(qos: .userInitiated).async { finish(Git.committed(root: root, path: rel).map { .content($0) } ?? .newFile) }
        } else { workspace.baseline(rel, finish) }
        sidebar.reveal(rel)
        updateHeader()
    }

    private func updateHeader() {
        openButton.isHidden = workspace != nil
        noticeID += 1
        tabBar.update(tabs, current: current, changes: changes)
        tabHeight.constant = tabs.isEmpty ? 0 : 30
        tabBar.isHidden = tabs.isEmpty
        let kind = current.flatMap(Preview.kind)
        formatButton.isHidden = kind == nil || kind == .pdf
        formatButton.title = current.map(isPreviewed) == true ? "Show Source" : kind == .markdown ? "Show Formatted" : kind == .table ? "Show Table" : "Show Preview"
        path.stringValue = current ?? ""
        path.toolTip = current
        guard let current, let change = changes[current] else {
            status.stringValue = ""
            markButton.isHidden = true
            return
        }
        var s = Theme.label(change.kind)
        let doc = code.document
        if !isLoading, doc.added + doc.removed > 0 { s += "  +\(doc.added) −\(doc.removed)" }
        if sinceCommit { s += "  since last commit" }
        status.stringValue = s
        markButton.isHidden = sinceCommit
        markButton.isEnabled = !isLoading
    }

    // MARK: Commands

    @objc func markRead() {
        guard let current, changes[current] != nil, !isLoading, !sinceCommit else { return }
        switch code.document.marking {
        case .content(let d): workspace?.markRead(current, shown: d)
        case .deleted: workspace?.markRead(current, shown: nil)
        case .fromDisk: workspace?.markReadFromDisk(current)
        }
    }
    /// Shows a short message next to the file name, then puts the usual text back.
    private func notify(_ text: String) {
        updateHeader()
        status.stringValue = text
        let id = noticeID
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if let self, id == self.noticeID { self.updateHeader() } }
    }

    // MARK: Side by side

    private func showOld(_ doc: Document) {
        let split = !doc.oldRows.isEmpty && doc.preview == nil
        if split, oldCode == nil, let parent = code.superview {
            let v = CodeView()
            v.gutter.numbersRemoved = true
            v.textView.setAccessibilityLabel("Earlier version")
            v.textView.onNameClick = code.textView.onNameClick
            v.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(v)
            splitConstraints = [v.leadingAnchor.constraint(equalTo: parent.leadingAnchor), v.topAnchor.constraint(equalTo: code.topAnchor), v.bottomAnchor.constraint(equalTo: code.bottomAnchor),
                                code.leadingAnchor.constraint(equalTo: v.trailingAnchor, constant: 1), v.widthAnchor.constraint(equalTo: code.widthAnchor)]
            v.onScroll = { [weak self, weak v] in if let v { self?.sync(from: v) } }
            code.onScroll = { [weak self] in if let self { self.sync(from: self.code) } }
            oldCode = v
        }
        guard let oldCode else { return }
        oldCode.isHidden = !split
        if split { codeLeading.isActive = false; NSLayoutConstraint.activate(splitConstraints) }
        else { NSLayoutConstraint.deactivate(splitConstraints); codeLeading.isActive = true }
        var left = Document()
        left.rows = split ? doc.oldRows : []
        left.text = split ? doc.oldText : NSAttributedString()
        isSyncing = true
        oldCode.show(left, position: .top)
        isSyncing = false
    }

    private func sync(from source: CodeView) {
        guard !isSyncing, let oldCode, !oldCode.isHidden else { return }
        isSyncing = true
        (source === code ? oldCode : code).match(scrollOf: source)
        isSyncing = false
    }

    @objc func toggleSideBySide() {
        sideBySide.toggle()
        UserDefaults.standard.set(sideBySide, forKey: "sideBySide")
        reload()
    }

    private func setTextSize(_ size: CGFloat) {
        code.setFontSize(size)
        oldCode?.setFontSize(size)
        reload()
    }

    // MARK: Tabs

    private func showInTab(_ rel: String) {
        if let current, !isLoading, let i = tabs.firstIndex(where: { $0.path == current }) { tabs[i].line = code.topLine }
        if tabs.contains(where: { $0.path == rel }) { return }
        if let i = tabs.firstIndex(where: { !$0.kept }) { tabs[i] = Tab(path: rel) } else { tabs.append(Tab(path: rel)) }
    }

    func keep(_ rel: String) {
        guard let i = tabs.firstIndex(where: { $0.path == rel }) else { return }
        tabs[i].kept = true
        updateHeader()
    }
    @objc func keepTab() { if let current { keep(current) } }

    func close(_ rel: String) {
        guard let i = tabs.firstIndex(where: { $0.path == rel }) else { return }
        tabs.remove(at: i)
        guard rel == current else { updateHeader(); return }
        if let next = tabs.indices.contains(i) ? tabs[i] : tabs.last { open(next.path, remember: false); return }
        generation += 1
        isLoading = false
        current = nil
        shownChange = nil
        note?.popover.close()
        showOld(Document())
        code.show(message: "Choose a file on the left, or press ⌘P to find one by name.")
        updateHeader()
    }
    @objc func closeTab() { if let current { close(current) } else { window?.performClose(nil) } }
    @objc func nextTab() { switchTab(1) }
    @objc func previousTab() { switchTab(-1) }
    private func switchTab(_ by: Int) {
        guard tabs.count > 1, let i = tabs.firstIndex(where: { $0.path == current }) else { return }
        open(tabs[(i + by + tabs.count) % tabs.count].path)
    }

    // MARK: Previews

    private func isPreviewed(_ rel: String) -> Bool {
        switch Preview.kind(rel) {
        case nil: return false
        case .pdf: return true // It has no readable source.
        case .html: return previewChoice[rel] ?? false
        // With changes to check, the source comes first.
        case .markdown, .svg, .table: return previewChoice[rel] ?? (changes[rel] == nil || !showChanges)
        }
    }
    @objc func togglePreview() {
        guard let current, let kind = Preview.kind(current), kind != .pdf else { return }
        previewChoice[current] = !isPreviewed(current)
        reload()
    }

    /// For pages that need the internet, which the preview doesn't allow.
    @objc func openInBrowser() {
        guard let workspace, let current, let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: workspace.root + "/" + current)], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Opens web links in the browser and links to files here. Anything else is ignored.
    private func follow(link: URL) {
        if let scheme = link.scheme?.lowercased() {
            if ["http", "https", "mailto"].contains(scheme) { openExternally(link) } else { notify("This kind of link can’t be opened") }
            return
        }
        guard let workspace, let current, let raw = link.path.removingPercentEncoding, !raw.isEmpty else { return }
        var isDirectory: ObjCBool = false
        guard let rel = Preview.resolve(raw, from: current), FileManager.default.fileExists(atPath: workspace.root + "/" + rel, isDirectory: &isDirectory), !isDirectory.boolValue else { notify("“\(raw)” isn’t a file in this folder"); return }
        open(rel)
    }
    /// Replaced in tests, so they never open a browser.
    var openExternally: (URL) -> Void = { NSWorkspace.shared.open($0) }

    /// The menu item may be used while the sidebar has the keyboard, so send it to the text directly.
    @objc func findInFile(_ sender: NSMenuItem) {
        if code.otherPreview != nil { notify(current.flatMap(Preview.kind) == .pdf ? "Find doesn’t work in PDFs yet" : "Choose Show Source to search this file"); return }
        window?.makeFirstResponder(code.activeText)
        code.activeText.performFindPanelAction(sender)
    }

    @objc func copyTerminalSetup() {
        guard let script = Bundle.main.path(forResource: "lurk", ofType: nil) else { return }
        copy("sudo ln -sf '" + script.replacingOccurrences(of: "'", with: "'\\''") + "' /usr/local/bin/lurk")
        notify("Copied. Paste it into Terminal, then use: lurk .")
    }

    // MARK: Moving around

    @objc func goBack() { travel(from: &back, to: &forward) }
    @objc func goForward() { travel(from: &forward, to: &back) }
    private func travel(from: inout [Place], to: inout [Place]) {
        guard let target = from.popLast() else { return }
        if let current { to.append(Place(path: current, line: code.topLine)) }
        open(target.path, position: .restore(line: target.line), remember: false)
    }

    @objc func showSymbols() {
        guard let window, current != nil, case .content(let data) = code.document.marking, let text = SourceText(data: data),
              let language = Language.forFile(((current ?? "") as NSString).lastPathComponent) else { notify("No symbols to show for this file"); return }
        quickOpen.show(over: window, mode: .symbols(text.units.count > Document.maxHighlightUnits ? [] : Symbol.list(text, language)))
    }
    @objc func showGoToLine() { if let window, !code.textView.rows.isEmpty { quickOpen.show(over: window, mode: .line) } }

    private var nameAtCursor: String? { code.textView.name(at: code.textView.selectedRange().location) }
    @objc func goToDefinitionAtCursor() { if let n = nameAtCursor { goToDefinition(of: n) } else { notify("Click a name first") } }
    @objc func findUsesAtCursor() { if let n = nameAtCursor { findUses(of: n) } else { notify("Click a name first") } }

    func findUses(of name: String) {
        revealSidebar(tab: 2)
        sidebar.search.findUses(of: name)
    }

    func goToDefinition(of name: String) {
        guard let workspace, let from = current else { return }
        definitionJob?.cancel()
        let job = FileSearch()
        definitionJob = job
        notify("Looking for “\(name)”…")
        workspace.files { [weak self] files, _ in
            let related = files.filter { Language.areSame($0.lastComponent, from.lastComponent) }
            job.definitions(root: workspace.root, files: related, name: name) { found, done in
                guard done, let self, job === self.definitionJob else { return }
                self.definitionJob = nil
                self.updateHeader()
                let local = found.filter { $0.path == from }
                if found.isEmpty { self.notify("No definition of “\(name)” found") }
                else if let only = local.count == 1 ? local.first : found.count == 1 ? found.first : nil { self.open(only.path, position: .match(line: only.line, text: name)) }
                else { self.revealSidebar(tab: 2); self.sidebar.search.present(found, name: name) }
            }
        }
    }

    private func revealSidebar(tab: Int) {
        if let side = (window?.contentViewController as? NSSplitViewController)?.splitViewItems.first, side.isCollapsed { side.isCollapsed = false }
        sidebar.showTab(tab)
    }

    // MARK: Comments for an agent

    @objc func writeNote() {
        if code.isPreviewing { notify("Choose Show Source to comment on lines"); return }
        guard let path = current, let sel = code.selectedLines() else { notify("Open a text file first"); return }
        func make(_ comment: String) -> AgentNote { AgentNote(path: path, first: sel.first, last: sel.last, code: sel.code, comment: comment, removed: sel.removed) }
        note?.popover.close()
        let n = NotePopover(place: make("").place, onCopy: { [weak self] in self?.copy(AgentNote.text([make($0)])); self?.notify("Copied. Paste it to your agent") },
                            onAdd: { [weak self] in
                                guard let self else { return }
                                self.review.append(make($0))
                                self.notify("\(self.review.count) in review. Press ⇧⌘E to copy")
                            })
        note = n
        if window?.isVisible == true { n.popover.show(relativeTo: code.selectionRect, of: code.textView, preferredEdge: .maxY); n.view.window?.makeFirstResponder(n.field) }
    }
    @objc func copyReview() {
        guard !review.isEmpty else { return }
        copy(AgentNote.text(review))
        notify("Copied \(review.count) \(review.count == 1 ? "comment" : "comments"). Paste to your agent")
        review = []
    }
    /// Replaced in tests, so they never touch the real clipboard.
    var pasteboard = NSPasteboard.general
    private func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    @objc func copyPath() { if let current { copy(current); notify("Path copied") } }
    @objc func revealInFinder() {
        guard let workspace else { return }
        let url = URL(fileURLWithPath: workspace.root + (current.map { "/" + $0 } ?? ""))
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    @objc func toggleCompare() { setSinceCommit(!sinceCommit); revealSidebar(tab: 1) }

    @objc func markAllRead() { workspace?.markAllRead() }
    @objc func showQuickOpen() {
        guard let workspace, let window else { return }
        quickOpen.show(over: window)
        workspace.files { [weak self] files, partial in if self?.quickOpen.isVisible == true { self?.quickOpen.setFiles(files, partial: partial) } }
    }
    @objc func showSearch() {
        guard workspace != nil else { return }
        revealSidebar(tab: 2)
        // Start from the selected word, if there is one.
        let selection = (code.textView.string as NSString).substring(with: code.textView.selectedRange())
        let usable = selection.count >= 2 && selection.count <= 200 && !selection.contains { $0.isNewline }
        sidebar.search.focus(with: usable ? selection : nil)
    }
    @objc func nextChange() { code.jumpToChange(forward: true) }
    @objc func previousChange() { code.jumpToChange(forward: false) }
    @objc func toggleChanges() { showChanges.toggle(); reload() }
    @objc func toggleFollow() { follow.toggle(); lastFollowed = Date() }
    @objc func biggerText() { setTextSize(code.fontSize + 1) }
    @objc func smallerText() { setTextSize(code.fontSize - 1) }
    @objc func defaultText() { setTextSize(13) }
    @objc func showFiles() { sidebar.showTab(0) }
    @objc func showChanged() { sidebar.showTab(1) }
    private func reload() { if let current { open(current, position: .keep) } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(markRead): return !sinceCommit && current.map { changes[$0] != nil } ?? false
        case #selector(markAllRead): return !unread.isEmpty
        case #selector(findInFile(_:)): return !code.textView.rows.isEmpty || code.otherPreview != nil
        case #selector(nextTab), #selector(previousTab): return tabs.count > 1
        case #selector(keepTab): return tabs.contains { $0.path == current && !$0.kept }
        case #selector(togglePreview):
            item.state = code.isPreviewing ? .on : .off
            return ![nil, .pdf].contains(current.flatMap(Preview.kind))
        case #selector(openInBrowser): return [.html, .svg, .pdf].contains(current.flatMap(Preview.kind))
        case #selector(goBack): return !back.isEmpty
        case #selector(goForward): return !forward.isEmpty
        case #selector(writeNote), #selector(showGoToLine), #selector(goToDefinitionAtCursor), #selector(findUsesAtCursor): return !code.textView.rows.isEmpty
        case #selector(showSymbols), #selector(copyPath): return current != nil
        case #selector(revealInFinder): return workspace != nil
        case #selector(copyReview):
            item.title = review.isEmpty ? "Copy Review" : "Copy Review (\(review.count))"
            return !review.isEmpty
        case #selector(toggleCompare): item.state = sinceCommit ? .on : .off; return workspace != nil
        case #selector(nextChange), #selector(previousChange): return code.textView.rows.contains { $0.kind != .same }
        case #selector(showQuickOpen), #selector(showSearch): return workspace != nil
        case #selector(toggleChanges): item.state = showChanges ? .on : .off; return true
        case #selector(toggleSideBySide): item.state = sideBySide ? .on : .off; return true
        case #selector(toggleFollow): item.state = follow ? .on : .off; return workspace != nil
        default: return true
        }
    }
}

private extension String { var lastComponent: String { (self as NSString).lastPathComponent } }
