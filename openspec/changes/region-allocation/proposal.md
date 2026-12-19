## Why

Allocation is the largest gap the language study found (`docs/internal/language-study.md` on the
`language-study` branch, sections 3.2, 4 and 5.1 item 1; `language-study-data.md`, *bintrees*). In
quiet window 2 (2026-12-18/19, Apple M1 Pro, the released 0.12.0 built `--opt-level 2` with no heap
limit), binary-trees at depth 18 took:

| | median | peak RSS |
| --- | ---: | ---: |
| Goose (a bump pool per tree) | 186.5 ms | 13.5 MiB |
| Java | 340.1 ms | 398.5 MiB |
| Koka (Perceus) | 473.2 ms | 26.7 MiB |
| C, clang -O2 | 1,157.4 ms | 17.5 MiB |
| **Nazm 0.12.0** | **1,326.0 ms** | **44.3 MiB** |
| Rust | 1,333.1 ms | 17.7 MiB |

The Goose head-to-head at depth 19 (`~/nazm-quiet/goal1218/goose-d19/summary.txt`) puts numbers on
where the time goes: Goose 372 ms, 25.5 MiB, 3.84 G instructions; Nazm 2,677 ms, 87.1 MiB,
32.04 G instructions. Depth 19 makes about 137 million nodes, so Nazm spends about 234 instructions
on each node it makes, reads and frees, and Goose 28. Goose's program uses an explicit pool (its
fairness note, `~/nazm-quiet/language-study/programs-goose.md`). The fair controls are arenas:
Rust's `Vec` arena is within 1.16x of Goose in Goose's own table. Nazm should get there without
the programmer writing a pool.

Where the cost is in Nazm today, read from the code:

1. **Every node is its own allocation and its own free.** `box_new(x)` lowers to `box_fresh` and
   `box_fill` (`toolchain/pipeline/ops.nz`, `box_fresh`, `box_fill`). `nz.box_new` calls
   `nz.obj_alloc` (`toolchain/pipeline/rtbox.nz`). Dropping a tree calls `nz.box_release` for each
   box. On the last reference that goes to `nz.vec_free` with a negative stride, then the release
   queue, then `nz.vec_drain`'s box path, which releases the value through its `vel` helper and
   calls `nz.obj_free`. A tree that dies all at once is still freed one node at a time.
2. **Reading a node retains what it reads.** `check(t)` gets `t` borrowed (spec rule 2). But the
   match's bindings are `Rvalue.Payload` reads (`read_owned`, a retain), and `box_get` returns
   "the value's own copy" (`ops.nz`, `box_get` → `read_element`). That copy retains the node's two
   children, and its drop releases them again. The move pass (`moves.nz`) skips parameters, so
   none of these pairs go away. It measured 0.7–2.2% on this program (performance log,
   2026-11-29 and 2026-12-10).
3. **A node is 32 bytes, C's is 16.** The box block is `{i64 count, Tree}`. An enum is
   `round(8 + largest payload, align)` (`toolchain/pipeline/lir.nz`, `lay`), so
   `Tree = {tag, Box, Box}` is 24 bytes. Under a heap limit the box comes from the counted C heap,
   and the time there is 2,293 ms with 50.0 MiB (performance log, 2026-12-10, `--heap-limit 2G`).
   That configuration is the only one `cargo xtask host-run` admits.

Nothing in the toolchain does escape analysis or proves uniqueness today. What exists:
- liveness and last use for owning locals (`moves.nz`);
- the validator's ownership states, including *moved* (`verify.nz`, `ownership`);
- borrowed field reads (`Rvalue.FieldBorrow`, `lower.nz`, `read_borrowed` in `ops.nz`);
- the checker's crossing rule. A `Vec`, so a `Box`, never crosses into a task, by argument,
  capture or channel (`N0321`, `compiler/sema.nz`).
- the cycle bans (`N0336`, `N0359`), so box graphs are trees and DAGs;
- immutable boxes. A box's value is written once, by `box_fill`, before anyone else sees the box.

The memory constitution leaves the mechanism open. Rule 4 says "reference counting, an escape
analysis, and a region scheme all satisfy it" (`docs/user/spec.md`). So none of this changes the
language.

