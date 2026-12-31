import Foundation

// Usage: UIChecks [--list | --<part>...] [folder for screenshots]. Runs every part by default.
// To add a part, put its function in a new file and list it here.
let parts: [(name: String, run: () -> Void)] = [
    ("text", checkText),
    ("reading", checkReading),
    ("large", checkLarge),
    ("tools", checkTools),
    ("git", checkGitCompare),
    ("commits", checkCommits),
    ("lines", checkLines),
    ("tabs", checkTabs),
    ("sides", checkSides),
    ("markdown", checkMarkdown),
    ("diagrams", checkDiagrams),
    ("formatting", checkFormatting),
    ("shell", checkShell),
    ("previews", checkPreviews),
    ("changes", checkChanges),
    ("habits", checkHabits),
    ("steps", checkSteps),
    ("languages", checkLanguages),
    ("counts", checkChangeList),
    ("parts", checkParts),
]
setvbuf(stdout, nil, _IOLBF, 0) // So a crash doesn’t lose what was printed before it.
if arguments.contains("--list") { for p in parts { print(p.name) } } else {
    _ = window // Made first, so no part counts the time it takes.
    let chosen = parts.filter { arguments.contains("--" + $0.name) }
    for p in chosen.isEmpty ? parts : chosen { p.run() }
    finish()
}
