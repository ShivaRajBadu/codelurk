/// What the decisions of a window need from the window itself. Only ever called on the queue that answers arrive on.
public protocol DeskView: AnyObject {
    // MARK: The open file

    /// The part of the code that is on screen.
    var screen: Sheet.Screen { get }
    /// What covers the code while the file shows as a page.
    var page: OpenPage? { get }
    /// How this window can show a kind of file other than as its source. Nil if it can't.
    func pageKind(_ rel: String) -> PageKind?
    func renderer(asPage: Bool) -> Renderer?
    /// Somebody is looking for words in the open file.
    var isFinding: Bool { get }
    /// Somebody is writing a comment about the open file.
    var isWriting: Bool { get }
    func endFinding()

    /// A file was loaded, or a new version of the one that is open. The window hands it to the sheet when it is ready for it.
    /// - Parameter anchor: A line that stays at a certain height, for a position that keeps its place.
    func show(_ document: Document, at position: Sheet.Position, anchor: Sheet.Anchor?)
    /// No file is open. The sheet gets an empty document.
    func show(message: String)
    /// Scrolls to a place in the text that is shown already, and points it out.
    func go(to place: Sheet.Arrival)
    /// Brings a place that is selected now on screen, with some room around it unless it is there already. Points it out,
    /// and gives the text the keyboard.
    func bring(_ place: Range<Int>)

    // MARK: Around it

    /// Another folder is open. Nothing is known about its files yet.
    func opened(_ root: String)
    /// Something else is true of what is around the code: names, numbers, tabs, messages, or what can be done.
    func update()
    /// The list of changes is another, and so may be what is inside these folders.
    func updateChanges(_ folders: Set<String>)
    /// The lines that changed in a file were counted. Without a file, all numbers are out of date.
    func counted(_ rel: String?)
    /// What can be compared with is different, or what the list of changes says when it is empty.
    func updateComparisons()
    /// Shows in all lists which file is open. Folders around it open.
    func reveal(_ rel: String?)
    func show(_ list: SideList)
    /// Why nothing can be seen of the folder. Nil when that is over.
    func say(_ trouble: Workspace.Trouble?)
    /// Reads a message out to people who can't see it.
    func announce(_ text: String)
    /// The box for finding something by a few letters opens, has other things in it, or closes, as its `isOpen` says.
    func showQuick(isNew: Bool)
    /// Who changed a line last. Nil closes that box.
    func show(_ blame: Blame?)
    /// Puts the cursor where words to search for in all files are typed, with these in it if there are any.
    func typeSearch(_ words: String?)
    /// Opens a box for a comment, which still has no words.
    func write(_ note: AgentNote)

    // MARK: The system

    /// Keeps what the person chose, and tells every window.
    func keep(_ options: Options)
    /// The way to show code is another now.
    func optionsChanged(from old: Options)
    func copy(_ text: String)
    /// Opens another folder in a window of its own.
    func openWindow(_ path: String)
    func closeWindow()
}

/// How the person likes to see code, in every window.
public struct Options: Equatable {
    /// Lines that differ only in spaces and tabs count as unchanged.
    public var ignoresSpaces = false
    /// Leave out unchanged lines far from any change.
    public var onlyChanges = false
    public var sideBySide = false
    public var wrapsCode = false, wrapsText = true
    public var textSize = 13.0
    public static let textSizes = 9.0...32
    public init() {}
}

/// The lists beside the code.
public enum SideList: Int { case files, changes, search }

/// How a window can show a kind of file other than as its source.
public struct PageKind {
    /// False for files that aren't text, which have nothing else to show.
    public let hasSource: Bool
    /// Open the page straight away. Changed files still open as source, to show what changed.
    public let opensFirst: Bool
    public let opensInBrowser: Bool
    /// The button that leaves the source.
    public let action: String
    public init(hasSource: Bool, opensFirst: Bool, opensInBrowser: Bool, action: String) {
        (self.hasSource, self.opensFirst, self.opensInBrowser, self.action) = (hasSource, opensFirst, opensInBrowser, action)
    }
}

/// A file that shows as a page, with its source below it.
public protocol OpenPage {
    /// The first line of the file on screen, counted from 0, for pages that know which line is where.
    var topLine: Int? { get }
    /// Scrolls to a line of the file, and marks it if the reader asked for it. Returns false if this page can’t.
    func show(line: Int, isJump: Bool) -> Bool
    var headings: [Heading]? { get }
    /// These files changed, and the page may be using them.
    func filesChanged(_ names: Set<String>)
}
public struct Heading {
    public let title: String, level: Int, line: Int
    public init(title: String, level: Int, line: Int) { (self.title, self.level, self.line) = (title, level, line) }
}