## What Changes

Four slices, cheapest high gain first. Each is one change with its own commit, tests, self-build
and quiet-window A/B. The order and the weighing are in design.md, *Alternatives and order*.

- **P1: borrowed reads.** A payload read from a value that outlives the binding becomes a borrow,
  as `FieldBorrow` already is for record fields: no retain and no drop. `box_get` of a box that
  outlives its result, used only as a borrow, also becomes a borrow. Boxes are immutable, so the
  bits cannot change under the borrow. MIR and LIR change; the runtime does not, so there is no
  ABI bump. Expected: most of the per-node count traffic in `check` goes (about a dozen count steps
  per inner node). This is an estimate, to be measured.
- **R1: regions for values that die together.** A call whose result is a region-closed value (a
  tree of boxes over plain data) gets the result's boxes from a region. The result must be used
  only as a borrow and must not escape (escape analysis, design *R1*). Region allocation is a bump
  inside a chunk. The region is freed all at once where the result is dropped, on the normal and
  the failure paths alike. The producer is cloned with a hidden region parameter (`make@r`). The
  frame holds the region header, a new MIR local type `Region` (like `Tasks`), and a new `region`
  runtime unit holds the chunks. Region boxes get a sentinel count, so the existing
  `nz.box_retain` and `nz.box_release` work on them unchanged and never free them one by one. This
  is runtime ABI 65, or the next free revision when it lands (draft #94 named 63 before 64 was
  taken). Expected: the per-node free path and most of the allocation cost go. Estimate: 1.5–3x
  on binary-trees after P1, to be measured.
- **H: smaller nodes.** First, a niche layout for an enum whose one payload-carrying variant
  starts with a handle that is never null and whose other variants carry nothing. `Tree` becomes 16
  bytes and its box 24. Second, 8-byte size classes up to 64 bytes in the object allocator, so a
  24-byte box is not rounded to 32. Expected: binary-trees' box bytes drop by a quarter in a region
  and in the size classes. There is no gain under the counted heap, because macOS's `malloc`
  rounds 24 bytes to 32. This is a layout change, so the LIR of every program with such an enum
  differs from the seed's.
- **P2: in-place reuse (Perceus).** When a uniquely held box is dropped and a box of the same block
  size is made later on the same path, the block is reused. The test is dynamic (count 1) and sound
  because a box's count is plain and a box never crosses a task. This adds `nz.box_reuse`, so it is
  an ABI bump. Expected: nothing on binary-trees (it frees and allocates in different functions)
  and nothing on fib, words, nbody or channels. It needs a program of its own before it is built
  (task 5.1). Nazm parameters are borrowed, which rules out Koka's usual pattern (reuse a consumed
  argument). See *Open questions*.

Not proposed: a Goose-style per-scope data stack in place of R1's chunk lists (design,
*Alternatives*), dropping the count word from region boxes (needs region-typed boxes, design *R3,
not proposed*), and regions for values holding strings, vectors or closures (R1 refuses them; a
later slice could add a drop list).

## Capabilities

### New Capabilities
- `region-allocation`: borrowed payload and box reads; region allocation of region-closed values
  that do not escape, freed at once; a niche enum layout and 8-byte size classes; in-place reuse of
  unique boxes.

## Impact

