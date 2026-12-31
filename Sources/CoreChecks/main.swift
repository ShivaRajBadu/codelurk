import Foundation
import ReaderCore

// Usage: CoreChecks [--list | --<part>...]. Runs every part by default. They don't depend on each other, so scripts/test.sh runs
// several at the same time.
let parts: [(name: String, run: () -> Void)] = [
    ("core", checkCore), ("changes", checkChanges), ("markdown-text", checkMarkdownText), ("watching", checkWatching), ("saving", checkSaving), ("folds", checkFolds),
    ("languages", checkLanguages), ("partial", checkPartialRead), ("releases", checkReleases), ("memory", { checkMemory(random: CommandLine.arguments.contains("--random")) }),
] + gitParts

setvbuf(stdout, nil, _IOLBF, 0) // So a crash doesn’t lose what was printed before it.
var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok    \(name)" : "FAIL  \(name)"); if !ok { failures += 1 } }
func finish() -> Never { print(failures == 0 ? "\nAll checks passed" : "\n\(failures) failed"); exit(failures == 0 ? 0 : 1) }
let asked = Set(CommandLine.arguments.dropFirst().filter { $0.hasPrefix("--") && $0 != "--random" }.map { String($0.dropFirst(2)) })
if asked == ["list"] { for p in parts { print(p.name) }; exit(0) }
if let wrong = asked.subtracting(parts.map(\.name)).first { print("There is no part called \(wrong)"); exit(2) }
for p in parts where asked.isEmpty || asked.contains(p.name) { p.run() }
finish()
