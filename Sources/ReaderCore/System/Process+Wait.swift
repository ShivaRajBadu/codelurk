import Foundation

extension Process {
    /// Starts the program, and gives back what waits for its end. That has to be called once.
    ///
    /// On the main thread `waitUntilExit` takes some 50 ms longer than the program itself, and lets other work run there in between.
    public func begin() throws -> () -> Void {
        let isOver = DispatchSemaphore(value: 0)
        terminationHandler = { _ in isOver.signal() }
        try run()
        return { isOver.wait() }
    }
    /// Runs the program to its end.
    public func runToEnd() throws { try begin()() }
    /// Runs the program to its end, and gives back what it printed.
    public func output() throws -> Data {
        let out = Pipe()
        standardOutput = out
        // Left alone, this would stay open until much later. A program may only have so many files open.
        defer { try? out.fileHandleForReading.close() }
        let waitForEnd = try begin(), data = out.fileHandleForReading.readDataToEndOfFile()
        waitForEnd()
        return data
    }
}