- **Toolchain only.** `toolchain/pipeline/`:
  - `lower.nz` (P1's payload borrows);
  - new passes `borrows.nz` (P1), `regions.nz` (R1) and `reuse.nz` (P2), each after `moves.nz` and
    before `verify.nz` in `main.nz`;
  - `mir.nz` (the `Region` local type; `PayloadBorrow`);
  - `verify.nz` (the new checks);
  - `mutants.nz` (one kind per check);
  - `ops.nz` (lowering of the new rvalues and primitives; H's niche layout with `lir.nz`'s `lay`);
  - `rtbox.nz` (the `region` unit, `nz.box_reuse`, the 8-byte classes, `rb_abi_revision`);
  - `rtgen.nz` (`Needs.regions`);
  - `objcache.nz` (the revision and the digest);
  - `lldebug.nz` (H's layout in debug info);
  - `cost.nz`, if `nazm explain-cost` prices box reads or frees.
- **The seed is frozen** (decisions 2026-11-05). `crates/nazm-mir`, `crates/nazm-lir` and
  `crates/nazm-runtime` are not changed. A seed that matched would need the same passes in
  `nazm-mir`, the lowering in `nazm-lir` and the `region` unit in `nazm-runtime`. From each slice
  on, the shipped toolchain's MIR, LIR and runtime units differ from the seed's for programs the
  slice applies to. The printing modes (`mir`, `lir`, `ops`, …) keep the seed's form unless
  `--borrows`, `--regions` or `--reuse` is given. A build turns each pass off with `--no-borrows`,
  `--no-regions` and `--no-reuse`, both for the A/B and for the seed comparisons in
  `toolchain/pipeline/tests/run.sh`. This is the scheme `--moves`/`--no-moves` and
  `--seed-boxes` already use.
- **Users.** No syntax, no annotation, no new diagnostic and no `unsafe`. Output, failures, exit
  status and the memory report (`NAZM_MEMORY_REPORT=1`) stay those of the seed's build on every
  program in the self-build's corpus.
  - Peak memory can be higher under R1: a region keeps what the producer made until the result is
    dropped, and today that is also when the tree dies. Measured in task 6.
  - Under a heap limit, R1 reserves region chunks through the counted heap, so `N0406` can come up
    to one chunk earlier than the seed's build. This is open question 1.
- **Docs.**
  - `docs/internal/architecture.md`: a new §7.123.
  - `docs/user/stability.md`: the toolchain's runtime ABI row.
  - `docs/user/performance.md`: after measurement only.
  - `docs/user/spec.md`: no change; rule 4 already allows this.

## Open questions for the copyright holder (direction level)

1. **Regions under a heap limit.** host-run only admits counted-heap builds, so every host
   measurement and every host-run stage is in this configuration. Options:
   - (a) Region chunks are reserved through the counted heap, so a program may stop with `N0406`
     up to one chunk (at most 1 MiB) per live region earlier than the seed's build. Recommended.
   - (b) Exact per-box reservation through a new counted-heap entry. This edits the counted heap
     (`count_heap`) and so falls under the host-run withdrawal condition on counted-heap changes.
   - (c) No regions under a heap limit. Then host-run can only measure R1 in the configuration it
     does not change, and the no-limit configuration needs your quiet-window procedure, as the
     language study used.
2. **Peak memory against speed.** R1 is restricted so that each region box lands in the
   producer's result on every path, so a region holds no garbage beyond what the result itself
   holds. Is a program whose peak rises because a region frees later than per-node freeing would
   acceptable, if the A/B shows it? Or must R1 never raise peak RSS on the bench set?
3. **Owned parameters for reuse (P2).** Nazm parameters are borrowed, so `map(tree)`-style
   functions cannot reuse their input. Should the toolchain clone a callee with an owned parameter
   when the caller passes its last reference (an internal `f@own`, like `f@r`)? Or should P2 stay
   limited to owned locals, or be dropped until a program shows the need?
4. **The seed comparisons that differ by design.** As with `small-object-allocator` 5.1: accept
   that MIR, LIR and the runtime units differ from the seed's for programs these passes apply to,
   with the seed comparisons taken with the passes off, and `expected.txt` digests for the rest?

### Decided 2026-12-19 (under the 2026-10-20 decision policy: detail-level, decided and logged)

1. **(a)**: region chunks are reserved through the counted heap. A program may stop with `N0406` up
   to one chunk earlier than the seed's build. This is documented in the stability notes when R1 ships.
2. A slice may raise one bench program's peak RSS by **at most 10%**, and only when its A/B shows a
   speed gain. binary-trees' peak must fall (R1 + H). A larger rise needs the holder's decision.
3. P2 reuse applies to **owned locals only**. There are no `f@own` clones until a bench program shows
   the need (task 5.1).
4. **Accepted**, as with `small-object-allocator` 5.1: the seed comparisons are taken with the passes
   off, and `expected.txt` digests cover the rest.
