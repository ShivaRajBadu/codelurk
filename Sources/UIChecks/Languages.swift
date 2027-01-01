import AppKit
import ReaderCore
@testable import ReaderUI

/// Colours that can be read, hidden characters, and definitions across kinds of files.
func checkLanguages() {
    checkContrast()
    let evil = ["// ordinary first line", "let ad\u{200B}min = \"user\u{202E} \u{2066}// only admins\u{2069} \u{2066}\"", "\tif x\u{200D}y { \u{1B}[31m }", "ok" + String(String.UnicodeScalarView("do it".unicodeScalars.map { UnicodeScalar($0.value + 0xE0000)! })) + " end", "नेपाली क्\u{200D}ष 👨‍👩‍👧 ❤️"] + (0..<200).map { "line \($0)" } + ["last\u{2066}one"]
    write("evil.swift", evil.joined(separator: "\n") + "\n")
    write("fine.swift", "let family = \"👨‍👩‍👧‍👦\"\n")
    write("notes.md", "# Hi\n\nzero\u{200B}width\n")
    write("odd\u{202E}txt.swift", "let a = 1\n")
    write("Panel.vue", "<template>\n  <b @click=\"save()\"/>\n</template>\n<script setup lang=\"ts\">\nimport { twice } from './util'\nfunction save() {\n  return twice('a')\n}\n</script>\n")
    write("util.ts", "export function twice(x: string) {\n  return x + x\n}\n")
    write("use.ts", "save()\n")
    openTestFolder()

    // Shown, with nothing else moved
    openAndWait("evil.swift")
    let real = evil.joined(separator: "\n"), units = Array(real.utf16), hidden = text.text.hidden.map { NSRange($0) }, button = reader.hiddenButton
    check(Array(text.string.utf16) == units && text.text.shown.count == units.count, "the text itself stays as it is")
    let shown = String(decoding: text.text.shown, as: UTF16.self)
    check(shown.contains("let ad▯min = \"user⇄ ⇄// only admins⇄ ⇄\"") && shown.contains("\tif x▯y { ␛[31m }") && shown.contains("क्\u{200D}ष 👨‍👩‍👧 ❤️"), "hidden characters have signs, and ordinary text is left alone")
    check(!button.isHidden && button.title == "13 hidden characters", "the header counts them (\(button.title))")
    var wrong: [String] = []
    for row in 0..<4 {
        let r = text.characters(ofRow: row)
        var i = r.location, last: CGFloat = 0
        while i < NSMaxRange(r) {
            let next = text.sheet.character(from: i, true), place = text.rects(for: NSRange(location: i, length: next - i))
            if place.count != 1 || place[0].width <= 1 { wrong.append("\(row):\(i - r.location) has no width") }
            else if !(i...next).contains(text.index(at: NSPoint(x: place[0].midX, y: place[0].midY))) || place[0].minX < last - 0.1 { wrong.append("\(row):\(i - r.location) is elsewhere") }
            last = place.first?.minX ?? last
            i = next
        }
    }
    check(wrong.isEmpty, "every sign takes room, and a click lands on it, left to right \(wrong)")
    let override = (real as NSString).range(of: "\u{202E}", options: .literal).location
    check(text.sheet.character(from: override, true) == override + 1 && text.sheet.character(from: override + 1, false) == override, "the arrow keys stop at each")
    let tags = hidden.first { $0.length == 10 } ?? hidden[0]
    check(tags.length == 10 && text.sheet.character(from: tags.location, true) == tags.location + 2, "a sign of two halves is one step")

    // Copying and finding use what is really there
    text.setSelectedRange(text.characters(ofRow: 1)); text.copy(nil)
    check(Array(copied().utf16) == Array(evil[1].utf16), "copying gives the real text")
    let i = (real as NSString).range(of: "min =", options: .literal).location
    check(text.sheet.name(at: i) == "ad\u{200B}min", "a name with something hidden is another name")
    check(Sheet.matches(of: "admin", in: text.text.units).map(\.lowerBound) == [(real as NSString).range(of: "admins", options: .literal).location] && Sheet.matches(of: "ad\u{200B}min", in: text.text.units).count == 1 && Sheet.matches(of: "\u{202E}", in: text.text.units).count == 1, "finding looks at the real text")

    // Going from one to the next
    text.setSelectedRange(NSRange(location: 0, length: 0))
    var seen: [NSRange] = []
    for _ in hidden { button.performClick(nil); seen.append(text.selectedRange()) }
    check(seen == hidden && text.visibleRect.intersects(text.rects(for: hidden.last!)[0]), "the button goes through all of them, and scrolls there")
    button.performClick(nil); check(text.selectedRange() == hidden[0], "and starts again")
    func note(_ r: NSRange) -> String { let p = text.rects(for: r)[0]; return text.view(text, stringForToolTip: 0, point: NSPoint(x: p.midX, y: p.midY), userData: nil) }
    check(note(hidden[0]) == "Hidden: zero-width space" && note(NSRange(location: override, length: 1)) == "Hidden: right-to-left override", "the pointer brings up its name")
    check(note(tags).contains("It says: “do it”"), "and what tag characters say")
    text.scroll(.zero); text.setSelectedRange(NSRange(location: 0, length: 0)); shot("hidden"); shot("hidden-dark", dark: true)

    // Wrapping measures the signs
    write("wide.swift", "let a = \"" + String(repeating: "word\u{200B}\u{202E}", count: 300) + "\"\n")
    openAndWait("wide.swift"); Settings.wrapCode.value = true; window.layoutIfNeeded()
    let row = text.characters(ofRow: 0), edge = text.visibleRect.maxX
    check(text.height(ofRow: 0) > text.lineHeight * 5 && text.rects(for: row).allSatisfy { $0.maxX <= edge + 8 }, "wrapped lines with signs stay inside the window")
    Settings.wrapCode.value = false

    // Elsewhere
    openAndWait("fine.swift"); check(button.isHidden, "nothing is said about an ordinary file")
    openAndWait("notes.md"); if !code.isPreviewing { reader.togglePreview(); wait(nil) { !reader.isLoading } }
    check(!button.isHidden && button.title == "1 hidden character", "a preview counts them too"); button.performClick(nil)
    wait("and the button goes to the source") { !reader.isLoading && !code.isPreviewing && code.selectedLines()?.first == 3 }
    let odd = "odd\u{202E}txt.swift"; openAndWait(odd)
    check(reader.current == odd && text.string == "let a = 1" && reader.tabBar.titles.last == "odd⇄txt.swift", "a file name can’t turn itself around, and still opens")
    reader.showQuickOpen(); wait(nil) { reader.quickOpen.results.contains(odd) }
    let rows = (0..<reader.quickOpen.table.numberOfRows).compactMap { (reader.quickOpen.table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? LabelCell)?.textField?.stringValue }
    check(rows.contains { $0.contains("odd⇄txt.swift") } && !rows.contains { $0.contains("\u{202E}") }, "nor in the list of files"); reader.quickOpen.close()

    // The lines of headings are the same in the source and on the formatted page, so links find them in both.
    write("heads.md", "---\ntitle: no\n---\n# One\n\nTwo\n===\n\n## Same\n\n```sh\n# not one\n```\n\n## Same\n\nThree `x`\n---\n\n- item\n\n### Last **bold** ###\n")
    openAndWait("heads.md"); if !code.isPreviewing { reader.togglePreview(); wait(nil) { !reader.isLoading } }
    let source = SourceText(try! String(contentsOfFile: dir + "/heads.md", encoding: .utf8)), inSource = Symbol.list(source, Language.forFile("heads.md")!)
    var a = HeadingNames(), b = HeadingNames()
    let page = (code.preview?.headings ?? []).map { "\(a.name(for: $0.title)) \($0.line)" }, symbols = inSource.map { "\(b.name(for: $0.name)) \($0.line)" }
    check(page.count == 6 && page == symbols, "headings have the same names and lines in the source and on the page \(page) \(symbols)")

    // Definitions
    openAndWait("use.ts"); reader.goToDefinition(of: "save")
    wait("a definition inside a Vue file is found from TypeScript") { reader.current == "Panel.vue" && !reader.isLoading && code.selectedLines()?.first == 6 }
    reader.goToDefinition(of: "twice"); wait("and the other way round") { reader.current == "util.ts" && !reader.isLoading }

    // Pictures of the samples in a folder, for looking at the colours
    if shots != nil, let all = ProcessInfo.processInfo.environment["SAMPLES"] {
        for f in ((try? fm.contentsOfDirectory(atPath: all)) ?? []).sorted() {
            write(f, try! String(contentsOfFile: all + "/" + f, encoding: .utf8)); openAndWait(f)
            if code.isPreviewing { reader.togglePreview(); wait(nil) { !reader.isLoading } }
            shot("lang-" + f); shot("lang-" + f + "-dark", dark: true)
        }
    }
    closeProject()
}

