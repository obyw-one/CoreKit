# Picking a musl-capable TOML backing

W0 of "One TOML facade in CoreKit". The facade needs a backing library before it
can be written, and the binding constraint is not the API: it is that this
package already runs a **whole-package static-Linux (musl) cross-compile gate**
(`.woodpecker/musl-cross.yml`), which builds every target for
`aarch64-swift-linux-musl` and `x86_64-swift-linux-musl`.

**Outcome: `mattt/swift-toml` 2.3.1.** Measured 2026-12-31 on this Mac.

## Why the incumbent cannot be used

`TOMLKit` is what AIKit, ShikkiMCP, shi-qa and shi-enterprise import today. It
cannot compile for musl at any ref. Its libc ladder is
`canImport(Darwin) / canImport(Glibc) / canImport(ucrt) / #else #error`, in 8
files, with **no `canImport(Musl)` arm**. On musl the libc module is `Musl`, so
the ladder falls to a hard `#error`. A compile-time `#error` cannot be routed
around by a cSetting, a platform condition, or a separate product — the gate
builds every target, so a separate product does not help either.

Adding TOMLKit to CoreKit would therefore break the static-Linux gate at the
root of the fleet dependency graph, on the platform `shi ship --platform linux`
actually produces.

## What was measured

Candidates were cross-compiled with the Swift Static Linux SDK
(`swift-6.4.2-RELEASE_static-linux-0.1.0`) for both declared triples.

> The toolchain must be selected explicitly (`TOOLCHAINS=org.swift.…`). Xcode's
> Swift reports the same version string but cannot read the SDK's
> `Swift.swiftmodule`, failing with
> `compiled module was created by a different version of the compiler ''`.
> `musl-cross.yml` discovers the toolchain for the same reason.

| candidate | aarch64 musl | x86_64 musl | decode | encode | notes |
|---|---|---|---|---|---|
| `mattt/swift-toml` 2.3.1 | PASS | PASS | yes | yes | toml++ via a C++ target; `ctoml.o` built for both arches |
| `dduan/TOMLDecoder` 0.4.5 | PASS | PASS | yes | **no** | decode-only, so it cannot satisfy the encode half |
| `ThorFuchs/Swift-TOML` | PASS | PASS | parser only | no | needs macOS 15 / iOS 18, **above this package's floor** |
| `LebJe/TOMLKit` 0.6.0 | **FAIL** | **FAIL** | — | — | `error: Unsupported Platform` |

TOMLKit is the control: it fails, which is what shows the probe can detect a
failure at all, so the four passes are not vacuous.

`ThorFuchs/Swift-TOML` is disqualified independently of musl: it declares
`.macOS(.v15), .iOS(.v18)`, above this package's `.macOS(.v14) / .iOS(.v17)`
floor. SwiftPM builds a dependency at the dependency's own floor, so adopting it
would move the floor for every consumer.

### The whole package, with the dependency added

Measured on this branch, not inferred from the candidate building alone:

| state | aarch64 musl | x86_64 musl |
|---|---|---|
| `develop` baseline (50e85e0) | PASS, 21 s | PASS, 20 s |
| with `swift-toml` added | PASS | PASS |

`TOML.swiftmodule` and `CTomlPlusPlus/ctoml.o` are produced for both arches
inside this package's own build, so the C++ core genuinely cross-compiles.

## Why swift-toml and not a bespoke parser

Its public surface already is the facade's declared surface: `TOMLDecoder` and
`TOMLEncoder` with `dateDecodingStrategy`, `keyDecodingStrategy`,
`limits (DecodingLimits)`, `userInfo`, `encodeToString`, and typed
`TOMLDecodingError` / `TOMLEncodingError`. Writing a parser in CoreKit would add
a TOML 1.0 implementation plus a conformance obligation to the fleet's root
library, for no capability the probe did not already find. MIT licensed.

## The two consumer quirks, pinned

`Tests/CoreKitTOMLTests/TOMLBackingProbeTests.swift` holds these as tests, so a
later backing swap cannot silently lose them.

- **Integer seconds.** `request_timeout = 600` is a TOML *integer*. TOMLKit
  reports a type it did not find as `keyNotFound`, which is why AIKit decodes
  `TimeInterval` and then `Int`. Both spellings must yield the same seconds.
- **`userInfo` pass-through.** The settings loader puts the file path on the
  decoder and a nested row reads it back, so a row that fails deep in a decode
  still names the file the operator edits. A backing with no `userInfo` channel
  loses the file name on every error path.
- **Port as integer *or* numeric string.** `db_port = "5433"` is the spelling
  the rendered template uses. The model catches `DecodingError` from the integer
  attempt and retries as a string, so a type mismatch has to surface as a
  *catchable* `DecodingError`.

## Real files parsed

Every TOML file these consumers actually read on this machine was parsed through
swift-toml: `settings.toml`, `settings/providers.toml` (15 290 bytes),
`providers.toml`, `governor.toml`, `flow-targets.toml`. All parsed; no contents
are reproduced here, and none were copied into a fixture.

## Reproducing

```sh
export TOOLCHAINS=$(plutil -extract CFBundleIdentifier raw \
  ~/Library/Developer/Toolchains/swift-6.4.2-RELEASE.xctoolchain/Info.plist)
swift build --swift-sdk aarch64-swift-linux-musl
swift build --swift-sdk x86_64-swift-linux-musl
kagami test --scope CoreKitTOML --strict
```
