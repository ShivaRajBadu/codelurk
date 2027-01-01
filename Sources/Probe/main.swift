import ReaderCore

// Opens a folder without a window, and shows that the engine works: Probe <folder> [file]
// It uses what a window would use, because scripts/size.sh takes its size for the size of the engine.

guard CommandLine.arguments.count > 1, access(CommandLine.arguments[1], R_OK | X_OK) == 0 else { print("usage: Probe <folder> [file]"); exit(2) }

/// Waits for an answer, which arrives on a queue of its own here.
func wait<T>(_ ask: (@escaping (T) -> Void) -> Void) -> T {
    let isThere = DispatchSemaphore(value: 0)
    var answer: T?
    ask { a in if answer == nil { answer = a; isThere.signal() } }
    isThere.wait()
    return answer!
}
/// Runs something several times, and tells the shortest time.
func best<T>(_ body: () -> T) -> (T, String) {
    var least = Double.infinity, result: T!
    for _ in 0..<5 { let from = DispatchTime.now().uptimeNanoseconds; result = body(); least = min(least, Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6) }
    return (result, "\((least * 100).rounded() / 100) ms")
}

Answers.queue = DispatchQueue(label: "probe")
let folder = Workspace(root: CommandLine.arguments[1]), root = folder.root
folder.start()
let files: [String] = wait { done in folder.files { files, _ in done(files) } }
let compared = Git.compare(root: root, .lastCommit), changes = (try? compared.get().changes) ?? [:]
if case .failure(let problem) = compared { print("\(files.count) files, and git says: \(problem)") } else { print("\(files.count) files, \(changes.count) changed since the last commit") }

// The file that was asked for, or the first changed one, or any.
let asked = CommandLine.arguments.count > 2 ? [CommandLine.arguments[2]] : []
guard let (file, data) = (asked + changes.keys.sorted() + files).lazy.compactMap({ f in FileManager.default.contents(atPath: root + "/" + f).map { (f, $0) } }).first(where: { SourceText(data: $0.1) != nil && ($0.1.count > 0) }),
      let text = SourceText(data: data) else { print("no file to show"); exit(0) }
let language = Language.forFile(file, text: text)
var old = text
if let change = changes[file], case .content(let before) = Git.earlier(root: root, change), let t = SourceText(data: before) { old = t }
let (shown, time) = best { () -> (rows: [Row], colours: [Token], symbols: [Symbol]) in
    (LineDiff.rows(old: old, new: text), language.map { Highlighter.tokens(text, $0) } ?? [], language.map { Symbol.list(text, $0) } ?? [])
}
print("\(HiddenCharacters.safe(file)): \(shown.rows.count) rows, \(shown.rows.filter(\.isChange).count) of them changed, \(shown.colours.count) colours, \(shown.symbols.count) names, \(HiddenCharacters.ranges(text.units).count) hidden characters in \(time)")
for row in shown.rows.prefix(3) where row.isCurrent {
    let line = text.lineRange(Int(row.line))
    print("  \(row.line + 1)  " + shown.colours.filter { line.contains(Int($0.start)) }.map { "\($0.kind) “\(String(decoding: text.units[Int($0.start)..<Int($0.start + $0.length)], as: UTF16.self))”" }.joined(separator: ", "))
}

// What a window would also ask
let word = shown.symbols.first?.name ?? "the"
let found: [SearchMatch] = wait { done in FileSearch().start(root: root, files: files, query: word) { matches, isDone in if isDone { done(matches) } } }
let defined: [SearchMatch] = wait { done in FileSearch().definitions(root: root, files: files, name: word) { matches, isDone in if isDone { done(matches) } } }
print("“\(word)” is on \(found.count) lines and defined in \(defined.count), \(FuzzyIndex(files).search(file).count) paths fit the name of the file")
print("\(Git.commits(root: root)?.count ?? 0) commits, line 1 is from \(Git.blame(root: root, [file], line: 0, of: data)?.commit?.short ?? "no commit")")
if case .found(let link, _, _) = Git.link(root: root, [file], lines: 0...0, of: text) { print(link) }
print("\(MarkdownText(text).lineCount) lines, \(Folding(shown.symbols, text).parts.count) parts to fold, and a note: " + AgentNote(path: file, first: 1, last: 1, code: "", comment: "looks fine", removed: false).text.split(separator: "\n").joined(separator: " "))
folder.stop(wait: true)
