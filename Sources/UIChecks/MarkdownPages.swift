import AppKit
import ReaderCore
@testable import ReaderUI

/// Formatted Markdown.
func checkMarkdown() {
    openProject()
    // Markdown
    write("docs/guide.md", "---\ntitle: x\n---\n# Guide\n\nSome **bold**, *slanted*, `code` and ~~old~~ text.\nSame paragraph.\n\n- one\n- two\n  - inner\n\n1. first\n2. second\n\n> quoted\n\n```ts\nconst a = 1 // note\n```\n\n| Name | Size |\n| --- | --- |\n| a | 1 |\n| b |  |\n\n---\n\n[web](https://example.com) [file](../src/a.ts) [bad](file:///etc/passwd) [out](../../../etc/hosts)\n\n![logo](https://example.com/x.png)\n\n<b>html</b>\n")
    wait(nil) { reader.changes["docs/guide.md"] != nil }
    openAndWait("docs/guide.md"); check(!code.isPreviewing && !reader.formatButton.isHidden, "changed Markdown opens as source, to show the changes")
    reader.markAllRead(); wait(nil) { reader.changes.isEmpty && !reader.isLoading }
    reader.open("docs/guide.md"); wait("read Markdown opens formatted") { !reader.isLoading && code.isPreviewing }
    let page = code.preview!.textView!.string
    check(page.hasPrefix("Guide\n") && page.contains("bold") && !page.contains("**") && !page.contains("title: x") && !page.contains("```"), "Markdown marks are gone")
    check(page.contains("•\tone\n") && page.contains("•\tinner\n") && page.contains("1.\tfirst\n2.\tsecond\n"), "lists")
    check(page.contains("const a = 1 // note\n") && page.contains("Name\nSize\na\n1\n"), "code and tables")
    check(page.contains("[Image: logo]"), "pictures are named, not downloaded")
    let storage = code.preview!.textView!.textStorage!
    check(storage.attribute(.foregroundColor, at: (page as NSString).range(of: "const a").location, effectiveRange: nil) as? NSColor == Theme.color(.keyword), "code blocks are coloured")
    window.layoutIfNeeded()
    check(abs(code.preview!.textView!.frame.width - code.preview!.textView!.enclosingScrollView!.contentSize.width) < 1, "formatted page fits the window")
    shot("13-markdown"); shot("13-markdown-dark", dark: true)
    var opened: [URL] = []; reader.openExternally = { opened.append($0) }
    func followLink(_ word: String) { let i = (page as NSString).range(of: word).location; _ = (code.preview as! FormattedView).textView(code.preview!.textView!, clickedOnLink: storage.attribute(.link, at: i, effectiveRange: nil)!, at: i) }
    followLink("web"); followLink("bad"); followLink("out")
    check(opened.map(\.absoluteString) == ["https://example.com"] && reader.current == "docs/guide.md", "only web links leave the app")
    followLink("file"); wait("link opens a file here") { reader.current == "src/a.ts" && !reader.isLoading && !code.isPreviewing }
    openAndWait("docs/guide.md"); reader.writeNote(); check(reader.status.stringValue.contains("Show Source"), "commenting explains itself")
    reader.togglePreview(); wait("switch to source") { !reader.isLoading && !code.isPreviewing }
    reader.togglePreview(); wait(nil) { !reader.isLoading }; reader.showGoToLine(); reader.quickOpen.field.stringValue = "4"; reader.quickOpen.openSelected()
    wait("go to line shows the source") { !reader.isLoading && !code.isPreviewing && code.selectedLines()?.first == 4 }
    for bad in ["", "#", "|a|\n|-", "```\n", "- \n  - ", "\0", "---\n", "---\n---\n", "[x](", String(repeating: "> ", count: 300) + "x", String(repeating: "- a\n", count: 3000)] { _ = Markdown.render(SourceText(bad), size: 14)?.layOut(width: 500) }
    check(true, "broken Markdown does not crash")
    closeProject()
}
