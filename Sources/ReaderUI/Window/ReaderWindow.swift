import AppKit
import ReaderCore

private final class BackgroundView: NSView {
    override func draw(_ dirty: NSRect) { Theme.background.setFill(); dirty.fill() }
}

/// One window, showing one folder. What it does and when is decided by its `Desk`. Here is how that looks on a Mac.
/// The actions of menus, pages instead of code, comments and both versions side by side have files of their own.
final class ReaderWindow: NSWindowController, NSWindowDelegate {
    let desk: Desk, code: CodeView
    let sidebar: Sidebar
    private(set) lazy var quickOpen = QuickOpen(desk.quick)
    var onClose: ((ReaderWindow) -> Void)?
    /// Opens another folder in its own window.
    var onOpenFolder: ((URL) -> Void)?

    // Side by side
    /// The earlier version, made the first time side by side is used.
    var oldCode: CodeView?
    var codeLeading: NSLayoutConstraint!
    var splitConstraints: [NSLayoutConstraint] = []
    var isSyncing = false

    // Boxes beside the code
    private(set) lazy var asking = Asking(self)
    /// Who changed a line.
    var blame: BlamePopover?

    // Around the code
    let tabBar = TabBar()
    private var tabHeight: NSLayoutConstraint!
    private let path = NSTextField(labelWithString: "")
    let split = NSSplitViewController(), activity = ActivityBar()
    private(set) lazy var titleBar = TitleBar(self)
    private(set) lazy var statusBar = StatusBar(self)
    /// What `path` shows: folders, a file and a function.
    private var shownCrumbs: [String] = []
    let status = NSTextField(labelWithString: "")
    /// Says how many characters of the open file can’t be seen, and goes from one to the next.
    let hiddenButton = HandButton(title: "", target: nil, action: nil)
    let formatButton = FlatButton("Show Preview")
    let markButton = FlatButton("Mark as Read", isMain: true)
    /// In place of the code while no file is open.
    let welcome = WelcomeView()

    private(set) var tour: Tour?

