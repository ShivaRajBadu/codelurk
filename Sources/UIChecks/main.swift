import Foundation

// Usage: UIChecks [--list | --<part>...] [folder for screenshots]. Runs every part by default.
// --list --timed gives only the parts with tight time limits. Other programs would slow those down, so they run alone.
// To add a part, put its function in a new file and list it here.
let parts: [(name: String, run: () -> Void)] = [
    ("welcome", checkWelcome), // First, for it needs a window that never had a file open.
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
    ("readmes", checkReadmes),
    ("shell", checkShell),
    ("previews", checkPreviews),
    ("changes", checkChanges),
    ("habits", checkHabits),
    ("asking", checkAsking),
    ("writing", checkWriting),
    ("sending", checkSending),
    ("steps", checkSteps),
    ("languages", checkLanguages),
    ("counts", checkChangeList),
    ("parts", checkParts),
    ("folding", checkFolding),
    ("doorman", checkDoorman),
    ("look", checkLook),
    ("sizes", checkSizes),
    ("hands", checkHands),
    ("updates", checkUpdates),
    ("signing", checkSigning),
    ("installing", checkInstalling),
    ("return", checkReturn),
    ("starts", checkStarts),
]
let timed: Set = ["text", "large", "steps"]
setvbuf(stdout, nil, _IOLBF, 0) // So a crash doesn’t lose what was printed before it.
// A crash in here is ours to see. Otherwise macOS could open a window about it, in the middle of someone's work.
for s in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE, SIGSYS] { signal(s) { _ in kill(getpid(), SIGKILL) } }
if arguments.contains("--numbers") { takeNumbers(); finish() }
if arguments.contains("--film") { _ = window; takeFilm(dark: arguments.contains("--dark")); finish() } // For the README too.
if arguments.contains("--pictures") { _ = window; takePictures(); finish() } // For the README. Not a check, so it isn’t in the list.
if arguments.contains("--list") { for p in parts where timed.contains(p.name) || !arguments.contains("--timed") { print(p.name) } } else {
    _ = window // Made first, so no part counts the time it takes.
    let chosen = parts.filter { arguments.contains("--" + $0.name) }
    if let wrong = arguments.first(where: { a in a.hasPrefix("--") && a != "--random" && !parts.contains { "--" + $0.name == a } }) { print("There is no part called \(wrong.dropFirst(2))"); exit(2) }
    for p in chosen.isEmpty ? parts : chosen { p.run() }
    finish()
}
