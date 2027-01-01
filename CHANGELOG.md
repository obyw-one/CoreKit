# Changelog

## 0.28.0 (2027-01-01): every TOML refusal names its key

**Source break, so a minor version under 0.x:** `TOMLCodingError.malformed(message:)` is now
`malformed(keyPath:message:)`. A caller that constructs it passes `keyPath: ""` when the refusal is
about the document as a whole; a caller that matches it binds two values. Inside CoreKit the break
was one line.

### The key path was dropped on exactly one path (spec 3525400d)

`TOMLCodingError` named the key it was about in every case but one. Mapping `DecodingError` into it,
three of four cases carried `context.codingPath` across and `.dataCorrupted` discarded it:

```swift
case .dataCorrupted(let context):
    self = .malformed(message: context.debugDescription)   // codingPath gone
```

`DecodingError.dataCorruptedError` is what a hand-written `init(from:)` throws for "this parses and
is still wrong" — a port out of range, an enum spelling nothing matches. So the case that lost the
path is the one a validator reaches for most, and **a consumer could not put it back**: the path was
already gone when the error left CoreKit.

Found by migrating ShikkiMCP onto the facade, where a test asserted the refusal *names* `connections
.db_port` rather than merely that decoding threw. `#expect(throws:)` passed throughout. Every other
consumer would have inherited the loss in silence.

The message-folding workaround was already present on the `TOMLDecodingError` path and had not
prevented the loss on the `DecodingError` one — which is the argument for changing the case rather
than the string: patching a message fixes whichever branch someone remembered.

Both mappings now pass the path, and the rendered description composes `keyPath: message` when the
path is non-empty. Two tests pin it — one that the structure carries the path, one that the rendering
does — so a later refactor cannot satisfy one and drop the other.

## 0.27.0 (2027-01-01): one secure store, on every platform

**Source break, so a minor version under 0.x:** `KeychainManager.save`, `get` and `delete` are now `async`; a caller adds `await`. The only fleet caller is shikki-client (`OrchestratorConfig`), moved by shikki-client#63.

### Secure store (#81, spec 5293c07b)

- `SecureStore`: one protocol for "store this secret on this device", with typed `SecureStoreError`. `AppleSecureStore` (keychain) and `SystemdCredsSecureStore` (Linux, systemd-creds) implement it; `MockSecureStore` records every operation for tests. A platform without a driver reports `SecureStoreUnavailable` instead of failing silently.
- `KeychainManager(service:accessGroup:accessibility:)` takes a `KeychainAccessibility` class. The default, `.whenUnlockedThisDeviceOnly`, is what it wrote before.
- Fixed: `get()` searched with `kSecAttrAccessible`, so an item saved under any other class read back as missing.
- Queries are built by `KeychainQuery` and tested without touching the real keychain.

## 0.26.0 (2027-01-01): one TOML facade, and a sync plane with no clock

Additive: nothing public is removed or renamed.

### TOML (#82)

- `TOMLCoder` behind `any TOMLCoding`, the TOML twin of `JSONCodec`: registered in the container by `CoreKitTOMLCodecAssembly`, resolved with `TOMLCoder.resolved()`, which falls back to a default coder when nothing is registered.
- Backed by `mattt/swift-toml` (MIT), because it builds for static Linux (musl) on both arches and `TOMLKit` cannot. Date and key strategies, decoding limits (including `maxStringLength`) and `userInfo` are part of the facade.
- Consumers read and write TOML through this facade only; shi-archi 0.6.0 adds `toml_library_outside_corekit` to keep it that way.

### Sync (#74)

- `Sync/`: a durable outbox (an entry is marked draining before the send, so a crash mid-send re-sends the same id), entity types that each declare their merge class, and an N-replica merge where a losing write is kept as superseded, not dropped.
- No clock, SwiftData, AppKit, UIKit, CoreData or Combine in `Sync/` or `Reconcile/`; the order key is plain values.

### Docs (#79)

- `WorkEndReason` is documented as read together with `endStatus`, never alone.

## 0.25.0 (2026-12-25): a tracked-work facts plane, and five deprecated symbols removed

### Added — `CoreKit/Work`, a facts plane the fleet can share

