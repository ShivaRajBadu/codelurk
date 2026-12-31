import AppKit
import ReaderCore
@testable import ReaderUI

/// How a changed file is shown: marked words, ignored spaces, and hidden lines.
func checkChanges() {
    let before = """
    import os

    def load(path, retries=3):
        \"\"\"Read a file.\"\"\"
        for attempt in range(retries):
            data = read(path)
            if data:
                return data
        return None

    def greet(name):
        message = 'Hello 👩‍👩‍👧 ' + name
        print(message)  # नमस्ते संसार

    TITLE = '红色的花'
    """
    let after = """
    import os

    def load(path, retries=5, wait=0.5):
        \"\"\"Read a file.\"\"\"
        for attempt in range(retries):
            data = fetch(path)
            if data:
                return data
        raise LoadError(path)

    def greet(person):
        message = 'Hello 👩‍👩‍👦 ' + person
        # Written by an agent
        print(message)  # नमस्ते नेपाल

    TITLE = '蓝色的花'
    """
    write("load.py", before + "\n"); openTestFolder()
    write("load.py", after + "\n"); wait(nil) { reader.changes["load.py"] != nil }
    /// The marked words, from top to bottom.
    func words(_ t: CodeTextView, _ color: NSColor) -> [String] {
        var out: [String] = []
        t.textStorage!.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: t.textStorage!.length)) { v, r, _ in if v as? NSColor == color { out.append((t.string as NSString).substring(with: r)) } }
        return out
    }
    openAndWait("load.py")
    let removed = ["3", "read", "name", "👩‍👩‍👧", "name", "संसार", "红"], added = ["5, wait=0.5", "fetch", "person", "👩‍👩‍👦", "person", "नेपाल", "蓝"]
    check(words(text, Theme.removedWord) == removed && words(text, Theme.addedWord) == added, "changed words are marked")
    if words(text, Theme.addedWord) != added || words(text, Theme.removedWord) != removed { print("   got", words(text, Theme.removedWord), words(text, Theme.addedWord)) }
    shot("w1-words"); shot("w1-words-dark", dark: true)
    reader.toggleSideBySide(); wait(nil) { !reader.isLoading }; window.layoutIfNeeded()
    let left = reader.oldCode!.textView
    check(words(left, Theme.removedWord) == removed && words(text, Theme.addedWord) == added, "and side by side")
    let rows = zip(left.string.components(separatedBy: "\n"), text.string.components(separatedBy: "\n"))
    check(rows.contains { $0.contains("print(message)") && $1.contains("print(message)") } && rows.contains { $0.isEmpty && $1.contains("Written by") }, "a changed line sits beside the line it came from")
    shot("w2-sides"); shot("w2-sides-dark", dark: true)
    reader.toggleSideBySide(); wait(nil) { !reader.isLoading }
    closeProject()
}
