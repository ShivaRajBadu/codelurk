import Foundation
@testable import ReaderCore

/// A window without a screen. It does with the text what a real one does, and notes what it is told.
final class PlainWindow: DeskView {
    let desk: Desk
    /// A real window has a bit of room above the first line.
    private static let start = -0.4
    private(set) var top = start
    let height = 20.0
    var page: OpenPage?, isFinding = false, isWriting = false
    private(set) var message = "", said: [String] = [], copied: [String] = [], list: SideList?, trouble: Workspace.Trouble?
    /// The comment that is being written, and who changed a line.
    private(set) var note: AgentNote?, blame: Blame?
    /// The words that searching began with. The inner value is nil if there were none.
    private(set) var typed: String??
    private(set) var folders: [String] = [], revealed: String?, updates = 0, isClosed = false
    /// The files whose changed lines were counted.
    private(set) var counted: [String] = []
    /// All windows hear about a new setting.
    private static var all: [Weak] = []
    private struct Weak { weak var window: PlainWindow? }

    init(_ options: Options = Options()) {
        desk = Desk(options)
        desk.view = self
        Self.all.append(Weak(window: self))
    }

    var screen: Sheet.Screen { Sheet.Screen(top: top, height: height) }
    func pageKind(_ rel: String) -> PageKind? { rel.hasSuffix(".md") ? PageKind(hasSource: true, opensFirst: true, opensInBrowser: false, action: "Show Preview") : nil }
    func renderer(asPage: Bool) -> Renderer? { nil }
    func endFinding() { isFinding = false }
    func show(_ document: Document, at position: Sheet.Position, anchor: Sheet.Anchor?) {
        let sheet = desk.sheet
        var held: Sheet.Held?
        if case .keep = position, document.message == nil { held = sheet.held(for: document, on: screen, anchor: anchor) }
        message = document.message ?? ""
        sheet.show(document)
        sheet.layOut(desk.wraps ? 60 * LineWrap.unit : nil)
        if document.message == nil, let place = sheet.arrival(at: position, height: height, held: held) { go(to: place) } else { scroll(to: top) }
    }
    func show(message text: String) { message = text; desk.sheet.show(Document()); scroll(to: Self.start) }
    func go(to a: Sheet.Arrival) { scroll(to: a.row == 0 && a.offset == 0 ? Self.start : Double(desk.sheet.line(ofRow: a.row)) - a.offset) }
    func scroll(to line: Double) { top = max(Self.start, min(line, Double(desk.sheet.lineCount) - height)) }
    func bring(_ place: Range<Int>) { scroll(to: Double(desk.sheet.line(ofRow: desk.sheet.row(at: place.lowerBound))) - height / 4) }

    func opened(_ root: String) { folders.append(root); message = "" }
    func update() { updates += 1 }
    func updateChanges(_ folders: Set<String>) {}
    func counted(_ rel: String?) { if let rel { counted.append(rel) } else { counted = [] } }
    func updateComparisons() {}
    func reveal(_ rel: String?) { revealed = rel }
    func show(_ new: SideList) { list = new }
    func say(_ why: Workspace.Trouble?) { trouble = why }
    func announce(_ text: String) { said.append(text) }
    func showQuick(isNew: Bool) {}
    func show(_ line: Blame?) { blame = line }
    func typeSearch(_ words: String?) { typed = .some(words); if let words { desk.search.search(words) } }
    func write(_ new: AgentNote) { note = new }
    func keep(_ options: Options) { for w in Self.all { w.window?.desk.apply(options) } }
    func optionsChanged(from old: Options) {}
    func copy(_ text: String) { copied.append(text) }
    func openWindow(_ path: String) { folders.append(path) }
    func closeWindow() { isClosed = true }

    // MARK: For the checks

    /// Opens a folder, and waits until all its files have their copies.
    func open(folder: String, file: String? = nil, remembers: Bool = false) {
        desk.open(folder: folder, thenFile: file, remembers: remembers)
        var isListed = false
        desk.workspace!.files { _, _ in isListed = true }
        until { isListed && !desk.isLoading }
        settle(0.3) // macOS tells of changes from a moment ago, too.
    }
    func open(_ rel: String, _ position: Sheet.Position? = nil) { desk.open(rel, position: position); loaded() }
    func loaded() { until { !desk.isLoading } }
    func perform(_ c: Command) { desk.perform(c); loaded() }
    /// Finds something in the box by a few letters, and takes the first choice.
    func choose(_ words: String, file: StaticString = #fileID, line: Int = #line) {
        until(line: line) { !desk.quick.shown.isEmpty || desk.quick.list.typed != nil }
        desk.quick.find(words)
        check(desk.quick.choose(0, typed: words), "“\(words)” can be chosen")
        loaded()
    }
    /// How many lines changed in a file, as the list of changes says.
    func count(_ rel: String) -> String {
        desk.countLines(rel)
        guard until({ counted.contains(rel) }) else { return "nobody was told" }
        return desk.counts[rel].map { "+\($0.added ?? -1) −\($0.removed ?? -1)" } ?? "not counted"
    }
    /// The choices on screen.
    var choices: [String] { desk.quick.shown.indices.map { desk.quick.row($0).title } }
    /// The file as it shows, without lines that were removed.
    var text: String { desk.sheet.string(ofRows: desk.sheet.rows.indices.filter { desk.sheet.rows[$0].isCurrent }) }
    /// What is selected, and the line with the cursor, counted from 1.
    var selected: String { desk.sheet.string(desk.sheet.selection) }
    var line: Int { Int(desk.sheet.rows[desk.sheet.row(at: desk.sheet.head)].line) + 1 }
    /// Whether a row is on screen.
    func sees(_ row: Int) -> Bool { desk.rowsOnScreen.contains(row) }
    /// The line above the code.
    var about: String { desk.notice ?? desk.about.map(\.text).joined() }
}