One record for a unit of work the fleet started, carrying only FACTS: what, for
whom, since when, until when it may run, what it has reported. `TrackedWork`,
`WorkActivity`, `WorkProgress`, `WorkOwner`, `WorkEndReason`, `StallPolicy`,
`WorkLedger` / `FileWorkLedger`, and a `WorkLivenessProbe` whose answer is
`Bool?`.

**It deliberately carries NO lifecycle vocabulary.** The 11-state `WorkState`
lives in `ShikkiWorkVocabulary` (shikki-plugin-api 0.33.0), and the mapping from
these facts to that state lives in shikki, which depends on both. An obyw-one
kit does not know shikki, so putting a second `WorkState` here would have made
two vocabularies for one concept — the draft did exactly that and it was cut
before release.

Two details worth knowing. `WorkLivenessProbe` returns `Bool?`, not `Bool`:
`nil` means "I could not tell", which a defensive `false` would silently turn
into "dead" — a measurement that cannot express its own uncertainty is how a
watcher reports healthy while the thing it watches dies. And `WorkRequirement`
(`.shell`) lets a node decline work it cannot run: an iOS node decodes a job,
sees it needs a subprocess, and declines — rather than anyone writing an
in-process re-implementation with no honest behaviour to offer.

### Removed — five deprecated symbols

**Breaking for anyone still calling them** — but every fleet consumer was checked
first, keyed on `import CoreKit` rather than on the type name, and only one
needed a migration. It shipped before this release.

Removed:

- `AppLogger` (the deprecated typealias for `CategoryLog`)
- `Encodable.prettyJson` and `Encodable.lessPrettyJson`
- `Data.prettyJson` — use `prettyJSON()`
- `CacheRepository.init(name:invalidateTime:baseDirectory:)` with
  `baseDirectory: URL? = nil`

**Why the initialiser mattered most.** Passing `nil` resolved the path layer
from the container and, when nothing was registered, set the repository to
`.noPathLayerRegistered` — never a fallback folder. Callers wrapped their reads
in `try?`, so the failure was invisible: one fleet application shipped a
persistence feature for months that had never written a byte. Removing the
initialiser is what forced the directory to be named, and naming it is what
exposed a SECOND missing piece in that app — no `JSONCoding` registered under
`JSONCodec.cacheSlot`. An API that lets a caller skip its hardest decision will
be used that way, and the failure then surfaces where it is hardest to diagnose.

There was no 1.0.0. A `from:` floor on a 0.x package admits every later 0.x, so
the protection comes from consumers raising floors, not from the major number.

## 0.24.0 (2026-12-19): two JSON flavours, for signed bytes and for readable command output