/// How far apart two colours are in brightness, as the web's rules for readable text have it. 4.5 is enough for small text.
private func checkContrast() {
    func mix(_ top: NSColor, over back: [CGFloat]) -> [CGFloat] {
        let c = top.usingColorSpace(.sRGB)!, a = c.alphaComponent
        return zip([c.redComponent, c.greenComponent, c.blueComponent], back).map { $0 * a + $1 * (1 - a) }
    }
    func light(_ c: [CGFloat]) -> CGFloat { let l = c.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }; return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2] }
    var weak: [String] = []
    for look in [NSAppearance.Name.aqua, .darkAqua] {
        NSAppearance(named: look)!.performAsCurrentDrawingAppearance {
            let page = mix(Theme.background, over: [1, 1, 1])
            func test(_ name: String, _ color: NSColor, _ back: [CGFloat]) {
                let a = light(mix(color, over: back)), b = light(back), ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                if ratio < 4.5 { weak.append("\(name) in \(look == .aqua ? "light" : "dark"): \(String(format: "%.2f", ratio))") }
            }
            for (row, back) in [("plain", page), ("added", mix(Theme.addedRow, over: page)), ("removed", mix(Theme.removedRow, over: page))] {
                for kind in TokenKind.allCases { test("\(kind) on \(row)", Theme.color(kind), back) }
                for (i, c) in Theme.brackets.enumerated() { test("bracket \(i + 1) on \(row)", c, back) }
                test("text on \(row)", Theme.text, back)
                test("hidden on \(row)", Theme.hidden, mix(Theme.hiddenBack, over: back))
            }
        }
    }
    check(weak.isEmpty, "all colours can be read on ordinary, added and removed rows \(weak)")
}
