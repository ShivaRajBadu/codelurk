import Foundation
import ReaderCore

/// A question to git that is asked again and again, one at a time and off the main thread.
///
/// Once a question is due it always gets its answer. What is asked meanwhile leads to one more question afterwards. Starting
/// the wait again each time would never end next to a server that keeps writing files.
final class GitQuestion {
    /// Runs in the background, and returns what to do with the answer on the main thread.
    typealias Work = (Git.Job) -> () -> Void
    private var job: Git.Job?
    private var next: Work?
    var isWaiting: Bool { job != nil }

    func ask(after delay: Double = 0.15, _ work: @escaping Work) {
        if job != nil { next = work; return }
        let job = Git.Job()
        self.job = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, job === self.job else { return }
            let work = self.next ?? work, began = Date()
            self.next = nil
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let answer = work(job)
                DispatchQueue.main.async {
                    guard let self, job === self.job else { return }
                    self.job = nil
                    let next = self.next
                    self.next = nil
                    // In a large repository this takes a while, so git rests for longer than it works.
                    if let next { self.ask(after: max(0.15, 2 * Date().timeIntervalSince(began)), next) }
                    answer()
                }
            }
        }
    }

    /// The answer is no longer wanted.
    func cancel() {
        job?.cancel()
        job = nil
        next = nil
    }
}