**Additive** (#72): two new `JSONCodec.Flavour` cases. A consumer that switches over `Flavour` without a `default` must
handle them; every other consumer needs to change nothing.

- `numericDatesSorted`: sorted keys and Foundation numeric dates. It is for bytes that are signed or compared, where the
  key order must be guaranteed and the dates must stay numbers. `canonical` sorts the keys but writes dates as ISO-8601.
- `snakeCasePretty`: snake_case keys, sorted, ISO-8601 dates, one key per line. It is for command output that people and
  scripts read a line at a time. `snakeCase` writes the same content on one line.

`CoreKitJSONCodecAssembly` registers both under their own name, like every other flavour.

The macOS gate in CI now runs kagami with a home of its own, so it no longer waits for the history lock (#71).

## 0.23.0 (2026-12-17): `AppLog.provider` is safe to replace while tasks log

**A fix, with no public API change** (#69): `AppLog.provider` is still a `public static var`. What changed is that reading
and replacing it is now safe at the same time.

The provider was a process-global holding an existential (`any LoggingProviding`), which is more than one machine word,
and nothing guarded it. `CoreKitPlatformAssembly` replaces it on every `DI.configure`, and tests swap it, while other tasks
log through it. A read that met a write saw half of each and touched freed memory. Measured on the `CoreKitLogging` scope
on a loaded machine: 0 of 10 runs passed (5 helper crashes with `EXC_BAD_ACCESS`, 5 hangs), in three different stacks
that all read or write the provider (`Container.deinit`, a test's `makeSUT`, the logging test's recorder). At the fix: 10
of 10.

- The provider lives in one `LockedState` slot, the canonical primitive that claims `Sendable` without `@unchecked`.
  The shrink-only `@unchecked Sendable` ratchet stays at its baseline.
- The tests that install a provider now take turns (one serialized suite), `facadeForwards` keeps only the records
  carrying its own token, and the recorder's `take` has a deadline, so a displaced recorder fails the test and no longer
  waits forever. A new test swaps the provider from four tasks while four others log.
- A consumer needs to change nothing. One that swapped the provider while logging, in a test, no longer races.

## 0.22.0 (2026-12-16): the finding vocabulary, and a folder shared across processes

**Additive**: nothing public was removed or changed, which is why this is a minor. Two PRs (#66, #67), and the DI test
fixes that were on develop since 0.21.0 (tests and one log line).

### Added: `DoctorFinding` and `DoctorSeverity`

One thing a health check found (`file`, `line`, `message`, `severity`) and how serious it is (`info`, `warn`, `crit`).
They move down from shikki-plugin-api, where they were declared beside the `shi doctor` registrar, to the lowest layer,
so a library below the plugin API (SwiftMCP's tools report their own health) and the plugin API itself speak ONE
finding vocabulary instead of two. The names, cases and wire keys are the ones plugin-api has always had; plugin-api
re-exports these under its own names for one release.

### Added: `LocalFolderCacheBacking(sharing: .crossProcess)`

A write and a removal each take one lock on the folder (`flock` on a `.lock` file inside it, released when the process
dies), so several processes can use one cache folder. The default, `.process`, takes no lock.

### Added: `delete(_:ifModifiedAt:)`, a removal that checks what it removes

An expiry sweep judges an entry from what it read and removes it afterwards; another process may re-write the entry
in between, and a plain removal would delete that fresh copy. `CacheBacking.delete(_:ifModifiedAt:)` (and
`SynchronousCacheBacking.remove(_:ifModifiedAt:)`) removes the entry only if its modification date is still the one the
reader judged. The default compares the date `fetch` reports and then deletes (a backing that reports no date removes, as before); `LocalFolderCacheBacking` does both under its lock.
`CacheRepository` and `AsyncCacheRepository` use it when an entry has expired, and read once more when the entry
turned out to be a newer copy, so a reader gets the fresh value instead of an "expired" answer.

## 0.21.0 (2026-12-13): Swift 6.2, and the cache codec is a `JSONCodec` flavour resolved through DI

Two PRs. **Breaking**: `CacheCodec` is removed. CoreKit is pre-1.0, which is why this is a minor and not a major.

### Breaking: `CacheCodec` is removed (#62)

There is one codec type, `JSONCodec`, and one service type in the container, `(any JSONCoding).self`, with named slots. What
`CacheCodec` configured is now two `JSONCodec.Flavour` cases:

| was | now |
|---|---|
| `CacheCodec.default` | `JSONCodec(flavour: .numericDates)`: numeric dates, compact, keys unsorted. The historical `.raw` bytes, so existing files keep reading. |
| `CacheCodec.humanReadable` | `JSONCodec(flavour: .humanReadable)`: ISO 8601 dates, pretty, sorted keys, slashes escaped. Byte-identical to before. |

- **Register `CoreKitJSONCodecAssembly` at launch.** A cache's `codec:` parameter is now `any JSONCoding` and defaults to
  `.cache`, which resolves the codec registered under the name `"cache"` in `Container.default`. The same holds for
  `prettyJSON(using:)`, `compactJSON(using:)` and `Dictionary.decode(using:)`. An app that builds a cache, or calls
  one of these, with no codec passed and no assembly registered gets `JSONCodingError.notRegistered(name:)` on first use.
  It never silently picks a default. `CoreKitJSONCodecAssembly` moved next to the other assemblies and registers the unnamed
  fleet codec, one slot per flavour, and `"cache"`.
- **Every envelope uses the injected codec**, the `.container` one included. Its bytes are unchanged, because `.cache`
  resolves the `numericDates` codec.
- **`repository.codec` is `any JSONCoding`**, not `CacheCodec`.
- **Added**: `ResolvedJSONCoding` (a `JSONCoding` that looks up its slot in the container at first use and throws a typed
  error on a miss), `JSONCodingError`, `JSONCodec.cacheSlot`, and the test-support helpers `registerFleetCodecs()` and
  `Container.withFleetCodecs(name:)`.
- **Behaviour change**: `prettyJSON()` and `compactJSON()` now write ISO 8601 dates and sorted keys, and `prettyJSON()` no
  longer escapes slashes. `Dictionary.decode()` reads a date field as an ISO 8601 string and no longer accepts a number.
  `Dictionary.toJSON()` is unchanged, since an untyped `[String: Any]` is not `Encodable`.

To migrate: register `CoreKitJSONCodecAssembly()` once at launch (`DI.configure(for:assemblies:)`), replace
`CacheCodec.default` with `JSONCodec(flavour: .numericDates)` and `CacheCodec.humanReadable` with `.humanReadable`, and in
tests call `registerFleetCodecs()`.

### Changed: CoreKit moves to Swift 6.2 (#60)

`swift-tools-version: 6.2` with the Swift 6 language mode declared, and `NonisolatedNonsendingByDefault` and
`InferIsolatedConformances` on all seven targets through one shared setting. The nonisolated async paths that must leave the
caller's actor (blocking file I/O, the S3 round trips, the codec in `AsyncCacheRepository`) are marked `@concurrent`.
`BaseCoordinator` is now `@MainActor Coordinator`: an app target with an `@MainActor` class conforming to an
`Identifiable`-refining protocol needs the same shape. A consumer now needs a Swift 6.2 toolchain. Deployment floors are
unmoved (iOS 17, macOS 14, tvOS 18, visionOS 1).

## 0.20.0 (2026-12-08): `JSONValue` is written as a literal

One PR. **Additive**: nothing public was removed, which is why this is a minor.

### Added: `JSONValue` literals (#57)

`JSONValue` is now expressible by string, integer, float, boolean, array, dictionary and nil literals, so a wire shape is
written as the value it is: `["name": "x", "limit": 5, "tags": ["a"], "parent": nil]` is a `[String: JSONValue]` with no
`.string(...)` wrappers. An integer literal is `.integer`, never `.double`; a boolean literal is `.bool`; `nil` is
`.null`. Through `JSONValue(dictionaryLiteral:)` a repeated key keeps the last value. Written for shikki's typed MCP call,
which takes `[String: JSONValue]` instead of `[String: Any]`.

## 0.19.0 (2026-12-06): `JSONValue` typed reads, `Duration` units, a reachability stream that ends, lint v0.2.0

Three PRs. **Additive**: nothing public was removed, which is why this is a minor.

### Added: `JSONValue` typed reads and `Duration` units (#52)

`JSONValue` gains `stringValue`, `boolValue`, `intValue`, `doubleValue`, `arrayValue`, `objectValue` and
`subscript(key:)`. Each answers only its own case and is `nil` for another; a double with no fraction also reads as an
`Int`. `Duration` gains `timeIntervalValue` and `wholeMilliseconds`. Both were written privately in AIKit and moved down
at the operator's review of AIKit #18.

### Fixed: a reachability stream requested before `cancel()` now ends (#53)

`updates()` subscribes to the fanout from a task, so a `cancel()` that ran first finished nothing and the stream
registered afterwards never ended. `ReachabilityFanout` now remembers it was finished until the next reading, and a
stream asked for then ends at once. This also fixes the Linux-only flake in the end-to-end reachability test, which
expected `nil` right after `cancel()` while a buffered reading was still unread; the test now drains first. Behaviour
change: a stream asked for after `cancel()`, with no new `start()`, ends immediately instead of hanging.

### Changed: fleet lint template v0.2.0 (#51)

`.swiftlint.yml` is a three-way merge onto template v0.2.0 and the git hooks are re-installed. No Swift file is touched.

## 0.18.0 (2026-12-01): logging, reachability and capacity become capabilities; `LockedState` and `JSONCoding` move down

Four PRs plus a reconciliation. **Additive** — nothing public was removed, which
is why this is a minor.

### Added: `LoggingProviding`, `ReachabilityProviding`, capacity probers (#44)

Logging is a capability: one protocol in the portable target, `OSLogLogger` on
Apple and `SwiftLogLogger` elsewhere, chosen by `CoreKitPlatformAssembly` and by
nothing else. Reachability follows the same shape — `NWPathReachability` on
Apple, `GetifaddrsReachability` on POSIX — and the capacity probers add
`ProcMeminfoCapacityProber` for the Linux arm.

`Sources/CoreKit/Platform/` is the ONE subtree where a platform condition may
appear, enforced by a ratchet that excludes it **by path subtree**, never by
filename.

**`AppLog` is not removed — it is re-pointed.** `typealias AppLogger` now means
`CategoryLog` rather than `os.Logger`, and the 13 category accessors keep their
names with a new return type. `CategoryLog` offers `debug/info/notice/warning/
error/fault`, all taking `String`. Verified against the only fleet consumer with
`AppLog` call sites: NetKit builds **unchanged**.

### Added: `LockedState`, the fleet's one lock primitive (#45)

Moved down from NetKit (shipped there since June, internal to a package most of
the fleet does not depend on) and made public. Reach for it when state is
genuinely shared AND the call site is synchronous; when the call site can be
`async`, prefer an `actor` or returning the value.

Ships with a **shrink-only ratchet**: the count of `@unchecked Sendable`
conformances may never exceed its baseline, and every survivor must be a named
allowance carrying its reason.

### Added: `JSONValue` is `Codable` (#46) and `JSONCoding` graduates to CoreKit (#47)

One DI-registered codec via `CoreKitJSONCodecAssembly`, and `JSONValue` now
decodes JSON a sender wrapped in a string.

### Fixed: the two ratchets reconciled (#49)

#44 and #45 were written in parallel and merged in an order neither anticipated,
so each caught the other. `LockedState`'s `os` primitive moved into
`Platform/PlatformLock.swift` as a typealias plus a factory, leaving the public
type with **zero** platform conditions; and a test double dropped an `@unchecked
Sendable` it never needed, its stored properties being `let` bindings of actor
types.

### Gate

`swift test` at `607e48755`, the commit this tag carries:

```
421 tests in 64 suites   PASSED
 15 tests in  2 suites   PASSED
```

## 0.17.0 (2026-11-15): the fleet's in-process event bus moves into CoreKit

### Added: `EventBusProviding` and its providers
The fleet's in-process reactive seam — the primitive that replaces Combine, with NATS as the distributed bus and never one routed through the other — lived in `ShikkiPluginAPI`, one layer **above** CoreKit. No CoreKit consumer could reach it without inverting the dependency direction. Operator ruling 2026-11-15: move it down, keep the name.

New in `CoreKit` (portable; Foundation only, no platform condition — this slot needs none):
- `EventBusProviding`, `DispatchMode`, `DisposerToken`, `EventBusError`
- `InMemoryEventBusProvider` — the real single-process bus, an `actor`
- `NoOpEventBusProvider` — drops every event, for `.mock`
- `CoreKitEventBusAssembly` — registers in-memory for `.production`, no-op for `.mock`, `.cached` so one process gets one bus. Two instances would not see each other's subscribers, which is a silent delivery failure rather than an error.

Reached through DI, never a singleton:
```swift
let container = DI.configure(for: .production, assemblies: [CoreKitEventBusAssembly()])
let bus = container.require((any EventBusProviding).self)
```
A consumer that resolves the slot without registering the assembly gets `ContainerError.notRegistered` — a named failure at the composition root.

### Breaking for ShikkiPluginAPI consumers only: `subscribe` and `intercept` are `async`
Measured fleet-wide before the move (`grep -rl` over every workspace, excluding `.build/` and checkouts): **6 hits, all inside shikki-plugin-api itself. Zero external consumers** — not in CoreKit, NetKit, AIKit, shikki, ShikkiMCP, shikki-client or any plugin. That zero is what makes this change free, and it is the point of the port rather than a side effect of it.

`InMemoryEventBusProvider` was the kit's one production `final class … @unchecked Sendable` + `NSLock`. The lock was not a choice: both requirements were synchronous, and an actor cannot be reached without an `await`. `Synchronization.Mutex` is not available at CoreKit's `.macOS(.v14)` floor. Making the requirements `async` turned the provider into a plain `actor` and deleted every line of synchronisation — no lock, no `@unchecked Sendable`, no hand-written snapshot to avoid a torn read.

It also fixed a real defect. **Awaiting `subscribe()` now guarantees the subscriber is registered when it returns**, so a publish issued after it cannot be missed; the same `await` on `intercept()` is what makes "interceptors wrap in registration order" a guarantee instead of a race between two deferred registrations.

Callers add `await`. `shikki-plugin-api` deletes its copies and depends on CoreKit `from: "0.17.0"` (obyw-one/shikki-plugin-api#38).

### Also
- `NOTICE` names **OBYW.one SASU** as the copyright holder and Jeoffrey Thirot as the author. The licence is unchanged (Apache-2.0 since 0.14.0).
- `InMemoryEventBusProvider` exposes `subscriberCount(topic:)` / `interceptorCount(topic:)`, so BR-DI-11 reversibility is measured rather than asserted in a comment.

## 0.16.0 (2026-11-11): CoreKit ships no S3 transport

### Removed: `URLSessionS3Transport` moves to NetKit
CoreKit keeps `S3Transport`, `AWSSignatureV4`, the request/response types and the listing parser, and ships no transport. `S3ObjectStoreClient(transport:)` already took the transport as a required argument; the `URLSession` one now lives in NetKit (`import NetKit`; the module is `NetKit`, its directory `NetworkKit`), declared identically, `init(session:)` included.

**Source-breaking for a caller of `URLSessionS3Transport` from CoreKit 0.14.0 or 0.15.0**, the two releases that shipped it: add NetKit and `import NetKit`. No fleet product uses it (searched every workspace's `Sources`, 2026-11-11). The order is CoreKit first: while a CoreKit that still declares the type is resolved, NetKit's copy is ambiguous and does not compile (measured on obyw-one/NetKit#20 against 0.15.0).

## 0.15.0 (2026-11-11): CoreKitSecurity

### Added
- **`CoreKitSecurity`**, an Apple-only product (`#if canImport(Security)`; empty on Linux): `KeychainManager`, `AuthPersistenceManager<User>`, `KeychainError`, `AuthPersistenceError`, and the `MockKeychainManager` / `MockAuthPersistenceManager` test doubles. It absorbs the standalone **SecurityKit**, which is archived.

### Moving from SecurityKit
The types keep their names; three things change:
1. `import SecurityKit` becomes `import CoreKitSecurity`, and the dependency becomes CoreKit's `CoreKitSecurity` product.
2. `KeychainManagerProtocol` and `AuthPersistenceManagerProtocol` requirements are **`async`**: callers `await` them. The mocks are actors (no `@unchecked Sendable`, no lock); a conformer with synchronous methods, like `KeychainManager`, still satisfies the protocol.
3. `AuthPersistenceManager(keychainManager:cacheRepository:)` takes the cache **explicitly**. SecurityKit defaulted it to `CacheRepository("user", invalidateTime: .never)`, the no-directory form 0.14.0 deprecated, which throws on every save when no `PathResolving` is registered. Pass `CacheRepository<User>("user", invalidateTime: .never, baseDirectory:)` or `in: paths`.

## 0.14.0 (2026-11-11): the fleet resource layer (spec d3f8a1b2)

### License
- CoreKit is **Apache-2.0** from this release (was AGPL-3.0-or-later, #33), so a product can link it without taking on the AGPL. See `NOTICE`. 0.13.0 and earlier stay under the license they were published with.

### Upgrading from 0.13
Pre-1.0, so a minor carries breaking changes. Three things can stop a consumer from compiling or change its behaviour, all detailed below:
1. Calls through `DrainClock`, `DeviceCapacityProbing`, `AppConfigServiceProtocol` or `ResourceStoring` now `await`.
2. `CacheRepository` with no `baseDirectory:` warns, and **throws** when no `PathResolving` is registered: it no longer falls back to the documents folder.
3. A `.weak` DI registration of a value type throws on resolve instead of silently acting as `.transient`.

### Added
- **Paths**: `VirtualPathOwning`, `VirtualPathRegistry`, `PathResolving` / `PathLayer` over an injected root, `PathSegment`, `VirtualPath`, `PathContainment`, `ResourceAddress` (bucket, node id, key), `TestRunRoot`, `OwnedResourceStore`.
- **Env and flags**: `EnvKeyProviding`, `TypedEnvironment.require` / `resolve` / `layered(over:)`, `FeatureFlagKey`, `FeatureFlags`, `FeatureFlagResolving`.
- **Cache**: `CacheBacking`, `LocalFolderCacheBacking`, `InMemoryCacheBacking`, `AsyncCacheRepository`, `ObjectStoreCacheBacking`, `S3ObjectStoreClient`, and the conformance suites in `CoreKitTestSupport`.
- **Config**: `AppConfig`, `ConfigEndpoint`, `AppConfigService`, `ConfigBackedFeatureFlags`.
- `CacheDirectory` and `CacheLocationError`: the cache directory as a resource the path layer owns.

### Transport is the caller's: `URLSessionS3Transport` is NetKit's
CoreKit keeps `S3Transport`, `AWSSignatureV4`, the request/response types and the listing parser, and ships no transport. `S3ObjectStoreClient(transport:)` was already a required argument; the `URLSession` transport moved to NetKit (`import NetKit`). Source-breaking only for a caller of `URLSessionS3Transport` from CoreKit, which was never in a tagged release.

### Deprecated: `CacheRepository` with no directory
`CacheRepository(_:invalidateTime:baseDirectory: URL? = nil, ...)` used to store in the app's documents folder when `baseDirectory` was left out or `nil`. A default nobody chose is gone:

| You wrote | What happens now |
|---|---|
| `baseDirectory: someURL` (a non-optional `URL`) | Unchanged, no warning. |
| no `baseDirectory`, or `baseDirectory: nil`, or a `URL?` | **Deprecation warning.** The directory is resolved through the `PathResolving` registered in DI: its root, then the `CacheDirectory` node. |
| ... and no `PathResolving` is registered | Every operation (`get`, `save`, `delete`, `list`) **throws `CacheLocationError.noPathLayerRegistered`**; `exists` logs the cause and returns `false`. Nothing is written anywhere. |

**Migration, pick one:**
1. Pass the directory: `CacheRepository<M>("name", baseDirectory: dir)` where `dir` is a `URL` your path layer resolved, or the documents folder you were already using (`FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)`), if you want the old location on purpose.
2. Pass the layer: `CacheRepository<M>("name", in: paths)`.
3. Rely on DI: register `DIAssemblyResourcePaths(layer:)` with a `PathLayer` whose registry contains `CacheDirectory.self`, and keep the nil form (still warns).

Files written by the old default live in the documents folder as `<name>-<id>.cache`; with option 1 they are found where they were.

### Fixed
- `JSONValue(untyped:)`: the integers `0` and `1` came back as booleans, because `as Bool` succeeds on any bridged `NSNumber`. A number is now classified by its type, on macOS and on Linux.

- `Container`: the `.weak` scope held a value type through `as AnyObject`, which boxes into a temporary nothing retains, so the factory re-ran on every resolve (a silent `.transient`). Resolving a `.weak` registration whose instance is not a class now throws `ContainerError.invalidRegistration`. (Registration cannot reject it: in a generic context Swift cannot tell a concrete struct from a protocol type.)
- `S3ObjectStoreClient`: `a//b`, `a/b/` and `a/b` addressed the same object, because empty key components were dropped. A key with an empty component is now refused with `S3ObjectStoreError.invalidKey` by every verb, before anything is sent.
- Kagami registry: `VirtualDocumentOwningTests` was in no scope's filter, so kagami never ran it on macOS; `ScopeCoverageRatchetTests` caught it on Linux.
- Kagami registry: five test directories and four suites in `CoreKitCache`'s directory were run by no scope. Every file under `Tests/` now belongs to exactly one scope (new `CoreKitConcurrency`, `CoreKitPaths`, `CoreKitGate`), and `ScopeCoverageRatchetTests` fails if a test file or a suite is left out.

### Changed (concurrency)
- `AppConfigService`, `MockAppConfigService`, `InMemoryCacheBacking`, `InMemoryResourceStore`, `MockCapacityProber` and `FakeDrainClock` are actors; none is `@unchecked Sendable`.
- `AppConfigServiceProtocol.currentConfig` / `.block` / `.isBlocked` are `async`; `ResourceStoring` requirements are `async`; `DrainClock.now()` and `DeviceCapacityProbing.probe()` are `async` (a conformer with a synchronous method still satisfies them; only callers through the protocol `await`). `FakeDrainClock.sleeps` and `MockCapacityProber.probeCount` are read with `await`.
- `InMemoryCacheBacking` conforms to `CacheBacking` only: use it through `AsyncCacheRepository`. A synchronous cache without a persistent footprint uses `LocalFolderCacheBacking` on a scratch folder.
- Kept, documented: `Container`, `DI` (lock-guarded, synchronous `resolve`), `AppLog.subsystem` and `AppIdentity.bundleId` (write-once launch configuration). See the notes on those types and the pull request.
