@testable import DockDoor
import Foundation
import Testing

@MainActor
private final class Recorder {
    var events: [String] = []
}

struct OrderedMainActorQueueTests {
    @Test func jobsRunInSubmissionOrder() async {
        let queue = OrderedMainActorQueue()
        let recorder = await Recorder()
        for index in 0 ..< 200 {
            queue.submit { recorder.events.append("\(index)") }
        }
        await drain(queue)
        #expect(await recorder.events == (0 ..< 200).map(String.init))
    }

    /// A key press that suspends (waiting for windows) still finishes before
    /// the modifier release submitted after it starts.
    @Test func aSuspendingJobFinishesBeforeTheNextStarts() async {
        let queue = OrderedMainActorQueue()
        let recorder = await Recorder()
        queue.submit {
            recorder.events.append("press began")
            try? await Task.sleep(nanoseconds: 50_000_000)
            recorder.events.append("press ended")
        }
        queue.submit { recorder.events.append("release") }
        await drain(queue)
        #expect(await recorder.events == ["press began", "press ended", "release"])
    }

    /// The bug this replaces: a press took two hops to the main actor and its
    /// release one, so with both pending the release ran first.
    @Test func unevenHopsDoNotReorder() async {
        let queue = OrderedMainActorQueue()
        let recorder = await Recorder()
        await MainActor.run {
            // Submitted while the main actor is busy, as from the event tap thread.
            queue.submit {
                await Task.yield()
                await Task.yield()
                recorder.events.append("press")
            }
            queue.submit { recorder.events.append("release") }
        }
        await drain(queue)
        #expect(await recorder.events == ["press", "release"])
    }

    @Test func submissionsFromAnotherThreadKeepTheirOrder() async {
        let queue = OrderedMainActorQueue()
        let recorder = await Recorder()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Thread.detachNewThread {
                for index in 0 ..< 100 {
                    queue.submit { recorder.events.append("\(index)") }
                }
                continuation.resume()
            }
        }
        await drain(queue)
        #expect(await recorder.events == (0 ..< 100).map(String.init))
    }

    private func drain(_ queue: OrderedMainActorQueue) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.submit { continuation.resume() }
        }
    }
}
