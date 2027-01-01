/// Starts other programs, such as git.
///
/// They get nothing from this one but what they are given here: no open files, no ignored signals, no terminal. They run in
/// "/", so none of them keeps a folder in use or finds something in it.
public enum Program {
    /// Runs a program to its end, on any thread.
    /// - Parameters:
    ///   - path: The whole path. Nothing is looked up.
    ///   - input: What it can read. It may stop reading early.
    ///   - most: The longest answer to accept, in bytes.
    ///   - end: When to give up.
    ///   - isCancelled: Asked at least every 50 ms.
    /// - Returns: What it printed. Nil means it couldn't start, failed, took too long or printed too much. In the last two cases
    ///   it is stopped, together with everything it started.
    public static func run(_ path: String, _ arguments: [String], environment: [String: String] = ProcessInfo.processInfo.environment, input: Data? = nil,
                           most: Int = .max, until end: DispatchTime = .distantFuture, isCancelled: () -> Bool = { false }) -> Data? {
        // Nothing to read is the same as an empty file.
        let input = input.flatMap { $0.isEmpty ? nil : $0 }
        var out: [Int32] = [-1, -1], into: [Int32] = [-1, -1]
        func shut(_ fd: inout Int32) { if fd >= 0 { close(fd) }; fd = -1 }
        defer { for fd in out + into where fd >= 0 { close(fd) } }
        guard pipe(&out) == 0, input == nil || pipe(&into) == 0 else { return nil }
        for fd in out + into where fd >= 0 { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) } // Others start programs too.
        guard let pid = start(path, arguments, environment, input: into[0], output: out[1]) else { return nil }
        shut(&out[1])
        shut(&into[0])
        if into[1] >= 0 {
            _ = fcntl(into[1], F_SETFL, O_NONBLOCK) // It may want to be read before it reads on.
            System.allowBrokenPipe(into[1])
        }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536), written = 0, status: Int32 = 0, pause: useconds_t = 50
        while true {
            if isCancelled() || DispatchTime.now() > end || data.count > most { stop(pid); return nil }
            if out[0] < 0, into[1] < 0 {
                // It has nothing more to say, and mostly ends right now. But it may also go on.
                let ended = waitpid(pid, &status, WNOHANG)
                if ended != 0 { return ended == pid && status == 0 ? data : nil }
                usleep(pause)
                pause = min(pause * 2, 10_000)
                continue
            }
            var ready = [pollfd(fd: out[0], events: Int16(POLLIN), revents: 0), pollfd(fd: into[1], events: Int16(POLLOUT), revents: 0)]
            if poll(&ready, 2, 50) <= 0 { continue }
            if ready[0].revents != 0 {
                let n = read(out[0], &buffer, buffer.count)
                if n > 0 { data.append(buffer, count: n) } else if n == 0 || errno != EINTR { shut(&out[0]) }
            }
            if ready[1].revents != 0, let input {
                let n = input.withUnsafeBytes { write(into[1], $0.baseAddress! + written, min($0.count - written, 65_536)) }
                if n > 0 { written += n }
                if written == input.count || n < 0 && ![EAGAIN, EINTR].contains(errno) { shut(&into[1]) }
            }
        }
    }

    /// Starts a program and leaves it alone. It goes on when this one ends.
    /// - Parameter input: An open file that it gets as its input, and keeps open until it ends.
    /// - Returns: Whether it could be started.
    @discardableResult
    public static func leave(_ path: String, _ arguments: [String], input: Int32 = -1) -> Bool {
        guard let pid = start(path, arguments, ProcessInfo.processInfo.environment, input: input, output: -1) else { return false }
        pickUp(pid)
        return true
    }

    /// Ends a program and everything it started. All of it is in one group, which has the number of the program.
    private static func stop(_ pid: pid_t) {
        kill(-pid, SIGTERM)
        // Not everybody listens. Nobody has picked the program up yet, so no other one can have got its number.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { kill(-pid, SIGKILL); pickUp(pid) }
    }
    /// The system remembers a program that has ended until someone asks how it went. Asking now and then keeps no thread waiting.
    private static func pickUp(_ pid: pid_t) {
        if waitpid(pid, nil, WNOHANG) == 0 { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) { pickUp(pid) } }
    }

    private static func start(_ path: String, _ arguments: [String], _ environment: [String: String], input: Int32, output: Int32) -> pid_t? {
        #if canImport(Darwin)
        var files: posix_spawn_file_actions_t?, how: posix_spawnattr_t?
        #else
        var files = posix_spawn_file_actions_t(), how = posix_spawnattr_t()
        #endif
        posix_spawn_file_actions_init(&files)
        posix_spawnattr_init(&how)
        defer { posix_spawn_file_actions_destroy(&files); posix_spawnattr_destroy(&how) }
        for (fd, given) in [(Int32(0), input), (1, output), (2, -1)] {
            if given >= 0 { posix_spawn_file_actions_adddup2(&files, given, fd) } else { posix_spawn_file_actions_addopen(&files, fd, "/dev/null", O_RDWR, 0) }
        }
        posix_spawn_file_actions_addchdir_np(&files, "/")
        // A program inherits what this one does with signals, and the threads here hold most of them back.
        var all = sigset_t(), none = sigset_t()
        sigfillset(&all)
        sigemptyset(&none)
        posix_spawnattr_setsigdefault(&how, &all)
        posix_spawnattr_setsigmask(&how, &none)
        posix_spawnattr_setflags(&how, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK) | System.separate(&files))

        let words = ([path] + arguments).map { strdup($0) }, settings = environment.map { strdup($0 + "=" + $1) }
        defer { for s in words + settings { free(s) } }
        var pid = pid_t()
        return posix_spawn(&pid, path, &files, &how, words + [nil], settings + [nil]) == 0 ? pid : nil
    }
}
