import Foundation
import ReaderCore

/// "function run 2-5", for every symbol.
private func extents(_ code: String, _ file: String) -> String {
    let t = SourceText(code)
    return Symbol.list(t, Language.forFile(file, text: t)!).map { "\($0.kind) \($0.name) \($0.line + 1)-\($0.lastLine + 1)" }.joined(separator: " | ")
}
private func names(_ code: String, _ file: String) -> [String] { Symbol.list(SourceText(code), Language.forFile(file)!).filter(\.isDefinition).map(\.name) }
private func same(_ got: String, _ want: String, _ name: String) { check(got == want, name); if got != want { print("   got", got) } }
/// The code holds these tokens, as "kind:text".
private func has(_ code: String, _ file: String, _ wanted: [String], _ name: String) {
    let t = SourceText(code)
    let got = Highlighter.tokens(t, Language.forFile(file, text: t)!).map { "\($0.kind):" + String(decoding: t.units[Int($0.start)..<Int($0.start + $0.length)], as: UTF16.self) }, missing = wanted.filter { !got.contains($0) }
    check(missing.isEmpty, name)
    if !missing.isEmpty { print("   missing", missing, "in", got) }
}
/// Tokens must be in order, inside a line, and never overlap. Returns what is wrong.
private func fault(_ units: [UInt16], _ l: Language) -> String? {
    let t = SourceText(String(decoding: units, as: UTF16.self))
    var last = 0
    for k in Highlighter.tokens(t, l) {
        let a = Int(k.start), b = a + Int(k.length)
        if a < last || b <= a || b > t.units.count || t.units[a..<b].contains(10) { return "\(k)" }
        last = b
    }
    for s in Symbol.list(t, l) where s.line < 0 || s.lastLine < s.line || Int(s.lastLine) >= t.lineCount { return "\(s)" }
    return nil
}
private func seconds(_ body: () -> Void) -> Double {
    func now() -> Double { var t = timespec(); clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }
    let start = now()
    body()
    return now() - start
}
/// The same on every run, so a failure can be repeated.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state ^ state >> 29 }
}

func checkLanguages() {
    for s in samples {
        has(s.code, s.file, s.tokens, "\(s.file): colours")
        same(extents(s.code, s.file), s.symbols, "\(s.file): symbols and where they end")
    }
    checkRecognising()
    checkTrickyColours()
    checkSymbols()
    checkOddInput()
    checkLanguageSpeed()
    checkHiddenCharacters()
}

private func checkRecognising() {
    let endings = "zig hs ex exs erl clj ml fs scala dart lua r jl pl groovy gradle m mm vb pas nim cr elm purs sol move tf hcl nix bicep graphql proto thrift prisma cue jsonnet ps1 fish bat cmd cmake mk ini properties toml yaml yml json jsonc json5 xml plist tex typ rst adoc org vim el scm rkt asm s wat glsl hlsl wgsl metal cu v sv vhd cob f90 adb sql astro svelte vue pug haml hbs jinja j2 liquid erb ejs cshtml mmd dot feature http diff patch c h cpp cc hpp cs java kt kts swift go rs rb py pyi php js jsx mjs cjs ts tsx mts cts css scss sass less html htm sh bash zsh md mdx"
    let unknown = endings.split(separator: " ").filter { Language.forFile("a." + $0) == nil }
    check(unknown.isEmpty, "every ending is known \(unknown)")
    let files = "Dockerfile Dockerfile.dev Makefile GNUmakefile Gemfile Rakefile Jenkinsfile CMakeLists.txt .zshrc .bashrc .env .env.local .editorconfig .gitignore .dockerignore .gitattributes go.mod Cargo.lock nginx.conf COMMIT_EDITMSG git-rebase-todo page.blade.php"
    check(files.split(separator: " ").allSatisfy { Language.forFile(String($0)) != nil }, "files are known by name")
    func isLike(_ file: String, _ text: String, _ other: String) -> Bool { Language.forFile(file, text: SourceText(text)) === Language.forFile(other) }
    check(isLike("run", "#!/usr/bin/env -S python3 -u\n", "a.py") && isLike("run", "#!/bin/zsh\n", "a.sh") && isLike("run", "#!/usr/local/bin/node\n", "a.js"), "programs without an ending are known by their first line")
    check(Language.forFile("LICENSE", text: SourceText("MIT\n")) == nil, "other files stay plain")
    check(isLike("a.h", "@interface A : NSObject\n@end\n", "a.mm") || isLike("a.h", "@interface A : NSObject\n@end\n", "a.m"), "an Objective-C header")
    check(isLike("a.h", "namespace a {\nclass B {};\n}\n", "a.cpp") && isLike("a.h", "int x(void);\n", "a.c"), "C++ and C headers")
    check(isLike("a.m", "function y = f(x)\n% c\ny = x;\n", "a.m") && !isLike("a.m", "function y = f(x)\n% c\ny = x;\n", "b.mm") && isLike("a.m", "#import \"a.h\"\n", "b.mm"), "MATLAB and Objective-C share an ending")
    var video = Data(count: 188 * 5)
    for i in 0..<video.count { video[i] = i % 188 == 0 ? 0x47 : UInt8(i % 255 + 1) }
    check(SourceText(data: video) == nil && SourceText(data: Data("G\n".utf8)) != nil, "video in a .ts file isn’t text")
    check(Language.areSame("a.vue", "b.ts") && Language.areSame("a.svelte", "b.js") && Language.areSame("a.astro", "b.html") && !Language.areSame("a.vue", "b.py"), "pages and scripts share definitions")
}

