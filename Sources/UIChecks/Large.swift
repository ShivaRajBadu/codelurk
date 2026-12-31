import AppKit
import ReaderCore
@testable import ReaderUI

/// A folder with 20,000 files.
func checkLarge() {
    // Large folder
    let big = dir + "-big"
    for d in 0..<100 {
        try! fm.createDirectory(atPath: big + "/pkg\(d)", withIntermediateDirectories: true)
        for f in 0..<200 { fm.createFile(atPath: big + "/pkg\(d)/file\(f).ts", contents: Data("export const v\(f) = \(d)\n".utf8)) }
    }
    spin(1)
    let t0 = Date(); reader.openFolder(big, thenFile: "pkg1/file1.ts")
    print(String(format: "      20,000 files: window ready %.0f ms", Date().timeIntervalSince(t0) * 1000))
    let shown = wait("file opens during indexing") { !reader.isLoading && !text.rows.isEmpty }
    var bigIndexed = false
    reader.workspace!.files { files, _ in bigIndexed = files.count == 20_000 }
    let took = wait("all 20,000 files indexed", timeout: 60) { bigIndexed }
    print(String(format: "      20,000 files: first file %.0f ms, index %.0f ms", shown, took))
    let bigPane = reader.sidebar.search
    reader.showSearch()
    bigPane.field.stringValue = "v199 = 99"; bigPane.search()
    let searchTime = wait("search 20,000 files") { !bigPane.isSearching }
    print(String(format: "      search 20,000 files: %.0f ms", searchTime))
    check(bigPane.matches.map(\.path) == ["pkg99/file199.ts"], "one exact match in 20,000 files")
    bigPane.field.stringValue = "export"; bigPane.search(); wait(nil) { !bigPane.isSearching }
    check(bigPane.matches.count == FileSearch.maxMatches && bigPane.summary.stringValue.hasPrefix("First 5,000"), "limit explained: \(bigPane.summary.stringValue)")
    reader.showFiles()
    let burst = Date()
    for f in 0..<200 { try! "changed\n".write(toFile: big + "/pkg5/file\(f).ts", atomically: true, encoding: .utf8) }
    wait("200 files edited at once") { reader.changes.count == 200 }
    let burstTime = Date().timeIntervalSince(burst) * 1000
    print(String(format: "      200 edits listed: %.0f ms", burstTime))
    check(burstTime < 1500, "many edits at once stay fast")

    // Switching folders and losing one
    write("README.md", "# Small\n")
    reader.openFolder(dir); reader.openFolder(big); reader.openFolder(dir); spin(1)
    check(bigPane.matches.isEmpty && bigPane.field.stringValue.isEmpty, "search cleared for a new folder")
    check(reader.changes.isEmpty && reader.window!.title.hasPrefix("codelurk-ui"), "switching folders leaves nothing behind")
    openAndWait("README.md")
    try! fm.removeItem(atPath: dir)
    wait("a folder that disappears while it is open is noticed") { reader.news?.card.title.stringValue == "Where did it go?" }
    check(reader.changes.isEmpty && reader.current == "README.md", "nothing in it counts as deleted, and what was on screen stays")
    reader.workspace!.stop(wait: true)
    try? fm.removeItem(atPath: big)
}
