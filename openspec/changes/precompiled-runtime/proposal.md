## Why

Since October 2026 a cold `nazm build` compiles four to seven shared runtime units with clang before it
links anything: `runtime`, the platform's `switch`, `init`, `stack`, `errno`, `os`, `tls`, the box
allocator `box`, and the small-block heap `small` (`toolchain/pipeline/rtgen.nz`, `runtime_units`),
each with `-ffunction-sections -fdata-sections` on ELF. The small-block heap (`small`, 8bbe4df9) is the
unit that made the cold build dearer: the 0.11.0 release bench showed `build-O2` of arith, calls,
sequences, sieve and channels, and channels `build-O0`, 25% and 5 ms or more over the baseline (arith O2
122.7 to 166.2 ms, channels O2 232.4 to 352.0 ms), the holder accepted a new baseline
(`decisions-log.md`, 2026-11-10, "Accept a new baseline") and cutting the cost was planned for 0.12.0
(`release-0-12-0` 2.3).

The units are shared by every project: a *warm* user cache already holds them (arith O0 94 ms against 110
on Oct 9), so only the first build of a level pays. But the first build is what a new user, a CI job
with a fresh container and the bench measure. The compiler's work on them is wasted: their text is
a function of the target, the optimisation level, the services the program uses and the runtime's own
source, and none of it is the program's.

## What Changes

- **Ship the shared units precompiled.** The release archive carries `libexec/nazm/objects/`, a
  read-only object store in the format the build's object store already has (`native/KE/KEY.nzo`, the
  `nazm.object/1` entry), holding the shared units of the programs the release is built to serve, for
  every optimisation level, plain and `--release`, for the archive's own target.
- **`nazm build` links them instead of compiling them.** After the project's and the user's stores,
  and before clang, a unit that is a shared one is looked up in the shipped store. A unit not there, an
  entry that is not exactly that unit's (a changed byte, another level, another target, another
  runtime) or a missing store is not an error: the unit is compiled as today.
- **Keyed so a stale unit is never linked.** An entry's key is the digest of the unit's own text
  (so a changed generator, a changed runtime or another set of services is another key), under an
  identity made of the target and the exact compile arguments (`-O` level, `-ffunction-sections`, the
  target flags, `-flto=thin`) and the runtime's ABI revision and digest. The machine's compiler is not
  in the key (design D2).
- **A release step makes them.** `NAZM_PRECOMPILE_TO=DIR` makes a build file the shared units it
  compiled under that identity; `scripts/precompile-runtime.sh` runs it over the benchmark programs and a
  tasks program at every level, and `scripts/release-archive.sh --precompiled DIR` verifies the result
  against its manifest and ships it; `scripts/verify-selfbuild.sh` checks every file against
  `SELFBUILD.txt`.

Nothing a program means changes. No diagnostic is added. No seed file is touched: `build.nz`,
`objcache.nz` and `main.nz` of the pipeline are the toolchain's own.

## Capabilities

### New Capabilities
- `precompiled-runtime`: the shared runtime units shipped precompiled per target and optimisation
  level, keyed by their text, never linked stale, compiled as before when absent.

## Impact

`toolchain/commands/build.nz` (the lookup and `NAZM_PRECOMPILE_TO`), `toolchain/pipeline/objcache.nz`
and `main.nz` (`shipped_identity`, `pipeline shipped`), `scripts/precompile-runtime.sh` (new),
`scripts/release-archive.sh` and `scripts/verify-selfbuild.sh`, `toolchain/commands/tests/precompiled.sh`
(new) run by `toolchain/selfbuild/linux-selfbuild.sh`, `toolchain/selfbuild/tests/release-archive.sh`.

**Bench rows that should improve** (measured only in a quiet window, task 5.1, never by the agent that
builds it): `build-O0` and `build-O2` of arith, calls, sequences, sieve, strings and channels in a cold
cache (the cold case the bench measures); the warm-cache rows do not move. The rows the 2026-11-10
baseline accepted slower (arith, calls, sequences, sieve `build-O2`; channels `build-O0`, `build-O2`)
are the ones to re-save lower once measured.

**Not changed:** the bytes of an executable (a build linking a shipped unit and one compiling it write
the same executable when the same compiler made the unit, test 4.1); programs, the self-build's
fixpoint (the self-build builds with no shipped store); the Rust seed.