private func checkTrickyColours() {
    has("a = b / c / d; x = /[/`'\"]/g.test(y)", "a.js", ["string:/[/`'\"]/g", "function:test"], "a regular expression isn’t division")
    check(!kinds("a = b / c / d", "a.js").contains { $0.hasPrefix("string") }, "nor is division a regular expression")
    has("const a = `x ${b + `n ${1}`} y`; const z = 'q'", "a.ts", ["string:`x ", "string:`n ", "number:1", "string: y`", "string:'q'"], "templates inside templates")
    has("x.replace(/`([^`]+)`/g, '')\nconst after = 1", "a.ts", ["string:/`([^`]+)`/g", "keyword:const"], "a backtick in a regular expression")
    has("<A b=\"c\">Don't {go(1)} <b/></A>\nconst x = 'y'", "a.tsx", ["tag:A", "property:b", "function:go", "keyword:const", "string:'y'"], "an apostrophe in JSX text")
    has("cut -d' ' -f3 | awk -F':' '{print $2}' # c\necho $x", "a.sh", ["string:' '", "string:'{print $2}'", "comment:# c", "variable:$x"], "quotes inside shell words")
    has("var p = `C:\\`\nvar q = 1 // c", "a.go", ["string:`C:\\`", "number:1", "comment:// c"], "a backslash means nothing in a raw Go string")
    has("let s = r#\"a \"b\" \\\"#; let t = 1;", "a.rs", ["string:r#\"a \"b\" \\\"#", "number:1"], "a raw Rust string")
    has("select 'x' escape '\\' from t -- c", "a.sql", ["string:'\\'", "keyword:from", "comment:-- c"], "a backslash in SQL")
    has("```npm install```\n# Title\ntext", "a.md", ["string:```npm install```", "heading:# Title"], "three backticks on one line don’t open a block")
    has("select $a$don't$a$, 1", "a.sql", ["string:$a$don't$a$", "number:1"], "dollar quotes")
    has("x = f\"a {b!r:>{w}} {{c}}\" # d", "a.py", ["string:f\"a ", "comment:# d"], "parts of an f-string")
    has("let s = #\"a \"b\" \\#(c + 1)\"# // d", "a.swift", ["number:1", "comment:// d"], "a raw Swift string")
    has("auto s = R\"x(a )\" b)x\"; int i;", "a.cpp", ["string:R\"x(a )\" b)x\"", "type:int"], "a raw C++ string")
    has("x = <<~SQL\n  don't #{y}\nSQL\nz = 1", "a.rb", ["number:1"], "a Ruby heredoc ends")
    has("fn f<'a>(x: &'a str) -> char { 'b' }", "a.rs", ["variable:'a", "string:'b'"], "lifetimes and characters")
    has("<script lang=\"ts\">\nconst a: number = 1\n</script>\n<style>\n.b { color: red }\n</style>", "a.html", ["keyword:const", "property:color"], "scripts and styles in a page")
    has("run: |\n  if [ -f x ]; then echo 'a'; fi\nnext: 1", "a.yml", ["property:next", "number:1"], "block text in YAML ends")
    has("--- a\n+++ b\n@@ -1 +1 @@\n-old\n+new", "a.patch", ["removed:-old", "added:+new"], "a patch")
}

