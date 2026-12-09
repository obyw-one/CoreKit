//
//  ApproachableConcurrencyTests.swift
//
//  Spec 4179a346 W1 (T-62-02): the two halves of SE-0461, pinned as BEHAVIOUR.
//
//  Everything else in this wave is a compiler setting, and a compiler setting is
//  the kind of change a merge, a rebase or a well-meaning "tidy Package.swift"
//  can revert without one test going red. These tests fail if
//  `NonisolatedNonsendingByDefault` is switched off, because a plain
//  `nonisolated async` function then hops to the global pool again and
//  `callerIsolated()` stops reporting the actor that called it.
//
//  The measurement is `#isolation`, which IS the executing function's isolation,
//  not a proxy for it. A thread check was the first instinct and the compiler
//  refused it outright — `Thread.isMainThread` is "unavailable from asynchronous
//  contexts" — which is the better outcome: `#isolation` is also portable, and
//  this target runs on Linux.
//

import CoreKit
import Foundation
import Testing

// MARK: - Probes

/// A PLAIN `nonisolated async` function. Under `NonisolatedNonsendingByDefault`
/// it adopts the caller's isolation, so `#isolation` is the CALLER'S actor.
private func callerIsolated() async -> (any Actor)? {
    #isolation
}

/// The same body with the BR-62-03 mark. `@concurrent` sends it to the global
/// concurrent executor whatever the caller was isolated to — which is why it is
/// the mark CoreKit's file, network and decoding paths now carry.
@concurrent private func offTheCaller() async -> (any Actor)? {
    #isolation
}

/// A non-main actor, so the rule is shown to be about THE CALLER and not about
/// the main actor in particular.
private actor Bystander {
    func ask() async -> (any Actor)? {
        await callerIsolated()
    }

    func askConcurrent() async -> (any Actor)? {
        await offTheCaller()
    }
}

// MARK: - ApproachableConcurrencyTests

@Suite("T-62-02 — SE-0461: a nonisolated async function runs on its caller, a @concurrent one does not")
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
