/// What the box for finding something by a few letters offers: files, symbols, commits, commands, or a value to type.
public struct QuickList {
    public struct Row {
        public var title: String
        /// Quieter text after the title.
        public var detail = ""
        /// The detail is always in view, at the end of the row, and a long title is cut instead.
        public var detailAtEnd = false
        public var tip: String?
        /// The file it is about, for the picture in front.
        public var file: String?
    }
    /// Shown while the box is empty. Says what can be found here.
    public var placeholder: String
    /// What typing looks through, one name for each choice.
    public var names: [String] = []
    /// Typing finds whole pieces of text, and the list keeps its order. For lists that are sorted by date.
    var keepsOrder = false
    /// How many matches to show.
    var limit = 50
    /// Rows that are too long lose their middle instead of their end.
    public var cutsMiddle = false
    /// How a choice looks. The second value is true once something was typed, when the list is in order of best match.
    var row: (_ index: Int, _ isFiltered: Bool) -> Row = { _, _ in Row(title: "") }
    var open: (_ index: Int) -> Void = { _ in }
    /// For a value that is typed and not chosen, such as a line number. Returns false if it makes no sense.
    var typed: ((String) -> Bool)?
    /// The box closed, or shows something else.
    var onClose: () -> Void = {}
}

/// What is in that box, and what was typed there.
public final class QuickSearch {
    public private(set) var list = QuickList(placeholder: ""), isOpen = false
    /// The choices on screen, as positions in the list.
    public private(set) var shown: [Int] = []
    private var index = FuzzyIndex([]), words = "", visit = 0
    /// The box opens, has other things in it, or closes because something was chosen.
    var onChange: ((_ isNew: Bool) -> Void)?

    /// Opens the box. A list that takes time to make can follow later, through `update` with the number this returns.
    @discardableResult
    func show(_ new: QuickList) -> Int {
        visit += 1
        list.onClose()
        isOpen = true
        words = ""
        fill(new)
        onChange?(true)
        return visit
    }
    /// Ignored if the box was closed or shows something else by now.
    func update(_ visit: Int, _ new: QuickList) { if visit == self.visit, isOpen { fill(new); onChange?(false) } }

    private func fill(_ new: QuickList) {
        list = new
        index = FuzzyIndex(list.names)
        find(words)
    }
    public func close() {
        if !isOpen { return }
        visit += 1
        isOpen = false
        list.onClose()
        list = QuickList(placeholder: "")
        index = FuzzyIndex([])
        shown = []
    }

    public func find(_ typed: String) {
        words = typed
        if list.keepsOrder {
            let parts = typed.lowercased().split(separator: " ")
            shown = Array(list.names.indices.lazy.filter { [list] i in parts.allSatisfy(list.names[i].lowercased().contains) }.prefix(list.limit))
        } else { shown = index.indices(typed, limit: list.limit) }
    }
    /// How one of the choices on screen looks.
    public func row(_ i: Int) -> QuickList.Row { list.row(shown[i], !words.isEmpty) }

    /// Takes one of the choices on screen, or the value that was typed. Returns false if that makes no sense, and then the box stays open.
    public func choose(_ i: Int, typed words: String) -> Bool {
        if let typed = list.typed {
            guard typed(words.trimmed()) else { return false }
            close()
            onChange?(false)
            return true
        }
        guard shown.indices.contains(i) else { return true }
        let choice = shown[i], open = list.open
        close()
        onChange?(false) // First, since what is chosen may open the box again.
        open(choice)
        return true
    }
}
