/// Searching in all files: what is looked for, and what was found so far, by file.
public final class FolderSearch {
    public enum Item { case file(String, Int), match(SearchMatch) }

    /// What is in the field, and what the results are for.
    public private(set) var typed = "", words = ""
    public private(set) var matches: [SearchMatch] = [], items: [Item] = []
    /// What to say above the results.
    public private(set) var summary = "", isSearching = false
    /// Any of these is different. If there are only more results, what is chosen among them stays.
    public var onChange: ((_ isMore: Bool) -> Void)?

    /// Supplies the folder and its files when a search starts.
    private let files: (@escaping (_ root: String, _ files: [String], _ partial: Bool) -> Void) -> Void
    private var job: FileSearch?, request = 0, typing = 0
    /// For names: "id" isn't found in "width", and capitals count.
    private var wholeWord = false

    init(files: @escaping (@escaping (_ root: String, _ files: [String], _ partial: Bool) -> Void) -> Void) { self.files = files }
    deinit { job?.cancel() }

    /// Searches once nothing more was typed for a moment.
    public func type(_ text: String) {
        typed = text
        wholeWord = false
        typing += 1
        let id = typing
        Answers.queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in if let self, id == typing { search() } }
    }
    public func search(_ text: String, wholeWord: Bool = false) {
        typed = text
        self.wholeWord = wholeWord
        search()
    }

    /// Searches for what was typed, without waiting.
    public func search() {
        job?.cancel()
        job = nil
        typing += 1
        request += 1
        let id = request
        words = typed.trimmed()
        guard words.utf8.count >= 2 else {
            isSearching = false
            show([], words.isEmpty ? "" : "Type at least 2 characters.")
            return
        }
        isSearching = true
        summary = "Searching…"
        onChange?(true)
        files { [weak self] root, files, partial in
            guard let self, id == request else { return }
            let job = FileSearch()
            self.job = job
            job.start(root: root, files: files, query: words, wholeWord: wholeWord) { [weak self] found, done in
                guard let self, id == request else { return }
                isSearching = !done
                show(found, Self.describe(found, done: done, partial: partial))
            }
        }
    }

    /// Shows results found elsewhere, such as several definitions of one name.
    public func present(_ found: [SearchMatch], name: String) {
        job?.cancel()
        job = nil
        typing += 1
        request += 1
        isSearching = false
        (typed, words) = (name, name)
        show(found, "\(found.count) definitions of “\(name.visible)”.")
    }

    private static func describe(_ found: [SearchMatch], done: Bool, partial: Bool) -> String {
        let files = Set(found.map(\.path)).count
        let scope = partial ? " This folder is very large, so only the first \(Workspace.maxFiles.forPeople) files are searched." : ""
        if found.isEmpty { return done ? "No matches." + scope : "Searching…" }
        let capped = found.count >= FileSearch.maxMatches ? "First " : ""
        return "\(capped)\(found.count.forPeople) \(found.count == 1 ? "line" : "lines") in \(files.forPeople) \(files == 1 ? "file" : "files")" + (done ? "." : "…") + scope
    }

    private func show(_ found: [SearchMatch], _ text: String) {
        let isMore = found.count >= matches.count && found.first == matches.first
        summary = text
        matches = found
        items = []
        var i = 0
        while i < found.count {
            let end = found[i...].firstIndex { $0.path != found[i].path } ?? found.count
            items.append(.file(found[i].path, end - i))
            items += found[i..<end].map(Item.match)
            i = end
        }
        onChange?(isMore)
    }
}
