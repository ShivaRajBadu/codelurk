/// The decisions of one window: which folder, file and version are open, what has changed, and what each command does. It
/// knows nothing of views, fonts and keys, so the rules are the same on every system.
///
/// Only for the queue that answers arrive on. Each group of commands has a file of its own beside this one.
public final class Desk {
    public weak var view: DeskView?
    /// The text in front of the reader.
    public let sheet = Sheet()
    public private(set) var options: Options
    public private(set) var workspace: Workspace?
    var root: String? { workspace?.root }

    // What is open
    public internal(set) var current: String?
    /// The file whose text is on screen. The one that is open may still be loading.
    var onScreen: String?
    /// What is on screen isn't the open file yet, or not its newest version.
    public private(set) var isLoading = false
    var generation = 0
    private var loadingPosition: Sheet.Position?
    /// Where a line should be after the next reload, instead of what is at the top now.
    var nextAnchor: Sheet.Anchor?
    public internal(set) var tabs: [Tab] = []
    struct Place { let path: String; let line: Int32 }
    var back: [Place] = [], forward: [Place] = []
    /// Files switched by hand between their page and their source.
    public var previewChoice: [String: Bool] = [:]

    // What has changed
    /// Changes since whatever is being compared with.
    public internal(set) var changes: [String: Change] = [:]
    public internal(set) var list = ChangeList()
    public internal(set) var counts: [String: LineCount] = [:]
    /// Changes since each file was last read, kept while comparing with something else.
    public internal(set) var unread: [String: Change] = [:]
    /// The change of the open file when it was loaded, and the unread one.
    public internal(set) var shownChange: Change?
    private(set) var shownUnread: Change?
    /// Unchanged lines of the open file that were asked for, while only the changed parts show.
    var shownParts: [ClosedRange<Int32>] = []
    /// What is collapsed in each file.
    var folds: [String: Set<Fold>] = [:]
    public internal(set) var showsChanges = true
    /// Opens whatever is being edited.
    public internal(set) var follows = false
    var lastFollowed = Date.distantPast
    let lineCounter = LineCounter()

    // What it is compared with
    /// What `changes` are since, and what was asked for, which differs while git is still looking.
    public internal(set) var comparison = Comparison.lastRead, wanted = Comparison.lastRead
    var difference: Git.Difference?
    var gitProblem: Git.Problem?
    /// A quiet word about the list of changes.
    public internal(set) var compareRemark = ""
    /// Opened as soon as the comparison is ready.
    var fileToOpen: (path: String, position: Sheet.Position)?
    let gitChanges = GitQuestion(), gitPlace = GitQuestion()
    public var isCheckingGit: Bool { gitChanges.isWaiting }
    /// The branch, and what it can be compared with. Nil without a repository.
    public internal(set) var place: Git.Place?

    // Questions about the open file, comments and messages
    /// Looks up who changed a line, or makes a link.
    public internal(set) var lineJob: Git.Job?
    var definitionJob: FileSearch?
    public let quick = QuickSearch()
    public private(set) lazy var search = FolderSearch { [weak self] use in
        guard let ws = self?.workspace else { return }
        ws.files { files, partial in use(ws.root, files, partial) }
    }
    var remembers = true
    /// Comments that weren't copied yet.
    public internal(set) var review: [AgentNote] = [] { didSet { if remembers, let root { SavedReviews.set(review, for: root) } } }
    /// A short message in place of what the header usually says.
    public internal(set) var notice: String?
    var noticeID = 0, laterNotices: [String] = []

    /// Things that somebody may be waiting for the person to do.
    public enum Use { case nextChange, comment, markRead, typing }
    public var onUse: ((Use) -> Void)?

    public init(_ options: Options = Options()) {
        self.options = options
        quick.onChange = { [weak self] in self?.view?.showQuick(isNew: $0) }
    }

    /// The person chose another way to show code, here or in another window.
    public func apply(_ new: Options) {
        let old = options
        if new == old { return }
        options = new
        view?.optionsChanged(from: old)
        if new.ignoresSpaces != old.ignoresSpaces { forgetCounts() }
        if new.onlyChanges != old.onlyChanges { shownParts = [] }
        if (new.ignoresSpaces, new.onlyChanges, new.sideBySide, new.textSize) != (old.ignoresSpaces, old.onlyChanges, old.sideBySide, old.textSize) { reload() }
        view?.update()
    }
    func choose(_ change: (inout Options) -> Void) {
        var new = options
        change(&new)
        if new != options { view?.keep(new) }
    }

