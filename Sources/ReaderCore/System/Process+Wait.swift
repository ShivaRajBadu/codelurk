import Foundation

extension Process {
    /// Starts the program, and gives back what waits for its end. That has to be called once.
    ///
    /// On the main thread `waitUntilExit` takes some 70 ms longer than the program itself, and lets other work run there in between.
    public func begin() throws -> () -> Void {
        let isOver = DispatchSemaphore(value: 0)
        terminationHandler = { _ in isOver.signal() }
        try run()
        return { isOver.wait() }
    }
    /// Runs the program to its end.
    public func runToEnd() throws { try begin()() }
}