private func checkSymbols() {
    let titles = "typescript javascript python rust shell bash console ruby golang kotlin csharp c++ objc swift go java sql yaml json html css".split(separator: " ").filter { Language.named(String($0)) == nil }
    check(titles.isEmpty, "blocks of code in Markdown are known by their usual names \(titles)")
    same(extents("Title\n=====\ntext\n\nSub `x`\n---\n\n---\n- item\n---\n## Sub ##\n", "a.md"), "heading Title 1-11 | heading Sub `x` 5-10 | heading Sub 11-11", "underlined headings in Markdown")
    same(extents("import os\nclass A:\n    pass\n", "a.py") + extents("import a.b\nclass A {\n}\n", "a.kt") + extents("import UIKit\nclass A {\n}\n", "a.swift"), "class A 2-3class A 2-3class A 2-3", "the first class after the imports")
    same(extents("import { type User, x } from 'y'\nconst total = items.reduce((a, b) => a + b, 0)\n", "a.ts"), "constant total 2-2", "imports aren’t definitions, and a result isn’t a function")
    same(extents("registerRoutes(app)\ntry {\n  go()\n} catch {}\n", "a.js"), "", "a call before a block isn’t a definition")
    same(extents("struct user;\nstruct user *find(int id);\nstruct user u = {0};\nstruct user { int id; };\n", "a.c"), "struct user 4-4", "mentions of a C type aren’t definitions")
    same(extents("@Composable\nfun Card() {\n    Column(x) {\n        Text(\"a\")\n    }\n}\n", "a.kt"), "function Card 2-6", "calls with a block behind them")
    check(names("def self.import(x) = 1", "a.rb") + names("fun String.toSlug() = 1", "a.kt") + names("function M.setup() end\nM.go = function() end", "a.lua") == ["import", "toSlug", "setup", "go"], "functions that belong to something")
    let page = "<template>\n  <b/>\n</template>\n<script setup lang=\"ts\">\nfunction save() {\n  return 1\n}\n</script>\n"
    same(extents(page, "a.vue"), "function save 5-7", "symbols in a Vue file have the lines of the file")
    same(extents("class A:\n    def f(self):\n        x = '''\nnot indented\n'''\n# comment\n        return x\n\nb = 1\n", "a.py"), "class A 1-7 | function f 2-7", "texts and comments don’t end a Python function")
    same(extents("function f() {\n  const s = '}' // }\n  return `}`\n}\nfunction g() {}\n", "a.js"), "function f 1-4 | function g 5-5", "nor do brackets in them")
    let folder = NSTemporaryDirectory() + "codelurk-languages-\(getpid())"
    try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try! page.write(toFile: folder + "/a.vue", atomically: true, encoding: .utf8)
    try! "create table public.users (id int);\n".write(toFile: folder + "/b.sql", atomically: true, encoding: .utf8)
    for (file, name, line) in [("a.vue", "save", Int32(4)), ("b.sql", "users", 0)] {
        var found: [SearchMatch] = [], isDone = false
        FileSearch().definitions(root: folder, files: [file], name: name) { found = $0; isDone = $1 }
        let limit = Date().addingTimeInterval(10)
        while !isDone, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        check(found.map(\.line) == [line], "a definition in \(file) is found")
    }
    try? FileManager.default.removeItem(atPath: folder)
}