    /// Lets go of everything, so closing one of several windows gives its memory back.
    public func close() {
        workspace?.stop()
        definitionJob?.cancel()
        for q in [gitChanges, gitPlace] { q.cancel() }
        generation += 1
        endLineJob()
    }

    // MARK: Folder

    /// - Parameters:
    ///   - remembers: Whether to know next time what was read this time.
    ///   - wasOpen: The person had it open before, so they may expect to see what changed since then.
    public func open(folder path: String, thenFile file: String? = nil, remembers: Bool = true, wasOpen: Bool = false) {
        workspace?.stop()
        let ws = Workspace(root: path, remembers: remembers)
        workspace = ws
        self.remembers = remembers
        (changes, unread, current) = ([:], [:], nil)
        compare(with: .lastRead)
        place = nil
        gitPlace.cancel()
        definitionJob?.cancel()
        review = remembers ? SavedReviews.notes(for: ws.root) : []
        (tabs, previewChoice, folds, back, forward) = ([], [:], [:], [], [])
        lastFollowed = Date()
        view?.opened(ws.root)
        search.search("")
        showNothing()
        view?.updateComparisons()
        gitChanged()
        ws.onChange = { [weak self, weak ws] changes, folders in if let self, isOpen(ws) { received(changes, folders) } }
        view?.say(nil)
        ws.onTrouble = { [weak self, weak ws] trouble in if let self, isOpen(ws) { view?.say(trouble) } }
        ws.onReturn = { [weak self, weak ws] changed in if let self, isOpen(ws), changed > 0 { welcomeBack(changed) } }
        ws.onGitChange = { [weak self, weak ws] in if let self, isOpen(ws) { gitChanged() } }
        ws.onEditElsewhere = { [weak self, weak ws] in if let self, isOpen(ws), !isOneCommit { reload() } }
        ws.start { [weak self, weak ws] in if let self, let ws, isOpen(ws) { isReady(ws, wasOpen: wasOpen) } }
        if let file { open(file) }
        if !review.isEmpty { notify(commentsLeft) }
    }
    private func isOpen(_ ws: Workspace?) -> Bool { ws != nil && ws === workspace }
    /// Every file has its copy now, so from here on all changes are known.
    private func isReady(_ ws: Workspace, wasOpen: Bool) {
        if ws.isReturn { return }
        if ws.isInUse { notify("Another CodeLurk has this folder open, so I won’t remember what you read here", canWait: true); view?.updateComparisons() }
        else if wasOpen, ws.isNew { notify("I don’t know what you’ve read here before. From now on I remember", canWait: true) }
        // An edit while the folder was still being copied is in the copy too. What was on screen is what was read.
        guard !isLoading, !isOneCommit, let current, case .content(let shown) = sheet.document.marking, FileManager.default.contents(atPath: ws.root + "/" + current) != shown else { return }
        ws.markRead(current, shown: shown)
    }
    private func welcomeBack(_ changed: Int) {
        let files = changed == 1 ? "1 changed file" : "\(changed.forPeople) changed files"
        endNotice(commentsLeft) // They are in here too.
        notify("Welcome back. \(files)\(review.isEmpty ? "" : " and \(comments)") \(changed == 1 && review.isEmpty ? "is" : "are") waiting for you", canWait: true)
    }
    private var commentsLeft: String { "\(comments) \(review.count == 1 ? "is" : "are") still here. Press \(Keys.copyReview) to copy" }
    private var comments: String { review.count == 1 ? "1 comment" : "\(review.count) comments" }

    private func received(_ new: [String: Change], _ folders: Set<String>) {
        if let page = view?.page { page.filesChanged(Set(new.keys).union(unread.keys).filter { new[$0] != unread[$0] && $0 != current }) }
        unread = new
        if comparison == .lastRead { changes = new }
        listChanges(folders)
        if !isOneCommit { refreshGit() }
        if comparison == .lastRead { followMoves() }
        if follows, view?.isWriting != true, !isOneCommit, let newest = new.filter({ $0.value.kind != .deleted }).max(by: { $0.value.date < $1.value.date }), newest.value.date > lastFollowed {
            lastFollowed = newest.value.date
            open(newest.key, position: .firstChange)
            return
        }
        if let current, changes[current] != shownChange { open(current, position: .keep) }
        view?.update()
    }