    init() {
        desk = Desk(Settings.options)
        code = CodeView(desk.sheet)
        sidebar = Sidebar(desk)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: window)
        desk.view = self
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
        update()
        // The arrow keys go through the files from the start. Without this, macOS may choose the box at the top.
        window.makeFirstResponder(sidebar.outline)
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
        status.maximumNumberOfLines = 1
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
        desk.onUse = { [weak self] in self?.tour?.used($0) }
        code.textView.asking = asking
        for (button, action) in [(markButton, #selector(markRead)), (formatButton, #selector(togglePreview)), (hiddenButton, #selector(goToHidden))] { button.target = self; button.action = action }
        activity.onChoose = { [weak self] tab in
            guard let self else { return }
            // As in other apps, the icon of the list on screen hides it.
            if sidebar.tab == tab, !isSidebarHidden { toggleSidebar(nil) } else if tab == .search { showSearch() } else { show(tab) }
        }
        activity.onGear = { let menu = MainMenu.gear; menu.popUp(positioning: menu.items.last, at: NSPoint(x: $0.bounds.maxX + 6, y: $0.bounds.midY), in: $0) }
        code.onPlace = { [weak self] in self?.updatePlace() }
        tabBar.onSelect = { [weak self] in self?.desk.open($0) }
        tabBar.onKeep = { [weak self] in self?.desk.keep($0) }
        tabBar.onClose = { [weak self] in self?.desk.close($0) }
        code.host.onLink = { [weak self] in self?.follow(link: $0) }
        NotificationCenter.default.addObserver(self, selector: #selector(settingChanged), name: Settings.changed, object: nil)
        code.textView.onNameClick = { [weak self] name, uses in uses ? self?.desk.findUses(of: name) : self?.desk.goToDefinition(of: name) }
        code.gutter.onFold = { [weak self] in self?.desk.toggle($0) }
        code.textView.onGap = { [weak self] in self?.desk.showGap($0) }
        code.textView.onCopy = { [weak self] in self?.copy($0) }
    }

    /// Settings apply to every window at once.
    @objc private func settingChanged(_ n: Notification) {
        if n.object as? String == Settings.codeMap.key { code.updateMap(); updateBars() } else { desk.apply(Settings.options) }
    }

    // In full screen the empty bar would cover ours.
    func windowWillEnterFullScreen(_ n: Notification) { window?.toolbar?.isVisible = false }
    func windowDidExitFullScreen(_ n: Notification) { window?.toolbar?.isVisible = true }
    func windowDidBecomeKey(_ n: Notification) { desk.gitChanged(); asking.findAgents() }

    func windowWillClose(_ n: Notification) {
        desk.close()
        asking.close()
        endTour()
        onClose?(self)
    }

    /// The name under the pointer can be clicked while ⌘ is held, whatever has the keyboard.
    override func flagsChanged(with event: NSEvent) {
        for c in [code, oldCode] { c?.textView.showLink(event) }
        super.flagsChanged(with: event)
    }

    // MARK: Tour

    /// Opens Kevin's practice folder here if the window is free, and otherwise in a window of its own.
    @objc func startTour() {
        if tour != nil { return }
        if desk.workspace != nil { onNewTour?(); return }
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
            if tour?.isOver == false { desk.notify(news.card.title.stringValue); self.news = nil } else { place(news.card) }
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
        desk.workspace?.stop()
        if let tour, tour.folder != path { endTour() }
        desk.open(folder: path, thenFile: file, remembers: !Tour.isPractice(path), wasOpen: wasOpen)
    }

    // MARK: Header

    /// Shows what the desk says around the code.
    func update() {
        let current = desk.current, kind = current.flatMap(pageKind)
        welcome.isHidden = current != nil
        code.isHidden = current == nil
        if current == nil { welcome.update(hasFolder: desk.workspace != nil) }
        tabBar.update(desk)
        tabHeight.constant = desk.tabs.isEmpty ? 0 : TabBar.height
        tabBar.isHidden = desk.tabs.isEmpty
        updateBars()
        updatePlace()
        formatButton.isHidden = kind?.hasSource != true
        formatButton.title = current.map(desk.isPreviewed) == true ? "Show Source" : kind?.action ?? ""
        path.toolTip = current?.visible
        let hidden = desk.hiddenWords
        hiddenButton.isHidden = hidden == nil
        hiddenButton.title = hidden ?? ""
        markButton.isHidden = !desk.can(.markRead)
        markButton.isEnabled = !desk.isLoading
        let about = desk.about, colors: [Desk.Tone: NSColor] = [.quiet: Theme.quietText, .added: Theme.added, .removed: Theme.removed], words = NSMutableAttributedString()
        for (text, tone) in about { words.append(NSAttributedString(string: text, attributes: [.font: status.font!, .foregroundColor: colors[tone]!])) }
        status.toolTip = words.length > 0 ? words.string : nil
        if let notice = desk.notice { status.stringValue = notice } else { status.setSingleLine(words, truncating: .byTruncatingTail) }
    }

    var isSidebarHidden: Bool { split.splitViewItems.first?.isCollapsed ?? true }

    /// The bars around the code.
    func updateBars() {
        let changes = desk.changes.count, hasFolder = desk.workspace != nil
        activity.show(isSidebarHidden ? nil : sidebar.tab, changes: changes)
        titleBar.back.isEnabled = desk.can(.goBack)
        titleBar.forward.isEnabled = desk.can(.goForward)
        titleBar.search.isEnabled = hasFolder
        titleBar.side.isChosen = !isSidebarHidden
        titleBar.split.isChosen = desk.isOn(.toggleSideBySide)
        titleBar.map.isChosen = Settings.codeMap.value
        let branch = (desk.place?.branch ?? desk.place?.commit ?? "").visible
        if window?.subtitle != branch { window?.subtitle = branch }
        statusBar.branch.title = branch.shortened(40)
        statusBar.branch.isHidden = desk.place == nil
        statusBar.changes.title = changes == 0 ? "No changes" : "\(changes.formatted()) changed \(changes == 1 ? "file" : "files")"
        for v in [statusBar.changes, statusBar.live] { v.isHidden = !hasFolder }
        statusBar.live.isChosen = desk.isOn(.toggleFollow)
        statusBar.review.title = desk.review.count == 1 ? "1 comment" : "\(desk.review.count) comments"
        statusBar.review.isHidden = desk.review.isEmpty
    }

    /// Where the reader is in the file: above the code and at the bottom of the window.
    func updatePlace() {
        let w = desk.whereabouts, new = desk.crumbs
        statusBar.place.title = w.line
        statusBar.place.isHidden = w.line.isEmpty
        for (label, text) in [(statusBar.indent, w.indent), (statusBar.ending, w.ending), (statusBar.language, w.language)] { label.stringValue = text; label.isHidden = text.isEmpty }
        if new == shownCrumbs { return }
        shownCrumbs = new
        guard let current = desk.current else { path.stringValue = ""; return }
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

    /// Replaced in tests, so they never open the real browser.
    var openExternally: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Replaced in tests, so they never touch the real clipboard.
    var pasteboard = NSPasteboard.general
}
