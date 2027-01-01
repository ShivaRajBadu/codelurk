import Foundation
import ReaderCore

// Usage: CoreChecks [--list | --<part>...]. Runs every part by default. They don't depend on each other, so scripts/test.sh runs
// several at the same time. --list --timed gives only those with time limits, which run alone. With --elsewhere, the engine's
// answers arrive on another queue than the main one.
let timed: [(name: String, run: () -> Void)] = [("languages-speed", checkLanguageSpeed), ("memory-speed", checkMemorySpeed), ("reading-speed", checkReadingSpeed)]
let parts: [(name: String, run: () -> Void)] = [
    ("core", checkCore), ("texts", checkTexts), ("programs", checkPrograms), ("answers", checkAnswers), ("changes", checkChanges), ("markdown-text", checkMarkdownText), ("watching", checkWatching), ("saving", checkSaving), ("folds", checkFolds), ("reading", checkReading),
    ("languages", checkLanguages), ("partial", checkPartialRead), ("outside", checkOutside), ("kept", checkKept), ("releases", checkReleases), ("memory", { checkMemory(random: CommandLine.arguments.contains("--random")) }),
    ("session", checkSession), ("finding-things", checkFindingThings), ("ways-to-show", checkWaysToShow), ("messages", checkMessages),
] + gitParts + timed

setvbuf(stdout, nil, _IOLBF, 0) // So a crash doesn’t lose what was printed before it.
var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok    \(name)" : "FAIL  \(name)"); if !ok { failures += 1 } }
func finish() -> Never { print(failures == 0 ? "\nAll checks passed" : "\n\(failures) failed"); exit(failures == 0 ? 0 : 1) }
let asked = Set(CommandLine.arguments.dropFirst().filter { $0.hasPrefix("--") && !["--random", "--timed", "--elsewhere"].contains($0) }.map { String($0.dropFirst(2)) })
if asked == ["list"] { for p in CommandLine.arguments.contains("--timed") ? timed : parts { print(p.name) }; exit(0) }
if let wrong = asked.subtracting(parts.map(\.name)).first { print("There is no part called \(wrong)"); exit(2) }
if CommandLine.arguments.contains("--elsewhere") { answerElsewhere() }
for p in parts where asked.isEmpty || asked.contains(p.name) { p.run() }
finish()
