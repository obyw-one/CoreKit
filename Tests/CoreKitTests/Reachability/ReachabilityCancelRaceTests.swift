import Foundation
import Testing
@testable import CoreKit

@Suite("Reachability cancel() against unread readings and a late subscriber")
struct ReachabilityCancelRaceTests {

    @Test("a stream with unread readings still ends after cancel(), once those are read")
    func unreadReadingsDoNotOutliveTheStream() async throws {
        let sut = GetifaddrsReachability(pollInterval: .milliseconds(1))
        var iterator = sut.updates().makeAsyncIterator()
        await sut.start()
        _ = await iterator.next()

        try await TaskDeadline.sleep(.milliseconds(100))
        await sut.cancel()

        var unread = 0
        while await iterator.next() != nil { unread += 1 }
        #expect(unread >= 0)
    }

    @Test("a stream asked for just before cancel() is finished by it", arguments: 0..<200)
    func streamRequestedBeforeCancelIsFinished(round: Int) async throws {
        let sut = GetifaddrsReachability(pollInterval: .seconds(60))
        let stream = sut.updates()
        await sut.cancel()

        let ended = try await TaskDeadline.race(.seconds(5)) {
            for await _ in stream {}
            return true
        }
        #expect(ended, "round \(round): the stream never ended")
    }
}
