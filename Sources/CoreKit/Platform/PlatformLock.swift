//
//  PlatformLock.swift
//  CoreKit
//
//  Spec c8fa126c, BR-L-03: `Sources/CoreKit/Platform/` is the ONE subtree in the
//  portable target where a platform condition may appear, and the BR-L-04
//  ratchet excludes it BY PATH, never by filename
//  ([[a-ratchet-scopes-a-folder-subtree-never-a-filename-list]]).
//
//  WHY THIS FILE EXISTS. `LockedState` (spec 610d808a) arrived carrying its own
//  `#if canImport(os)` in `Concurrency/`, which is outside this subtree. The two
//  specs were written in parallel and merged in an order neither anticipated, so
//  610d808a's lock box tripped c8fa126c's portability ratchet the moment both
//  were on develop — the ratchet doing precisely its job
//  ([[a-wave-that-adds-a-ratchet-binds-every-later-wave]]).
//
//  The resolution keeps the PUBLIC type unconditional and moves only the
//  PRIMITIVE here. `LockedState` reads as plain Swift at every call site; the
//  one place that knows what a lock is made of is this file.
//
//  Unlike the logging and reachability capabilities, this is deliberately NOT a
//  protocol chosen by `CoreKitPlatformAssembly`. A lock is on the hot path and
//  resolved per construction, so an existential and a DI lookup would cost more
//  than the lock itself. A typealias plus a factory is the whole seam.
//

#if canImport(os)
    import os

    /// The platform's lock-guarded storage: Apple's `OSAllocatedUnfairLock`.
    typealias PlatformLock<State: Sendable> = OSAllocatedUnfairLock<State>

    /// Build the platform lock. Separate from the typealias because the two
    /// primitives spell their initialiser differently, and that spelling is
    /// exactly the knowledge this subtree exists to contain.
    func makePlatformLock<State: Sendable>(_ initialState: State) -> PlatformLock<State> {
        OSAllocatedUnfairLock(initialState: initialState)
    }
#else
    import Synchronization

    /// The platform's lock-guarded storage: Swift 6's `Mutex`, which Linux and
    /// the musl triples ship with no OS gate at all.
    typealias PlatformLock<State: Sendable> = Mutex<State>

    func makePlatformLock<State: Sendable>(_ initialState: State) -> PlatformLock<State> {
        Mutex(initialState)
    }
#endif