    // MARK: File

    public func open(_ rel: String, position requested: Sheet.Position? = nil, remember: Bool = true) {
        guard let workspace else { return }
        let change = changes[rel]
        let tab = tabs.first { $0.path == rel && $0.wasLeft }, isSame = rel == current
        // Back where you were, unless it has changed since.
        let usual: Sheet.Position = change?.kind == .modified && tab?.seen != change ? .firstChange : tab.map { .restore(line: $0.line) } ?? .top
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
        let id = generation, asPage = isPreviewed(rel)
        var request = DocumentRequest(root: workspace.root, rel: rel)
        request.change = change
        request.showChanges = showsChanges
        request.sideBySide = options.sideBySide
        request.ignoreSpaces = options.ignoresSpaces
        request.onlyChanges = options.onlyChanges
        request.parts = shownParts
        request.folds = folds[rel] ?? []
        switch position {
        case .match(let line, _), .restore(let line): request.wanted = line
        case .part: request.parts = [0 ... .max]; request.folds = []
        default: break
        }
        if view?.isFinding == true { request.parts = [0 ... .max]; request.folds = [] } // A search that goes on must see the whole file.
        if isSame, case .content(let d) = sheet.document.marking { request.shown = d }
        request.renderer = view?.renderer(asPage: asPage)
        versions(rel) { [weak self] earlier, later in
            request.earlier = earlier
            request.later = later
            DispatchQueue.global(qos: .userInitiated).async {
                let doc = Document.load(request)
                // A link to a heading of a file that opens as source.
                var target = position
                if case .part(let name) = target, doc.page == nil, let line = Self.line(ofPart: name, in: doc) { target = .match(line: line, text: "") }
                Answers.queue.async {
                    // A newer request replaces this one, so fast clicking never shows the wrong file.
                    guard let self, id == self.generation else { return }
                    self.isLoading = false
                    self.onScreen = rel
                    self.shownParts = doc.parts
                    self.folds[rel] = doc.folds.isEmpty ? nil : doc.folds
                    self.view?.show(doc, at: target, anchor: self.nextAnchor)
                    self.nextAnchor = nil
                    self.view?.update()
                }
            }
        }
        if !isSame { view?.reveal(rel) } // An edit must not open folders that were closed by hand.
        view?.update()
    }
    public func reload() { if let current { open(current, position: .keep) } }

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
    public func showNothing() {
        generation += 1
        isLoading = false
        current = nil
        workspace?.follow(nil)
        view?.reveal(nil)
        notice = nil
        shownChange = nil
        endLineJob()
        view?.show(message: "Choose a file on the left, or press \(Keys.showQuickOpen) to find one by name.")
        view?.update()
    }

    // MARK: What shows

    var screen: Sheet.Screen { view?.screen ?? Sheet.Screen(top: 0, height: 0) }
    public var rowsOnScreen: Range<Int> { sheet.rows(on: screen) }
    public var isPage: Bool { view?.page != nil }
    /// Whether there are lines of code to do something with.
    public var hasCode: Bool { current != nil && !sheet.rows.isEmpty && !isPage }
    /// The first line of the file on screen.
    var topLine: Int32 { view?.page?.topLine.map(Int32.init) ?? sheet.anchor(on: screen)?.line ?? 0 }

    public func isPreviewed(_ rel: String) -> Bool {
        guard let kind = view?.pageKind(rel) else { return false }
        if !kind.hasSource { return true }
        // With changes to check, the source comes first.
        return previewChoice[rel] ?? (kind.opensFirst && (changes[rel] == nil || !showsChanges))
    }
    func togglePreview() {
        guard let current, view?.pageKind(current)?.hasSource == true else { return }
        previewChoice[current] = !isPreviewed(current)
        reload()
    }
    /// A search in the open file must not miss lines that are left out without saying so.
    public func showWholeFile() {
        guard let current, !sheet.document.gaps.isEmpty, !isPage else { return }
        shownParts = [0 ... .max]
        folds[current] = nil
        reload()
    }
}