private func checkOddInput() {
    let signs = Array("(){}[]<>\"'`#/\\*$@%:;=-~|&\n\t a0.é!?^".utf16), lock = NSLock()
    var faults: [String] = []
    DispatchQueue.concurrentPerform(iterations: samples.count) { n in
        let s = samples[n], units = Array(s.code.utf16), l = Language.forFile(s.file, text: SourceText(s.code))!
        var dice = Dice(state: UInt64(n))
        func test(_ u: [UInt16], _ how: String) { if let f = fault(u, l) { lock.lock(); faults.append("\(s.file) \(how): \(f)"); lock.unlock() } }
        for k in stride(from: 0, to: units.count, by: max(1, units.count / 30)) { test(Array(units[..<k]), "cut at \(k)") }
        for k in 0..<40 {
            var u = units
            if k % 2 == 0 { for _ in 0..<Int.random(in: 1...12, using: &dice) { u[Int.random(in: 0..<u.count, using: &dice)] = signs.randomElement(using: &dice)! } }
            else {
                let other = Array(samples.randomElement(using: &dice)!.code.utf16), a = Int.random(in: 0..<other.count, using: &dice)
                u.insert(contentsOf: other[a..<min(other.count, a + 60)], at: Int.random(in: 0...u.count, using: &dice))
            }
            test(u, "damaged \(k)")
        }
        test((0..<1500).map { _ in signs.randomElement(using: &dice)! }, "signs")
        test((0..<1500).map { _ in UInt16.random(in: 0...0xFFFF, using: &dice) }, "noise")
        for open in ["(", "{", "[", "`${", "\"\\(", "\"#{", "<a>", "{{", "/*", "if x "] { test(Array(String(repeating: open, count: 1500).utf16), "nested " + open) }
        test([], "empty")
    }
    check(faults.isEmpty, "cut, damaged and nested code of every language gives tokens in order")
    for f in faults.prefix(5) { print("   ", f) }
}

private func checkLanguageSpeed() {
    // A megabyte of one thing must take as long per character as a quarter of it, or at least very little.
    let parts = ["(", "/*", "\"", "`", "<", "#", "{", "'", "a", "${", "<a ", "f(", "a: ", "\n"]
    let files = ["a.ts", "a.tsx", "a.py", "a.c", "a.json", "a.swift", "a.rs", "a.go", "a.rb", "a.sh", "a.php", "a.cs", "a.kt", "a.sql", "a.md", "a.yml", "a.html", "a.vue", "a.scss", "a.pl", "a.hs", "Dockerfile", "Makefile"]
    let lock = NSLock()
    nonisolated(unsafe) var slow: [String] = [], worst = 0.0 // The lock guards them.
    // One thread for each language: threads that share its rules slow each other down in a build without optimisation.
    DispatchQueue.concurrentPerform(iterations: files.count) { n in
        for part in parts { test(files[n], part) }
    }
    func test(_ file: String, _ part: String) {
        let l = Language.forFile(file)!
        func time(_ size: Int) -> Double {
            let t = SourceText(String(repeating: part, count: size / part.utf16.count))
            return seconds { _ = Highlighter.tokens(t, l); _ = Symbol.list(t, l) }
        }
        let small = time(30_000), large = time(120_000)
        lock.lock()
        worst = max(worst, large)
        if large > 0.2, large > small * 9 { slow.append("\(file) \(part.debugDescription): \(Int(small * 1000)) then \(Int(large * 1000)) ms") }
        lock.unlock()
    }
    for (file, part) in [("a.vue", "<b>{{ a }}</b>\n"), ("a.erb", "<%= a %>\n"), ("a.md", "```js\na\n```\n"), ("a.html", "<style>a{b:c}</style>\n")] { test(file, part) }
    check(slow.isEmpty, "unclosed everything takes time in line with its size (at most \(Int(worst * 1000)) ms for 120 KB)")
    for s in slow { print("   ", s) }
    let line = SourceText(String(repeating: "function a(b){return b+1}var c=function(){return'x'};", count: 1_400_000 / 52)), js = Language.forFile("a.js")!
    let one = seconds { _ = Highlighter.tokens(line, js) }, two = seconds { check(Symbol.list(line, js).count > 50_000, "a bundle on one line has symbols") }
    check(one < 4 && two < 8, "a bundle of 1.4 MB on one line: colours \(Int(one * 1000)) ms, symbols \(Int(two * 1000)) ms")
}

