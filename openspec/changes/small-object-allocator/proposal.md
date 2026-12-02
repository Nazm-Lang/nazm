## Why

binary-trees at depth 18 is the largest single gap the benchmarks show (`release-0-12-0`, item 5):
after the box and free-list fixes of 2026-10-19 (`performance-leadership` 8.1, runtime ABI 51) it
took 1,971.7 ms and 98.3 MiB against C's 1,158 ms and 17.8 MiB, thirteenth of sixteen. What is left
is known and written down (`performance-leadership/design.md`, *What is left*):

1. **A box is two blocks.** `Box[T]` is a `Vec[T]` below Core IR: a 32-byte sequence header and a
   separate block for its one element, each behind the small-block heap's 16-byte class header.
   A `Tree` node (24 bytes) costs 96 bytes; C's costs 16.
2. **Every small block carries a 16-byte header** so that `free` can find its class. A box whose
   size is known where it is made and where it is freed does not need one.
3. **MIR has no move out of a place that dies.** As `check` reads a node it retains and releases
   the same two boxes three times over (the match's copy, the bound names, each child passed on).
   The pairs are inline and cheap since 8.1, but not gone.

This change closes `performance-leadership` 8.2 for the toolchain that ships: the toolchain written
in Nazm (`toolchain/`). The Rust seed is frozen (decisions 2026-11-05) and is not changed: from here
on the shipped runtime and the seed's differ for programs that use `Box`.

## What Changes

- **B — a box is one block `{count, value}`.** `box_fresh`, `box_fill`, `box_get`, a box's retain,
  release and equality are lowered by the pipeline (`toolchain/pipeline/ops.nz`) to one block of
  `8 + size(T)` bytes: the reference count at 0, the value at 8. Its release goes through the
  release queue as a sequence's does (bounded stack for any depth), and the memory report counts a
  box as one sequence allocated and one reclaimed, as now. A box of a record laid out field by
  field (`--layout soa`) keeps the sequence representation. No program's meaning changes.
- **A — a size-class object allocator.** A new runtime unit, `box`, defines `nz.obj_alloc(n)` and
  `nz.obj_free(p, n)`: blocks whose size the caller states at both ends, so no header. In a hosted
  program with the small-block heap (no heap limit, no C), blocks of up to 256 bytes come from
  per-thread free lists in 16-byte classes, refilled from 16 KiB chunks; a thread with more than
  two batches on one list hands a batch to a shared list under a lock, which an empty thread takes
  from before asking for a new chunk. Under a heap limit the two are the counted heap's
  `malloc`/`free`, byte for byte, so `N0406` and the limit are unchanged; anywhere else, C's.
- **M — moves in MIR.** A pass after lowering turns a `copy` of an owning local whose every later
  event is its own drop into a `move` and deletes those drops, so a value read only to be passed on
  is not retained and released. Designed here; built after B and A.
- **The runtime ABI.** B and A change the contract between generated code and the runtime (new
  entries, a new block layout, a negative stride on `nz.vec_free`'s queue): the toolchain's revision
  becomes **52**. The seed stays at 51. See *Impact* for what that means for the comparisons with
  the seed.

## Order

B, then A (B is its first user), then M. Each is its own commit with the pipeline's tests and the
self-build; speed and memory are measured only in a quiet window the copyright holder chooses
(task 4.1), never by the agent that builds it.

## Capabilities

### New Capabilities
- `small-object-allocator`: boxes as one block, freed through a header-less size-class allocator;
  moves in MIR.

## Impact

`toolchain/pipeline/ops.nz` (box lowering), `toolchain/pipeline/rtbox.nz` (new: the `box` unit and
the toolchain's own runtime revision), `rtgen.nz` (the unit, `vec_drain`'s box path), `main.nz`,
`objcache.nz` (the revision and digest), `toolchain/selfbuild/selfbuild.sh` and the corpus (box
programs, built with and without a heap limit), `docs/internal/architecture.md` §7.121,
`docs/user/stability.md`. Nothing a program means changes; no diagnostic is added.

**Comparisons with the frozen seed that now differ by design** (decision for the copyright holder,
task 5.1): the pipeline's LIR text, LIR document and runtime units for a program that uses `Box`
(`toolchain/pipeline/tests/run.sh`, *ops*, *doc*, *rt*); the object-cache keys and
`runtime-abi` (the revision and digest are in every configuration); and, still at the seed's 51 until
this is decided, `nazm inspect` and `nazm reload --check`'s `runtime_abi` and `stability.md`'s
`Runtime ABI` row (held to 51 by the seed's own docs test; the toolchain's 52 is a row beneath it). Programs without a box keep byte-identical LIR and runtime
units. The behavioural oracles stay: the self-build's corpus must run as the seed's builds do,
output, failures, exit status and memory report alike.
