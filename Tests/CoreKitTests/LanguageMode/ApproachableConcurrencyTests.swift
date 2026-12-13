import CoreKit
import Foundation
import Testing

// MARK: - Probes

/// A plain `nonisolated async` function. Under `NonisolatedNonsendingByDefault` it adopts the
/// caller's isolation, so `#isolation` is the caller's actor.
private func callerIsolated() async -> (any Actor)? {
    #isolation
}

/// The same body marked `@concurrent`, which runs it on the global executor whatever the caller
/// was isolated to.
@concurrent private func offTheCaller() async -> (any Actor)? {
    #isolation
}

/// A non-main actor, so the rule is shown to follow the caller and not the main actor.
private actor Bystander {
    func ask() async -> (any Actor)? {
        await callerIsolated()
    }

    func askConcurrent() async -> (any Actor)? {
        await offTheCaller()
    }
}

// MARK: - ApproachableConcurrencyTests

@Suite("SE-0461: a nonisolated async function runs on its caller, a @concurrent one does not")
struct ApproachableConcurrencyTests {

    @Test("a plain nonisolated async function called from the main actor STAYS on the main actor")
    @MainActor
    func callerIsolatedStaysOnTheCaller() async {
        #expect(
            await callerIsolated() === MainActor.shared,
            "a nonisolated async function did not adopt its caller: NonisolatedNonsendingByDefault is off")
    }

    @Test("@concurrent on the same body LEAVES the main actor")
    @MainActor
    func concurrentLeavesTheCaller() async {
        #expect(await offTheCaller() == nil, "a @concurrent function reported an actor: it did not leave the caller")
    }

    @Test("the rule is about the caller, not about the main actor: a plain function adopts a custom actor too")
    func callerIsolatedAdoptsAnyActor() async {
        let bystander = Bystander()
        #expect(await bystander.ask() === bystander, "the function did not adopt the actor that called it")
        #expect(await bystander.askConcurrent() == nil, "@concurrent was adopted by the calling actor")
    }

    @Test("the two differ — which is the whole point of marking a heavy path")
    @MainActor
    func theMarkChangesWhereTheWorkRuns() async {
        let plain = await callerIsolated()
        let marked = await offTheCaller()
        #expect(plain != nil, "the unmarked function was not caller-isolated")
        #expect(marked == nil, "the marked function was caller-isolated")
    }
}
