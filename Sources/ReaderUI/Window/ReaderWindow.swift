import AppKit
import ReaderCore

private final class BackgroundView: NSView {
    override func draw(_ dirty: NSRect) { Theme.background.setFill(); dirty.fill() }
}

/// One window, showing one folder. Opening files and laying out the window are here.
/// Each group of commands has its own file: ReaderWindow+Compare, +History, +Steps, +Tabs, +Previews, +Navigate and +Review.
final class ReaderWindow: NSWindowController, NSMenuItemValidation, NSWindowDelegate {
    let sidebar = Sidebar()
    let code = CodeView()
    private(set) lazy var quickOpen = QuickOpen()
    var onClose: ((ReaderWindow) -> Void)?
    private(set) var workspace: Workspace?

    // What is open
    var current: String?
    var isLoading = false
    var generation = 0
    var loadingPosition: CodeView.Position?
    var tabs: [Tab] = []
    struct Place { let path: String; let line: Int32 }
    var back: [Place] = [], forward: [Place] = []
    /// Files switched by hand between preview and source.
    var previewChoice: [String: Bool] = [:]

    // What has changed
    /// Changes since whatever is being compared with.
    var changes: [String: Change] = [:]
    /// Changes since each file was last read, kept while comparing with something else.
    var unread: [String: Change] = [:]
    var shownChange: Change?
    /// Unchanged lines of the open file that were asked for, while only the changed parts show.
    var shownParts: [ClosedRange<Int32>] = []
    /// What is collapsed in each file.
    var folds: [String: Set<Fold>] = [:]
    /// The unread change of the open file when it was loaded.
    var shownUnread: Change?
    /// What `changes` are since, and what was asked for, which differs while git is still looking.
    var comparison = Comparison.lastRead, wanted = Comparison.lastRead
    var difference: Git.Difference?
    var gitProblem: Git.Problem?
    var compareRemark = ""
    /// Opened as soon as the comparison is ready.
    var fileToOpen: (path: String, position: CodeView.Position)?
    let gitChanges = GitQuestion(), gitPlace = GitQuestion()
    let lineCounter = LineCounter()
    var isCheckingGit: Bool { gitChanges.isWaiting }
    /// The branch, and what it can be compared with. Nil without a repository.
    var place: Git.Place?
    private(set) var follow = false
    private var lastFollowed = Date.distantPast
    private(set) var showChanges = true

    // Side by side
    var sideBySide: Bool { Settings.sideBySide.value }
    /// The earlier version, made the first time side by side is used.
    var oldCode: CodeView?
    var codeLeading: NSLayoutConstraint!
    var splitConstraints: [NSLayoutConstraint] = []
    var isSyncing = false

    // Comments and searches
    var review: [AgentNote] = []
    var note: NotePopover?
    var definitionJob: FileSearch?
    /// Who changed a line, and a link that is being made.
    var blame: BlamePopover?
    var lineJob: Git.Job?
    /// Opens another folder in its own window.
    var onOpenFolder: ((URL) -> Void)?

