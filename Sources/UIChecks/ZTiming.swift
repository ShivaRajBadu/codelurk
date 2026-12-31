import AppKit
import ReaderCore
@testable import ReaderUI

/// Temporary: times a large Markdown file.
func bigMarkdown(_ bytes: Int) -> String {
    var s = "---\ntitle: big\n---\n", i = 0
    while s.utf8.count < bytes {
        i += 1
        s += "## Section \(i)\n\nSome **bold** words, *slanted* words, `code` and a [link](other.md) in a paragraph that is long enough to wrap over two lines in the window.\n\n- one item\n- another item with `code`\n  - inner item\n\n1. first\n2. second\n\n"
        if i % 3 == 0 { s += "```ts\nconst value\(i) = compute(\(i)) // note\nexport function name\(i)(a: string) { return a }\n```\n\n" }
        if i % 5 == 0 { s += "| Name | Size |\n| --- | --- |\n| a\(i) | 1 |\n| b\(i) | 2 |\n\n> A quote about section \(i).\n\n" }
    }
    return s
}
func checkTiming() {
    openTestFolder()
    for size in [100_000, 950_000] {
        let source = bigMarkdown(size)
        let t = Date(); let page = Markdown.render(source, size: 14); print("render \(source.utf8.count) bytes: \(Int(Date().timeIntervalSince(t) * 1000)) ms, \(page?.length ?? 0) characters")
        write("big\(size).md", source)
        wait(nil) { reader.changes["big\(size).md"] != nil }; reader.markAllRead(); wait(nil) { reader.changes.isEmpty }
        // The longest time the main thread was busy, and the whole time until the page was shown.
        var last = Date(), longest = 0.0, start = Date()
        reader.open("big\(size).md")
        while reader.isLoading, Date().timeIntervalSince(start) < 60 { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.002)); longest = max(longest, Date().timeIntervalSince(last)); last = Date() }
        print("open \(source.utf8.count) bytes: \(Int(Date().timeIntervalSince(start) * 1000)) ms, main thread busy for at most \(Int(longest * 1000)) ms, previewing \(code.isPreviewing)")
        start = Date(); reader.reload(); last = Date(); longest = 0
        while reader.isLoading, Date().timeIntervalSince(start) < 60 { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.002)); longest = max(longest, Date().timeIntervalSince(last)); last = Date() }
        print("reload: \(Int(Date().timeIntervalSince(start) * 1000)) ms, main thread busy for at most \(Int(longest * 1000)) ms")
    }
    closeProject()
}
