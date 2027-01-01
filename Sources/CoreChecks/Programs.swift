import Foundation
@testable import ReaderCore

/// Starting other programs. Most of these are a line of shell script.
func checkPrograms() {
    let folder = NSTemporaryDirectory() + "codelurk-programs-\(getpid())"
    try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: folder) }
    func run(_ script: String, _ arguments: [String] = [], input: Data? = nil, most: Int = .max, limit: Double = 20, isCancelled: () -> Bool = { false }) -> String? {
        Program.run("/bin/sh", ["-c", script, "sh"] + arguments, input: input, most: most, until: .now() + limit, isCancelled: isCancelled).map { String(decoding: $0, as: UTF8.self) }
    }
    func seconds(_ body: () -> Void) -> Double { let start = awake; body(); return awake - start }

    // What it gets, and what it answers
    let words = ["", "a b", "-n", "it's \"quoted\" $HOME `x`", "two\nlines", "नेपाल 👀", "*"], numbers = Data((0..<700_000).map { "\($0)\n" }.joined().utf8)
    check(run(#"printf '%s|' "$@""#, words) == words.map { $0 + "|" }.joined(), "arguments arrive as they are")
    check(Program.run("/usr/bin/env", [], environment: ["A": "1 2", "नेपाल": "x"]).map { Set(String(decoding: $0, as: UTF8.self).split(separator: "\n")) } == ["A=1 2", "नेपाल=x"], "so do settings, and there are no others")
    check(Program.run("/bin/pwd", []) == Data("/\n".utf8), "it works in no folder of anybody")
    check(Program.run("/bin/cat", [], input: numbers) == numbers, "5 MB go in and come out again")
    check(run("dd bs=1 count=20000 >/dev/null 2>&1; head -c 300000 /dev/zero; cat", input: numbers)?.utf8.count == numbers.count + 280_000, "even if it only reads on when what it says is taken")
    check(Program.run("/bin/cat", [], input: Data()) == Data() && Program.run("/bin/cat", []) == Data(), "without input there is nothing to wait for")
    check(run("exec 0<&-; echo done", input: numbers) == "done\n" && run("head -c 5", input: numbers) == "0\n1\n2", "one that stops reading early is no trouble")

    // How it ends
    check(run("echo x; exit 3") == nil && run("echo x; kill -9 $$") == nil, "one that fails or crashes has no answer")
    check(Program.run(folder + "/none", []) == nil && Program.run(folder, []) == nil && Program.run("/etc/hosts", []) == nil, "nor has one that isn't there, or is no program")
    check(run("echo x; exec 1>&-; sleep 0.3") == "x\n" && run("echo x; exec 1>&-; sleep 0.3; exit 3") == nil, "after its last word it may go on, and it still counts how it ends")
    let usually = (0..<21).map { _ in seconds { _ = run("exec 1>&-; i=0; while [ $i -lt 99 ]; do i=$((i+1)); done") } }.sorted()[10]
    check(usually < 0.03, "the main thread gets its answer at once (\(Int(usually * 1e6)) µs)")

    // When it is stopped
    var answer: String? = "", took = seconds { answer = run("sleep 60", limit: 0.3) }
    check(answer == nil && took >= 0.3 && took < 5, "one that takes too long is stopped")
    took = seconds { answer = run("yes", most: 1_000_000) }
    check(answer == nil && took < 10 && run("printf 12345", most: 5) == "12345" && run("printf 123456", most: 5) == nil, "and one that prints too much")
    let start = awake
    took = seconds { answer = run("sleep 60", isCancelled: { awake > start + 0.2 }) }
    check(answer == nil && took < 5 && run("echo x", isCancelled: { true }) == nil, "and one that nobody wants any more")

    /// A pipe that says whether anybody still has it open, which goes for all that a program started.
    let pipe = folder + "/pipe"
    mkfifo(pipe, 0o600)
    let end = open(pipe, O_RDONLY | O_NONBLOCK)
    defer { close(end) }
    func isHeld() -> Bool { var c: UInt8 = 0; return read(end, &c, 1) < 0 }
    for (script, name) in [("sleep 60 & sleep 60 & wait", "what it started"), ("(/bin/sh -c 'sleep 60 & wait; :' & wait) & wait", "what that started"),
                           ("trap '' TERM HUP INT; (while :; do sleep 0.1; done) & while :; do sleep 0.1; done", "even if they don't listen"), ("sleep 60 & exit 0", "or the first one has long ended")] {
        var since: Double?
        answer = run("exec 3>\"$1\"; " + script, [pipe], isCancelled: { if since == nil, isHeld() { since = awake }; return since.map { awake > $0 + 0.3 } ?? false })
        check(answer == nil && since != nil && until { !isHeld() }, "all of it ends: \(name)")
    }

    // What it must not get
    let ours = (0..<5).map { _ in open("/etc/hosts", O_RDONLY) } + [dup2(end, 200)]
    check(run("i=3; while [ $i -lt 256 ]; do [ -e /dev/fd/$i ] && printf \"$i \"; i=$((i+1)); done; exit 0") == "", "no open file of the app is passed on")
    ours.forEach { close($0) }
    func leaks() -> Set<Int32> { Set((3..<256).filter { let how = fcntl($0, F_GETFD); return how >= 0 && how & FD_CLOEXEC == 0 }) }
    let before = leaks()
    var during = before
    _ = run("cat", input: numbers, isCancelled: { during.formUnion(leaks()); return false })
    check(during == before, "nor its pipes, if something else in the app starts a program meanwhile")
    let ignored = [SIGPIPE, SIGHUP, SIGUSR1].map { ($0, signal($0, SIG_IGN)) }
    var held = sigset_t(), usual = sigset_t()
    sigemptyset(&held); sigaddset(&held, SIGTERM); sigaddset(&held, SIGUSR2)
    pthread_sigmask(SIG_BLOCK, &held, &usual)
    let survived = ["PIPE", "HUP", "USR1", "TERM", "USR2"].filter { run("kill -\($0) $$; echo still here") != nil }
    pthread_sigmask(SIG_SETMASK, &usual, nil)
    for (s, old) in ignored { signal(s, old) }
    check(survived.isEmpty, "signals that the app ignores or holds back end a program as usual \(survived)")

    // Many at once
    let lock = NSLock(), group = DispatchGroup()
    var right = 0
    for i in 0..<40 {
        group.enter()
        Thread {
            for j in 0..<5 { let word = "\(i) \(j)", isRight = run(#"echo "$1"; cat"#, [word], input: Data(word.utf8)) == word + "\n" + word; lock.lock(); right += isRight ? 1 : 0; lock.unlock() }
            group.leave()
        }.start()
    }
    check(until { group.wait(timeout: .now()) == .success } && right == 200, "200 on 40 threads, and each gets its own answer (\(right))")

    // Left alone
    let note = folder + "/note", kept = folder + "/lock", file = open(kept, O_RDWR | O_CREAT, 0o600)
    flock(file, LOCK_EX)
    Program.leave("/bin/sh", ["-c", #"echo $$ > "$1"; while [ ! -e "$1.end" ]; do sleep 0.05; done"#, "sh", note], input: file)
    close(file)
    func isLocked() -> Bool { let f = open(kept, O_RDWR); defer { close(f) }; return flock(f, LOCK_EX | LOCK_NB) != 0 }
    var pid: pid_t?
    until { pid = (try? String(contentsOfFile: note, encoding: .utf8)).flatMap { pid_t($0.trimmed(lineEnds: true)) }; return pid != nil }
    check(pid.map { getsid($0) == $0 } ?? false && isLocked(), "one that is left alone has a session of its own, and the lock that it was given")
    /// Whether there are programs, and whether one of them has ended and nobody has asked about it.
    func children() -> (any: Bool, ended: Bool) { var info = siginfo_t(); return (waitid(P_ALL, 0, &info, WEXITED | WNOHANG | WNOWAIT) == 0, info.si_signo != 0) }
    _ = run("sleep 60", isCancelled: { true })
    settle(0.5)
    check(until { !children().ended } && children().any, "meanwhile, others that end are forgotten")
    put(note + ".end", "")
    check(until { !isLocked() }, "the lock is free when it ends")
    check(until { !children().any }, "and the system remembers none of them")
}
