/// Runs jobs on the main actor strictly in the order they were submitted,
/// each to completion (suspensions included) before the next one starts.
///
/// Work handed to the main actor from another thread through separate
/// `Task`s or `DispatchQueue.main.async` blocks keeps its order only while
/// every path takes the same number of hops. The keyboard event tap needs
/// more than that: a modifier release handled ahead of the key press that
/// preceded it leaves a switcher open with nothing held.
final class OrderedMainActorQueue: @unchecked Sendable {
    typealias Job = @MainActor () async -> Void

    private let continuation: AsyncStream<Job>.Continuation
    private let worker: Task<Void, Never>

    init() {
        var continuation: AsyncStream<Job>.Continuation!
        let stream = AsyncStream<Job> { continuation = $0 }
        self.continuation = continuation
        worker = Task { @MainActor in
            for await job in stream {
                await job()
            }
        }
    }

    deinit {
        continuation.finish()
    }

    /// Safe to call from any thread; jobs submitted from one thread run in that order.
    func submit(_ job: @escaping Job) {
        continuation.yield(job)
    }
}
