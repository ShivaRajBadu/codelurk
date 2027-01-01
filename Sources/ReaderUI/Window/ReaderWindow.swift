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
    var review: [AgentNote] = [] { didSet { if let root = workspace?.root { SavedReviews.set(review, for: root) } } }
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
    let split = NSSplitViewController(), activity = ActivityBar()
    private(set) lazy var titleBar = TitleBar(self)
    private(set) lazy var statusBar = StatusBar(self)
    /// Where the cursor is in the open file, as folders, a file and a function.
    private(set) var crumbs: [String] = []
    let status = NSTextField(labelWithString: "")
    var notice: String?
    private var noticeID = 0, laterNotices: [String] = []
    /// How long a message can be read.
    static var noticeTime = 4.0
    /// Says how many characters of the open file can’t be seen, and goes from one to the next.
    let hiddenButton = NSButton(title: "", target: nil, action: nil)
    let formatButton = FlatButton("Show Preview")
    let markButton = FlatButton("Mark as Read", isMain: true)
    /// In place of the code while no file is open.
    let welcome = WelcomeView()

    // The tour
    enum Use { case nextChange, comment, markRead, typing }
    private(set) var tour: Tour?
    /// Tells the tour, if there is one.
    func used(_ what: Use) { tour?.used(what) }

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: window)
        window.title = "CodeLurk"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Empty. It only makes the title bar as tall as ours.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unifiedCompact
        window.titlebarSeparatorStyle = .none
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
        path.font = .systemFont(ofSize: 12)
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.init(400), for: .horizontal)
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
        // Messages are in the header, so it is in front of the page that shows while no file is open.
        for v in [tabBar, code, welcome, header] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; main.view.addSubview(v) }
        codeLeading = code.leadingAnchor.constraint(equalTo: main.view.leadingAnchor)
        tabHeight = tabBar.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: main.view.topAnchor), tabBar.leadingAnchor.constraint(equalTo: main.view.leadingAnchor), tabBar.trailingAnchor.constraint(equalTo: main.view.trailingAnchor), tabHeight,
            header.topAnchor.constraint(equalTo: tabBar.bottomAnchor), header.heightAnchor.constraint(equalToConstant: 28), header.leadingAnchor.constraint(equalTo: main.view.leadingAnchor), header.trailingAnchor.constraint(equalTo: main.view.trailingAnchor),
            code.topAnchor.constraint(equalTo: header.bottomAnchor), codeLeading, code.trailingAnchor.constraint(equalTo: main.view.trailingAnchor), code.bottomAnchor.constraint(equalTo: main.view.bottomAnchor),
            welcome.topAnchor.constraint(equalTo: main.view.topAnchor), welcome.bottomAnchor.constraint(equalTo: main.view.bottomAnchor), welcome.leadingAnchor.constraint(equalTo: main.view.leadingAnchor), welcome.trailingAnchor.constraint(equalTo: main.view.trailingAnchor),
        ])

        // A plain item, since the usual sidebar brings its own see-through background.
        let side = NSSplitViewItem(viewController: sidebar)
        side.minimumThickness = 200
        side.maximumThickness = 480
        side.canCollapse = true
        side.holdingPriority = .init(260)
        split.addSplitViewItem(side)
        let mainItem = NSSplitViewItem(viewController: main)
        mainItem.minimumThickness = 300
        split.addSplitViewItem(mainItem)
        let root = NSViewController(), all = DropView()
        all.onDrop = { [weak self] in self?.onOpenFolder?($0) }
        all.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        root.view = all
        root.addChild(split)
        for v in [titleBar, activity, split.view, statusBar] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; all.addSubview(v) }
        let titleHeight = titleBar.heightAnchor.constraint(equalToConstant: TitleBar.height)
        titleHeight.priority = .defaultLow
        // In full screen there are no window buttons to leave room for, but the height stays the same.
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: all.topAnchor), titleBar.leadingAnchor.constraint(equalTo: all.leadingAnchor), titleBar.trailingAnchor.constraint(equalTo: all.trailingAnchor), titleHeight, titleBar.bottomAnchor.constraint(greaterThanOrEqualTo: all.safeAreaLayoutGuide.topAnchor), titleBar.heightAnchor.constraint(greaterThanOrEqualToConstant: TitleBar.height),
            activity.topAnchor.constraint(equalTo: titleBar.bottomAnchor), activity.leadingAnchor.constraint(equalTo: all.leadingAnchor), activity.widthAnchor.constraint(equalToConstant: ActivityBar.width), activity.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            split.view.topAnchor.constraint(equalTo: titleBar.bottomAnchor), split.view.leadingAnchor.constraint(equalTo: activity.trailingAnchor), split.view.trailingAnchor.constraint(equalTo: all.trailingAnchor), split.view.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: all.leadingAnchor), statusBar.trailingAnchor.constraint(equalTo: all.trailingAnchor), statusBar.bottomAnchor.constraint(equalTo: all.bottomAnchor), statusBar.heightAnchor.constraint(equalToConstant: StatusBar.height),
        ])
        window.contentViewController = root
        window.setContentSize(NSSize(width: 1100, height: 720))
        window.center()
        all.layoutSubtreeIfNeeded()
        split.splitView.setPosition(270, ofDividerAt: 0)
    }

    private func connect() {
        welcome.openButton.action = #selector(AppDelegate.openFolder)
        welcome.tourButton.target = self
        welcome.tourButton.action = #selector(startTour)
        welcome.onOpen = { [weak self] in self?.onOpenFolder?($0) }
        code.textView.onType = { [weak self] in
            guard let self else { return }
            if self.tour?.isOver != false { self.notify(["Nope. Your AI writes, you lurk.", "Nice try. This is a reading app.", "Not a single key does anything here. Press ⌘E to comment."].randomElement()!) }
            self.used(.typing)
        }
        for (button, action) in [(markButton, #selector(markRead)), (formatButton, #selector(togglePreview)), (hiddenButton, #selector(goToHidden))] { button.target = self; button.action = action }
        activity.onChoose = { [weak self] tab in
            guard let self else { return }
            // As in other apps, the icon of the list on screen hides it.
            if self.sidebar.tab == tab, !self.isSidebarHidden { self.toggleSidebar(nil) } else if tab == 2 { self.showSearch() } else { self.revealSidebar(tab: tab) }
        }
        activity.onGear = { let menu = MainMenu.gear; menu.popUp(positioning: menu.items.last, at: NSPoint(x: $0.bounds.maxX + 6, y: $0.bounds.midY), in: $0) }
        sidebar.onTab = { [weak self] in self?.updateBars() }
        code.onPlace = { [weak self] in self?.updatePlace() }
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
        case Settings.sideBySide.key: reload(); updateBars()
        case Settings.codeMap.key: code.updateMap(); updateBars()
        case Settings.wrapCode.key, Settings.wrapText.key: code.updateWrapping(); oldCode?.updateWrapping()
        default: break
        }
    }

    // In full screen the empty bar would cover ours.
    func windowWillEnterFullScreen(_ n: Notification) { window?.toolbar?.isVisible = false }
    func windowDidExitFullScreen(_ n: Notification) { window?.toolbar?.isVisible = true }
    func windowDidBecomeKey(_ n: Notification) { gitChanged() }

    /// Lets go of everything the window holds, so closing one of several gives its memory back.
    func windowWillClose(_ n: Notification) {
        workspace?.stop()
        definitionJob?.cancel()
        for q in [gitChanges, gitPlace] { q.cancel() }
        generation += 1
        note?.popover.close()
        endLineJob()
        endTour()
        onClose?(self)
    }

    // MARK: Tour

    /// Opens Kevin's practice folder here if the window is free, and otherwise in a window of its own.
    @objc func startTour() {
        if tour != nil { return }
        if workspace != nil { onNewTour?(); return }
        guard let t = Tour(self) else { return }
        news = nil
        tour = t
        t.onEnd = { Settings.sawTour.value = true }
        t.begin()
        place(t.card)
    }
    /// In the corner, above the code.
    private func place(_ card: EyesCard) {
        guard let main = welcome.superview else { return }
        card.translatesAutoresizingMaskIntoConstraints = false
        main.addSubview(card)
        let width = card.widthAnchor.constraint(equalToConstant: 420)
        width.priority = .init(490) // Less than what keeps the window at its size.
        NSLayoutConstraint.activate([width, card.trailingAnchor.constraint(equalTo: main.trailingAnchor, constant: -26), card.bottomAnchor.constraint(equalTo: main.bottomAnchor, constant: -24),
                                     card.leadingAnchor.constraint(greaterThanOrEqualTo: main.leadingAnchor, constant: 10)])
        window?.recalculateKeyViewLoop() // So that Tab gets there.
    }
    /// One at a time, and not while Kevin is talking.
    var news: News? {
        didSet {
            oldValue?.close()
            guard let news else { return }
            if tour?.isOver == false { notify(news.card.title.stringValue); self.news = nil } else { place(news.card) }
        }
    }
    /// The one that says why nothing can be seen of the folder.
    weak var trouble: News?
    var onNewTour: (() -> Void)?
    /// The practice folder goes when nothing shows it any more.
    func endTour() {
        guard let t = tour else { return }
        tour = nil
        t.end()
        t.clean()
    }

    // MARK: Folder

    /// - Parameter wasOpen: The person had it open before, so they may expect to see what changed since then.
    func openFolder(_ path: String, thenFile file: String? = nil, wasOpen: Bool = false) {
        workspace?.stop()
        if let tour, tour.folder != path { endTour() }
        let ws = Workspace(root: path, remembers: !Tour.isPractice(path))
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
        review = SavedReviews.notes(for: ws.root)
        tabs = []
        previewChoice = [:]
        back = []
        forward = []
        lastFollowed = Date()
        window?.title = ws.root.lastComponent.visible
        titleBar.search.title = ws.root.lastComponent.visible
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
        say(nil)
        ws.onTrouble = { [weak self, weak ws] trouble in
            guard let self, let ws, ws === self.workspace else { return }
            self.say(trouble)
        }
        ws.onReturn = { [weak self, weak ws] changed in
            guard let self, let ws, ws === self.workspace, changed > 0 else { return }
            let files = changed == 1 ? "1 changed file" : "\(changed.formatted()) changed files"
            self.endNotice(self.commentsLeft) // They are in here too.
            self.notify("Welcome back. \(files)\(self.review.isEmpty ? "" : " and \(self.comments)") \(changed == 1 && self.review.isEmpty ? "is" : "are") waiting for you", canWait: true)
        }
        ws.onGitChange = { [weak self, weak ws] in if let self, let ws, ws === self.workspace { self.gitChanged() } }
        ws.onEditElsewhere = { [weak self, weak ws] in if let self, let ws, ws === self.workspace, !self.isOneCommit { self.reload() } }
        ws.start { [weak self, weak ws] in
            guard let self, let ws, ws === self.workspace, !ws.isReturn else { return }
            if ws.isInUse { self.notify("Another CodeLurk has this folder open, so I won’t remember what you read here", canWait: true); self.updateCompare() }
            else if wasOpen, ws.isNew { self.notify("I don’t know what you’ve read here before. From now on I remember", canWait: true) }
            // An edit while the folder was still being copied is in the copy too. What was on screen is what was read.
            guard !self.isLoading, !self.isOneCommit, let current = self.current, case .content(let shown) = self.code.document.marking,
                  FileManager.default.contents(atPath: ws.root + "/" + current) != shown else { return }
            ws.markRead(current, shown: shown)
        }
        if let file { open(file) }
        if !review.isEmpty { notify(commentsLeft) }
    }
    private var commentsLeft: String { "\(comments) \(review.count == 1 ? "is" : "are") still here. Press ⇧⌘E to copy" }
    private var comments: String { review.count == 1 ? "1 comment" : "\(review.count) comments" }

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
        welcome.isHidden = current != nil
        code.isHidden = current == nil
        if current == nil { welcome.update(hasFolder: workspace != nil) }
        tabBar.update(tabs, current: current, changes: changes)
        tabHeight.constant = tabs.isEmpty ? 0 : TabBar.height
        updateBars()
        updatePlace()
        tabBar.isHidden = tabs.isEmpty
        let type = current.flatMap(PreviewType.forFile)
        formatButton.isHidden = type?.hasSource != true
        formatButton.title = current.map(isPreviewed) == true ? "Show Source" : type?.action ?? ""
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
        else if !isLoading, showChanges, change.kind == .modified, change.movedFrom == nil, doc.hiddenChanges == 0, !doc.rows.isEmpty { s += doc.isCompared ? "  no lines changed" : "  no earlier version to compare with" }
        if !isLoading, doc.hiddenChanges > 0 { s += "  \(doc.hiddenChanges.formatted()) whitespace \(doc.hiddenChanges == 1 ? "change" : "changes") hidden" }
        if let i = sidebar.ordered.firstIndex(of: current), sidebar.ordered.count > 1 { s += "  \((i + 1).formatted()) of \(sidebar.ordered.count.formatted())" }
        if comparison != .lastRead { s += "  " + comparisonName }
        let words = NSMutableAttributedString(string: s.visible, attributes: [.font: status.font!, .foregroundColor: Theme.quietText])
        if !isLoading, doc.added + doc.removed > 0 {
            for (part, color) in [("+\(doc.added)", Theme.added), ("−\(doc.removed)", Theme.removed)] { let place = (words.string as NSString).range(of: part); if place.location != NSNotFound { words.addAttribute(.foregroundColor, value: color, range: place) } }
        }
        status.setSingleLine(words, truncating: .byTruncatingTail)
        status.toolTip = s.visible
        markButton.isHidden = comparison != .lastRead
        markButton.isEnabled = !isLoading
    }

    var isSidebarHidden: Bool { split.splitViewItems.first?.isCollapsed ?? true }
    @objc func toggleSidebar(_ sender: Any?) {
        split.splitViewItems[0].isCollapsed.toggle()
        updateBars()
    }
    @objc func toggleCodeMap() { Settings.codeMap.value.toggle() }

    /// The bars around the code.
    func updateBars() {
        activity.show(isSidebarHidden ? nil : sidebar.tab, changes: changes.count)
        titleBar.back.isEnabled = !back.isEmpty
        titleBar.forward.isEnabled = !forward.isEmpty
        titleBar.search.isEnabled = workspace != nil
        titleBar.side.isChosen = !isSidebarHidden
        titleBar.split.isChosen = sideBySide
        titleBar.map.isChosen = Settings.codeMap.value
        statusBar.branch.title = (place?.branch ?? place?.commit ?? "").visible.shortened(40)
        statusBar.branch.isHidden = place == nil
        statusBar.changes.title = changes.isEmpty ? "No changes" : "\(changes.count.formatted()) changed \(changes.count == 1 ? "file" : "files")"
        statusBar.changes.isHidden = workspace == nil
        statusBar.live.isHidden = workspace == nil
        statusBar.live.isChosen = follow
    }

    /// Where the reader is in the file: above the code and at the bottom of the window.
    func updatePlace() {
        let doc = code.document, text = code.textView, hasCode = current != nil && !text.rows.isEmpty && !code.isPreviewing
        let row = hasCode ? text.showsCursorLine ? text.row(at: text.head) : text.rowRange(in: code.scroll.contentView.bounds).lowerBound : 0
        let line = hasCode && row < text.rows.count && text.rows[row].isCurrent ? text.rows[row].line : nil
        statusBar.place.isHidden = !hasCode
        statusBar.place.title = !hasCode ? "" : !text.showsCursorLine ? "\(Int(doc.rows.last { $0.isCurrent }?.line ?? 0) + 1) lines" : line.map { "Ln \($0 + 1), Col \(text.head - text.characters(ofRow: row).location + 1)" } ?? "Removed line"
        statusBar.indent.stringValue = !hasCode ? "" : doc.indentation.map { $0.usesTabs ? "Tabs" : "Spaces: \($0.width)" } ?? ""
        statusBar.ending.stringValue = hasCode ? doc.lineEnding ?? "" : ""
        statusBar.language.stringValue = current == nil ? "" : doc.languageName ?? (hasCode ? "Plain text" : "")
        for l in [statusBar.indent, statusBar.ending, statusBar.language] { l.isHidden = l.stringValue.isEmpty }
        let part = isLoading ? nil : line.flatMap { doc.folding?.around($0)?.fold.name.visible.shortened(60) }
        let new = (current?.split(separator: "/").map { String($0).visible } ?? []) + (part.map { [$0] } ?? [])
        if new == crumbs { return }
        crumbs = new
        guard let current else { path.stringValue = ""; return }
        let s = NSMutableAttributedString(), file = current.split(separator: "/").count - 1
        for (i, name) in new.enumerated() {
            if i > 0 { s.append(NSAttributedString(string: "  ›  ", attributes: [.foregroundColor: Theme.quietText, .font: path.font!])) }
            if i == file {
                s.append(FileIcon.inText(FileIcon.file(current)))
                s.append(NSAttributedString(string: " "))
            }
            s.append(NSAttributedString(string: name, attributes: [.foregroundColor: i == file ? Theme.panelText : Theme.quietText, .font: path.font!]))
        }
        path.setSingleLine(s, truncating: .byTruncatingHead)
        path.setAccessibilityLabel(new.joined(separator: ", "))
    }

    /// Shows a short message next to the file name, then puts the usual text back.
    /// - Parameters:
    ///   - canWait: It isn't about something the person just did, so it doesn't push another message away.
    ///   - stays: Until `endNotice`, or until another message comes.
    func notify(_ text: String, canWait: Bool = false, stays: Bool = false) {
        if canWait, notice != nil { laterNotices.append(text); return }
        notice = text.visible
        noticeID += 1
        updateHeader()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        if stays { return }
        let id = noticeID
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.noticeTime) { [weak self] in if let self, id == self.noticeID { self.nextNotice() } }
    }
    private func nextNotice() {
        notice = nil
        updateHeader()
        if !laterNotices.isEmpty { notify(laterNotices.removeFirst()) }
    }
    /// Takes this message away, if it is still there.
    func endNotice(_ text: String) {
        if notice == text || notice == nil { nextNotice() }
    }

    // MARK: Commands

    /// Marks what is on screen as read, and goes on to the next file that isn't.
    @objc func markRead() {
        guard let current, changes[current] != nil, !isLoading, comparison == .lastRead else { return }
        defer { used(.markRead) }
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
    @objc func toggleFollow() { follow.toggle(); lastFollowed = Date(); updateBars() }

    @objc func showFiles() { revealSidebar(tab: 0) }
    @objc func showChanged() { revealSidebar(tab: 1) }
    func revealSidebar(tab: Int) {
        if isSidebarHidden { split.splitViewItems[0].isCollapsed = false }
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
        case #selector(toggleCodeMap): item.state = Settings.codeMap.value ? .on : .off; return true
        case #selector(toggleFollow): item.state = follow ? .on : .off; return workspace != nil
        case #selector(copyPath): return current != nil
        case #selector(revealInFinder): return workspace != nil
        default: return true
        }
    }
}