private func checkHiddenCharacters() {
    func found(_ s: String) -> Int { let u = Array(s.utf16); return HiddenCharacters.count(u, in: HiddenCharacters.ranges(u)) }
    let bad: [UInt32] = [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069, 0x200E, 0x200F, 0x61C, 0x200B, 0x2060, 0x2061, 0x2064, 0xFEFF, 0xAD, 0x180E, 0x3164, 0xFFA0, 0x115F, 0x1160, 0xE0001, 0xE0041, 0xE007F, 0, 1, 8, 0xB, 0xC, 0x1B, 0x1F, 0x7F, 0x80, 0x85, 0x9F, 0x2028, 0x2029]
    let missed = bad.filter { found("ab" + String(UnicodeScalar($0)!) + "cd") != 1 }
    check(missed.isEmpty, "every hidden character is found \(missed)")
    let fine = ["tab\tand\nline", "👨‍👩‍👧‍👦 ❤️‍🔥 🏳️‍🌈 👩🏽‍💻", "🏴󠁧󠁢󠁥󠁮󠁧󠁿", "क्‍ष नेपाली र्‍य श्री‌मान", "می‌خواهم", "ക്‍", "❤️ ☀︎ 1️⃣ #️⃣ ©️", "葛󠄀", "Ünïcödé 漢字 한글 עברית العربية", "a\u{A0}b"]
    let wrong = fine.filter { found($0) != 0 }
    check(wrong.isEmpty, "ordinary text in many scripts is left alone \(wrong)")
    check(found("a\u{200D}b") == 1 && found("a\u{200C}b") == 1 && found(" \u{200D}") == 1, "joiners between ordinary letters are found")
    check(found("😀\u{FE01}\u{FE02}\u{FE03}") == 2 && found("a" + String(repeating: "\u{E0101}", count: 40)) == 40, "variation selectors in a row are found")
    let smuggled = "ok" + String(String.UnicodeScalarView("run rm".unicodeScalars.map { UnicodeScalar($0.value + 0xE0000)! }))
    let u = Array(smuggled.utf16), r = HiddenCharacters.ranges(u)
    check(r == [NSRange(location: 2, length: 12)] && HiddenCharacters.describe(u[2...]) == "Hidden: tag character (6 times)\nIt says: “run rm”", "tag characters say what they hide")
    let all = Array((bad.map { "a" + String(UnicodeScalar($0)!) }.joined()).utf16), signs = HiddenCharacters.replaced(all, HiddenCharacters.ranges(all))
    check(signs.count == all.count && HiddenCharacters.ranges(signs).isEmpty && !String(decoding: signs, as: UTF16.self).contains("\u{FFFD}"), "signs are as long as what they stand for, and can be seen")
    check(HiddenCharacters.describe([0x202E]) == "Hidden: right-to-left override", "a hidden character has a name")
    check(HiddenCharacters.safe("src/a b.swift") == "src/a b.swift" && HiddenCharacters.safe("नेपाली👩🏽‍💻.txt") == "नेपाली👩🏽‍💻.txt", "ordinary names stay as they are")
    check(HiddenCharacters.safe("a\u{202E}gpj.exe") == "a⇄gpj.exe" && HiddenCharacters.safe("a\nb\t\u{200B}") == "a␊b␉▯", "names can’t hide anything")
    let code = Array(String(repeating: "    let x = value(1) // some text\n", count: 40_000).utf16)
    let ms = seconds { check(HiddenCharacters.ranges(code).isEmpty, "nothing hidden in ordinary code") } * 1000
    print(String(format: "      looking for hidden characters in 1.3 MB: %.1f ms", ms))
    // Against a slow and obvious way, for the ones that are always hidden
    let always = Set(bad), pool = bad + [0x61, 0x20, 0x0A, 0x4E00, 0x1F600, 0x915]
    var dice = Dice(state: 7), differs = false
    for _ in 0..<300 {
        let s = (0..<40).map { _ in UnicodeScalar(pool.randomElement(using: &dice)!)! }, text = String(String.UnicodeScalarView(s))
        if found(text) != s.filter({ always.contains($0.value) }).count { differs = true }
    }
    check(!differs, "the quick search finds as many as looking at each character")
}