    // Around the code
    let tabBar = TabBar()
    private var tabHeight: NSLayoutConstraint!
    private let path = NSTextField(labelWithString: "")
    let status = NSTextField(labelWithString: "")
    var notice: String?
    private var noticeID = 0
    /// Says how many characters of the open file can’t be seen, and goes from one to the next.
    let hiddenButton = NSButton(title: "", target: nil, action: nil)
    let formatButton = NSButton(title: "Show Preview", target: nil, action: nil)
    let markButton = NSButton(title: "Mark as Read", target: nil, action: nil)
    let openButton = NSButton(title: "Open Folder…", target: nil, action: nil)

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: window)
        window.title = "CodeLurk"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 560, height: 320)
        window.delegate = self
        layOut(window)
        connect()
        code.show(message: "Open a folder to start reading.")
        updateHeader()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func layOut(_ window: NSWindow) {
        let main = NSViewController()
        main.view = BackgroundView(frame: NSRect(x: 0, y: 0, width: 850, height: 720))
        path.lineBreakMode = .byTruncatingHead
        path.font = .systemFont(ofSize: 12, weight: .medium)
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        openButton.controlSize = .large
        for b in [formatButton, markButton] { b.controlSize = .small }
        hiddenButton.isBordered = false
        hiddenButton.font = .systemFont(ofSize: 12, weight: .medium)
        hiddenButton.contentTintColor = Theme.hidden
        hiddenButton.toolTip = "Goes to the next one. Such characters can make code look different from what it does"
        hiddenButton.setAccessibilityHelp("Selects the next one in the code")
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let header = NSStackView(views: [path, status, hiddenButton, spacer, formatButton, markButton])
        header.spacing = 12
        header.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        let line = NSBox()
        line.boxType = .separator
        for v in [tabBar, header, line, code, openButton] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; main.view.addSubview(v) }
        codeLeading = code.leadingAnchor.constraint(equalTo: main.view.leadingAnchor)
        tabHeight = tabBar.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: main.view.safeAreaLayoutGuide.topAnchor), tabBar.leadingAnchor.constraint(equalTo: main.view.leadingAnchor), tabBar.trailingAnchor.constraint(equalTo: main.view.trailingAnchor), tabHeight,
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
    }

    private func connect() {
        openButton.action = #selector(AppDelegate.openFolder)
        for (button, action) in [(markButton, #selector(markRead)), (formatButton, #selector(togglePreview)), (hiddenButton, #selector(goToHidden))] { button.target = self; button.action = action }
        sidebar.onOpen = { [weak self] in self?.open($0) }
        sidebar.onKeep = { [weak self] in self?.keep($0) }
        sidebar.onCompare = { [weak self] in self?.chooseComparison($0) }
        sidebar.onCount = { [weak self] in self?.countLines($0) }
        sidebar.search.onOpen = { [weak self] m, query in self?.openOnDisk(m.path, line: m.line, text: query) }
        sidebar.search.provider = { [weak self] use in
            guard let ws = self?.workspace else { return }
            ws.files { files, partial in use(ws.root, files, partial) }
        }
        tabBar.onSelect = { [weak self] in self?.open($0) }
        tabBar.onKeep = { [weak self] in self?.keep($0) }
        tabBar.onClose = { [weak self] in self?.close($0) }
        code.host.onLink = { [weak self] in self?.follow(link: $0) }
        NotificationCenter.default.addObserver(self, selector: #selector(settingChanged), name: Settings.changed, object: nil)
        code.textView.onNameClick = { [weak self] name, uses in uses ? self?.findUses(of: name) : self?.goToDefinition(of: name) }
        code.gutter.onFold = { [weak self] in self?.toggle($0) }
        code.textView.onGap = { [weak self] in self?.showGap($0) }
        code.textView.onCopy = { [weak self] in self?.copy($0) }
    }

    /// Settings apply to every window at once.
    @objc private func settingChanged(_ n: Notification) {
        switch n.object as? String {
        case Settings.fontSize.key:
            code.updateFontSize()
            oldCode?.updateFontSize()
            reload()
        case Settings.ignoreSpaces.key: forgetCounts(); reload()
        case Settings.onlyChanges.key: shownParts = []; reload()
        case Settings.sideBySide.key: reload()
        case Settings.wrapCode.key, Settings.wrapText.key: code.updateWrapping(); oldCode?.updateWrapping()
        default: break
        }
    }

    func windowDidBecomeKey(_ n: Notification) { gitChanged() }

    /// Lets go of everything the window holds, so closing one of several gives its memory back.
    func windowWillClose(_ n: Notification) {
        workspace?.stop()
        definitionJob?.cancel()
        for q in [gitChanges, gitPlace] { q.cancel() }
        generation += 1
        note?.popover.close()
        endLineJob()
        onClose?(self)
    }

    // MARK: Folder

    func openFolder(_ path: String, thenFile file: String? = nil) {
        workspace?.stop()
        let ws = Workspace(root: path)
        workspace = ws
        changes = [:]
        unread = [:]
        current = nil
        compare(with: .lastRead)
        place = nil
        window?.subtitle = ""
        gitPlace.cancel()
        definitionJob?.cancel()
        note?.popover.close()
        review = []
        tabs = []
        previewChoice = [:]
        back = []
        forward = []
        lastFollowed = Date()
        window?.title = ws.root.lastComponent.visible
        window?.representedURL = URL(fileURLWithPath: ws.root)
        sidebar.setRoot(ws.root)
        sidebar.search.reset()
        code.host.root = ws.root
        showNothing()
        updateCompare()
        gitChanged()
        ws.onChange = { [weak self, weak ws] changes, folders in
            guard let self, let ws, ws === self.workspace else { return }
            self.received(changes, folders)
        }
        ws.onGitChange = { [weak self, weak ws] in if let self, let ws, ws === self.workspace { self.gitChanged() } }
        ws.start { [weak self, weak ws] in
            // An edit while the folder was still being copied is in the copy too. What was on screen is what was read.
            guard let self, let ws, ws === self.workspace, !self.isLoading, !self.isOneCommit, let current = self.current, case .content(let shown) = self.code.document.marking,
                  FileManager.default.contents(atPath: ws.root + "/" + current) != shown else { return }
            ws.markRead(current, shown: shown)
        }
        if let file { open(file) }
    }

    private func received(_ new: [String: Change], _ folders: Set<String>) {
        // A page may use the style sheet, script or picture that was just edited.
        if Set(new.keys).union(unread.keys).contains(where: { new[$0] != unread[$0] && $0 != current && PreviewFiles.isPagePart($0) }) { code.preview?.filesChanged() }
        unread = new
        if comparison == .lastRead { changes = new }
        sidebar.update(changes: changes, folders: folders)
        if !isOneCommit { refreshGit() }
        if comparison == .lastRead { followMoves() }
        if follow, !isOneCommit, let newest = new.filter({ $0.value.kind != .deleted }).max(by: { $0.value.date < $1.value.date })?.key, new[newest]!.date > lastFollowed {
            lastFollowed = new[newest]!.date
            open(newest, position: .firstChange)
            return
        }
        if let current, changes[current] != shownChange { open(current, position: .keep) }
        updateHeader()
    }

    // MARK: File

    func open(_ rel: String, position requested: CodeView.Position? = nil, remember: Bool = true) {
        guard let workspace else { return }
        let change = changes[rel]
        let tab = tabs.first { $0.path == rel && $0.wasLeft }, isSame = rel == current
        // Back where you were, unless it has changed since.
        let usual: CodeView.Position = change?.kind == .modified && tab?.seen != change ? .firstChange : tab.map { .restore(line: $0.line) } ?? .top
        var position = requested ?? (isSame ? .keep : usual)
        // A line number only means something in the source.
        if case .match = position { previewChoice[rel] = false }
        showInTab(rel)
        // A live edit that lands mid-load must not lose the place this load was heading for.
        if case .keep = position {} else if remember { rememberPlace() }
        if case .keep = position, isLoading, rel == current, let loadingPosition { position = loadingPosition }
        loadingPosition = position
        if !isSame { notice = nil; shownParts = [] }
        current = rel
        workspace.follow(rel)
        shownChange = change
        shownUnread = unread[rel]
        generation += 1
        endLineJob()
        isLoading = true
        let target = position, id = generation
        var request = DocumentRequest(root: workspace.root, rel: rel)
        request.change = change
        request.showChanges = showChanges
        request.sideBySide = sideBySide
        request.ignoreSpaces = Settings.ignoreSpaces.value
        request.onlyChanges = Settings.onlyChanges.value
        request.parts = shownParts
        request.folds = folds[rel] ?? []
        switch position {
        case .match(let line, _), .restore(let line): request.wanted = line
        case .part: request.parts = [0 ... .max]; request.folds = []
        default: break
        }
        if code.isFinding { request.parts = [0 ... .max]; request.folds = [] } // A search that goes on must see the whole file.
        if isSame, case .content(let d) = code.document.marking { request.shown = d }
        request.previewSize = isPreviewed(rel) ? code.fontSize + 1 : nil
        request.previewWidth = code.bounds.width - (NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0)
        versions(rel) { [weak self] earlier, later in
            request.earlier = earlier
            request.later = later
            DispatchQueue.global(qos: .userInitiated).async {
                let doc = Document.load(request)
                // A link to a heading of a file that opens as source.
                var target = target
                if case .part(let name) = target, doc.preview == nil, let line = Self.line(ofPart: name, in: doc) { target = .match(line: line, text: "") }
                DispatchQueue.main.async {
                    // A newer request replaces this one, so fast clicking never shows the wrong file.
                    guard let self, id == self.generation else { return }
                    self.isLoading = false
                    self.shownParts = doc.parts
                    self.folds[rel] = doc.folds.isEmpty ? nil : doc.folds
                    self.showOld(doc)
                    self.code.show(doc, position: target)
                    self.sync(from: self.code)
                    self.updateHeader()
                }
            }
        }
        if !isSame { sidebar.reveal(rel) } // An edit must not open folders that were closed by hand.
        updateHeader()
    }

    /// Notes where the reader is, for going back.
    func rememberPlace() {
        guard let current else { return }
        let here = Place(path: current, line: code.topLine)
        if back.last?.path != here.path || back.last?.line != here.line { back.append(here) }
        if back.count > 200 { back.removeFirst() }
        forward = []
    }

    private static func line(ofPart name: String, in doc: Document) -> Int32? {
        guard case .content(let data) = doc.marking, doc.isProse, let text = SourceText(data: data), text.units.count <= Document.maxHighlightUnits else { return nil }
        var names = HeadingNames()
        return Symbol.list(text, Language.forFile("x.md")!).first { names.name(for: $0.name) == name.lowercased() }?.line
    }

    /// The version a file is compared with, and the one to show if that isn't the file on disk. On any queue. Nothing for a file without changes.
    func versions(_ rel: String, _ done: @escaping (_ earlier: Workspace.Baseline?, _ later: FileContents?) -> Void) {
        guard let workspace, let change = changes[rel] else { done(nil, nil); return } // Opens at once, even while a big folder is being indexed.
        var st = stat()
        if !isOneCommit, stat(workspace.root + "/" + rel, &st) == 0, st.st_size > Document.maxOpenSize { done(nil, nil); return } // Won't be shown anyway.
        if comparison == .lastRead { workspace.baseline(rel) { done($0, nil) }; return }
        let root = workspace.root
        DispatchQueue.global(qos: .userInitiated).async { done(Git.earlier(root: root, change), Git.later(root: root, rel, change)) }
    }

    /// Back to no file, with a hint about what to do.
    func showNothing() {
        generation += 1
        isLoading = false
        current = nil
        workspace?.follow(nil)
        sidebar.reveal(nil)
        notice = nil
        shownChange = nil
        endLineJob()
        showOld(Document())
        code.show(message: "Choose a file on the left, or press ⌘P to find one by name.")
        updateHeader()
    }

    func reload() { if let current { open(current, position: .keep) } }

    // MARK: Header

    func updateHeader() {
        defer { if let notice { status.stringValue = notice } }
        openButton.isHidden = workspace != nil
        tabBar.update(tabs, current: current, changes: changes)
        tabHeight.constant = tabs.isEmpty ? 0 : 30
        tabBar.isHidden = tabs.isEmpty
        let type = current.flatMap(PreviewType.forFile)
        formatButton.isHidden = type?.hasSource != true
        formatButton.title = current.map(isPreviewed) == true ? "Show Source" : type?.action ?? ""
        path.stringValue = current?.visible ?? ""
        path.toolTip = current?.visible
        let hidden = isLoading ? 0 : code.document.text.hiddenCount
        hiddenButton.isHidden = hidden == 0
        hiddenButton.title = "\(hidden.formatted()) hidden \(hidden == 1 ? "character" : "characters")"
        guard let current, let change = changes[current] else {
            if current != nil, case .only(let c) = comparison { status.stringValue = "Not changed in \(c.short). This is the current file" } else { status.stringValue = "" }
            status.toolTip = nil
            markButton.isHidden = true
            return
        }
        var s = Theme.label(change)
        let doc = code.document
        if !isLoading, doc.added + doc.removed > 0 { s += "  +\(doc.added) −\(doc.removed)" }
        else if !isLoading, showChanges, change.kind == .modified, change.movedFrom == nil, doc.hiddenChanges == 0, !doc.rows.isEmpty { s += "  no lines changed" }
        if !isLoading, doc.hiddenChanges > 0 { s += "  \(doc.hiddenChanges.formatted()) whitespace \(doc.hiddenChanges == 1 ? "change" : "changes") hidden" }
        if let i = sidebar.ordered.firstIndex(of: current), sidebar.ordered.count > 1 { s += "  \((i + 1).formatted()) of \(sidebar.ordered.count.formatted())" }
        if comparison != .lastRead { s += "  " + comparisonName }
        status.stringValue = s.visible
        status.toolTip = s.visible
        markButton.isHidden = comparison != .lastRead
        markButton.isEnabled = !isLoading
    }

    /// Shows a short message next to the file name, then puts the usual text back.
    func notify(_ text: String) {
        notice = text.visible
        noticeID += 1
        updateHeader()
        let id = noticeID
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if let self, id == self.noticeID { self.notice = nil; self.updateHeader() } }
    }

    // MARK: Commands

    /// Marks what is on screen as read, and goes on to the next file that isn't.
    @objc func markRead() {
        guard let current, changes[current] != nil, !isLoading, comparison == .lastRead else { return }
        let next = nextUnread(after: current)
        switch code.document.marking {
        case .content(let d): workspace?.markRead(current, shown: d)
        case .deleted: workspace?.markRead(current, shown: nil)
        case .fromDisk: workspace?.markReadFromDisk(current)
        }
        if let next { open(next, position: .firstChange) } else { notify("Everything is read") }
    }
    @objc func markAllRead() { workspace?.markAllRead() }
    @objc func toggleChanges() { showChanges.toggle(); reload() }
    @objc func toggleFollow() { follow.toggle(); lastFollowed = Date() }

    @objc func showFiles() { revealSidebar(tab: 0) }
    @objc func showChanged() { revealSidebar(tab: 1) }
    func revealSidebar(tab: Int) {
        if let side = (window?.contentViewController as? NSSplitViewController)?.splitViewItems.first, side.isCollapsed { side.isCollapsed = false }
        sidebar.showTab(tab)
    }

    @objc func biggerText() { setTextSize(code.fontSize + 1) }
    @objc func smallerText() { setTextSize(code.fontSize - 1) }
    @objc func defaultText() { setTextSize(Settings.fontSize.initial) }
    private func setTextSize(_ size: CGFloat) { Settings.fontSize.value = min(32, max(9, size)) }

    @objc func copyPath() { if let current { copy(current); notify("Path copied") } }
    /// Replaced in tests, so they never open the real browser.
    var openExternally: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Replaced in tests, so they never touch the real clipboard.
    var pasteboard = NSPasteboard.general
    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    @objc func revealInFinder() {
        guard let workspace else { return }
        let url = URL(fileURLWithPath: workspace.root + (current.map { "/" + $0 } ?? ""))
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Whether a menu command applies now. Each group of commands answers for its own, and nil means it isn't one of them.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        for answer in [validateFolding, validateCompare, validateHistory, validateSteps, validateTabs, validatePreviews, validateNavigate, validateReview] { if let ok = answer(item) { return ok } }
        switch item.action {
        case #selector(markRead): return comparison == .lastRead && current.map { changes[$0] != nil } ?? false
        case #selector(markChangeRead): return comparison == .lastRead && current.map { changes[$0] != nil } ?? false
        case #selector(markAllRead): return !unread.isEmpty
        case #selector(toggleChanges): item.state = showChanges ? .on : .off; return true
        case #selector(toggleFollow): item.state = follow ? .on : .off; return workspace != nil
        case #selector(copyPath): return current != nil
        case #selector(revealInFinder): return workspace != nil
        default: return true
        }
    }
}
