## Context

`performance-leadership/design.md`, *Binary-trees: memory and the release path* and *What is left*,
is the evidence; `docs/internal/architecture.md` §7.119 (the small-block heap) and §7.120
(whole-program optimisation) are the laws this builds on. The seed is frozen: every change is in
`toolchain/`, and `toolchain/pipeline/rtext.nz` stays the generated copy of the seed's runtime
texts (`runtime_text.py --check` holds it). What the toolchain adds to the runtime lives in a file
of its own, `toolchain/pipeline/rtbox.nz`, the source of truth for it.

## B — the one-block box

**Layout.** A box is one block of `8 + size(T)` bytes: `{ i64 count, T value }`. Every Nazm layout
has an alignment of at most 8 (`lir.nz`, `lay`), so the value is at 8 for every `T`. The handle is
the block's address; it is never null once made.

**Operations** (`ops.nz`). `one_box(lo, T)` is true for every box except one of a record laid out
field by field (`--layout soa`), which keeps the sequence path unchanged.

| operation | before (a `Vec` of one) | after |
| --- | --- | --- |
| `box_fresh` | `nz.seq_new` + `malloc(size)` | `nz.box_new(8 + size)`: allocated, count 1, one sequence counted; null is `N0406` |
| `box_fill` | write at `data`, length 1 | write at `h + 8` |
| `box_get` | `vec_get(h, 0)` | read at `h + 8`, by the element's law (its own copy) |
| retain | `nz.arr_retain` (count at 24) | `nz.box_retain` (count at 0) |
| release | `nz.vec_release(h, f, stride, q)` | `nz.box_release(h, f, 8 + size, q)`; `f` null when `T` owns nothing |
| `==` | helper `vec.T`: lengths, then elements | helper `box.T`: same block, or the values equal |

The helpers are keyed `box.T`, not `vec.T`, so a `Box[T]` and a `Vec[T]` in one program get their
own. LIR still names the type as before (`Box[T]`), and `--ops` shows the new calls.

**Release.** `nz.box_release` is the null test and the decrement (plain: a box, like a sequence,
never crosses a task, `N0321`); after the last reference it calls `nz.vec_free(h, f, -(8 + size),
q)`. A negative stride is a box: `nz.vec_free` queues it or empties it exactly as a sequence, so a
chain of a million boxes is freed with the stack its type bounds (R1a, runtime ABI 29), and
`nz.vec_drain`'s box path releases the value (when `f` is not null) and gives the block to
`nz.obj_free(h, 8 + size)`, counting one sequence reclaimed. The box path is added to `vec_drain`
only in a program that has a box (`Needs.boxes`), so every other program's runtime is the seed's,
byte for byte.

**Memory report.** Unchanged: a box is one sequence allocated (in `nz.box_new`) and one reclaimed
(in `vec_drain`), as `nz.seq_new` and `vec_drain` counted it before. The interpreter counts it so
too; the self-build's corpus compares the two.

## A — the object allocator

**Contract.** `nz.obj_alloc(n) -> ptr` (null when refused) and `nz.obj_free(p, n)` with the same
`n`. The caller states the size at both ends, so the block carries no header. Only generated code
for boxes and the box path of `vec_drain` call them.

**Three definitions, chosen where the small-block heap is chosen** (§7.119):

- **Small** — a hosted executable with no heap limit, no prebuilt runtime, no `--lib`, no C. Blocks
  of 1 to 256 bytes are in sixteen classes of 16 bytes; larger ones go to `malloc`/`free` (that is,
  the small-block heap's large path). Each thread has a free list and a count per class
  (`thread_local`; plain globals in a program of one thread). An empty list is refilled from the
  shared list if it has a batch, else from a new 16 KiB chunk cut into blocks of the class. A freed
  block goes on the freeing thread's list. In a program of more than one thread, a list that
  reaches two batches (2 × 128 blocks) gives one batch to the shared list of its class, under a spin
  lock; so a thread that only frees what others allocate keeps at most two batches, and what it
  gives back is used by the next thread to run dry. A program of one thread has no bound, as
  `SMALL_KEPT_ONE_THREAD`. Chunks are never given back to C: what a program's boxes held at their
  peak stays reserved for its boxes until it exits (written down; a program that frees a large tree
  and then allocates strings does not reuse it).
- **Counted** — under a heap limit: `nz.obj_alloc(n)` is `malloc(n)` and `nz.obj_free` is `free`,
  which the counted heap's renaming makes `nz.heap_malloc`/`nz.heap_free`. Every byte a box holds is
  reserved before it exists, and the counted heap's text (`heap.rs`, `count_heap`) is unchanged, so
  the host-run withdrawal condition on counted-heap changes does not apply. `N0406` is unchanged:
  the same message, the same status, at the allocation that passes the limit.
- **Plain** — anywhere else (a program that calls C, a library, a prebuilt runtime, a board):
  C's `malloc`/`free`.

**Preemption.** In a program with more than one thread, `nz.obj_alloc`, `nz.obj_free` and the
refill are `noinline` (as §7.119's functions): a task preempted inside generated code may resume
on another worker, and a thread-local address must not be held across that. In a program of one
thread they may be inlined by whole-program optimisation (§7.120).

**Cross-thread blocks.** A box never crosses a task (`N0321`), but a task may run on more than one
worker in its life, so a block can be allocated on one thread and freed on another. That is safe:
lists hold blocks, not ownership by thread, and the batch hand-off bounds what one thread keeps.

**What is not done here.** Sequence headers, strings and closures keep the small-block heap with its
header; moving them to sized frees is a later step once B and A are measured (task 4.2).

## The runtime ABI revision

The rule (`crates/nazm-runtime/AGENTS.md`): a runtime contract change bumps the revision, with its
history line and its `docs/user/stability.md` row. The seed's constant is frozen at 51, and the
Nazm side read it from the generated `rt_abi_revision()`. From this change the toolchain's revision
is `rb_abi_revision()` in `rtbox.nz`, **52**, with the history line there:

> 52 is the small-object allocator (2026-11-28): a box is one block `{count, value}` made by
> `nz.box_new`, kept by `nz.box_retain` and `nz.box_release`, freed through `nz.vec_free` with a
> negative stride (the block's size) and `nz.obj_free`; `nz.obj_alloc`/`nz.obj_free` in a new `box`
> unit.

The object cache's configuration and the runtime digest (`objcache.nz`, whose digest also covers
the `box` unit) and `pipeline runtime-abi` read it there. A runtime artifact built at 51 is another
runtime: its key differs and the build makes its own. `nazm inspect` (`capdata.nz`, generated from
the reference binary but for this one member) and `nazm reload-check` (`reload.nz`) print
`rb_abi_revision()` too (task 5.2). `docs/user/stability.md`'s `Runtime ABI` row is held to the
seed's constant by the seed's own test (`crates/nazm-cli/tests/docs.rs`, frozen with the seed), so
the toolchain's 52 is a row of its own beneath it, which the toolchain's harness
(`toolchain/harness/cli/docs.nz`) holds to `nazm inspect`.

## The comparisons with the seed after the freeze (task 5.2)

The seed stays the oracle for every byte the toolchain has not changed on purpose:

- `toolchain/pipeline/tests/run.sh` takes every comparison with the seed with the pipeline's
  `--seed-boxes` (a box lowered as the seed's sequence of one: `seed_box_fresh`, `seed_box_fill`,
  and `one_box` false) and its object keys and runtime digest with `--seed-runtime` (revision 51, the
  digest without the `box` unit and the release queue's box path). So every input, box programs
  included, is still compared byte for byte, MIR, LIR, debug text, runtime units and object keys.
- What is the toolchain's own is held to `toolchain/pipeline/tests/expected.txt`: its runtime
  identity (`pipeline runtime-abi`) and, for the three box programs of `boxes.sh`, SHA-256 digests of
  the pipeline's LIR text and runtime units, by default and with a stack size and a heap limit
  (`EXPECT=write` writes it again; a change to it is reviewed as a runtime change). Digests, not the
  texts, keep the file small; the texts are one `pipeline ops` away.
- `rtext.nz` is held to the crate's texts by `runtime_text.py --check` except the functions its `OWN`
  list names, which a change since the freeze edits in `rtext.nz` directly (the fan-in design's D1);
  the allocator edits none, so the list starts empty.
- `nazm inspect`'s and `nazm reload-check`'s `runtime_abi` are held to `rb_abi_revision()` by
  `toolchain/commands/tests/runtime-abi.sh`, which both self-builds run on their last stage (as
  `linux-build.sh` holds the Linux answers); `inspect.sh` and `commands/tests/run.sh` re-point the
  reference's member to that revision and compare every other byte.

## M — moves in MIR

MIR already has `Rvalue::Move` and `Stmt::Drop`; lowering (`lower.nz`) emits `Copy` for every read
of a place and a `Drop` of each owning local at its scope's end and on each unwind path. The pass,
after lowering and before the validator:

1. For each owning local `l` (a type with a release) that is not a parameter the caller still owns,
   compute on the control-flow graph, backwards, whether `l` is *used* after each point — a use is
   any operand or rvalue naming it except `Drop(l)`.
2. An `Assign(t, Copy(l))` at a point after which `l` is not used on any path, and from which every
   path reaches exactly one `Drop(l)` (normal and unwind edges alike) that no other path reaches
   without passing this assignment, becomes `Assign(t, Move(l))`; those drops are deleted.
3. Anything else is left as it is: a conditional drop is never introduced (no drop flags).

The validator (`verify.nz`) already checks ownership; it must accept the moved form and catch a
drop after a move (new mutants). The pipeline's MIR then differs from the seed's for most programs,
so the MIR comparison with the seed is taken with the pass off (`--no-moves`, the pipeline's own
switch) and the moved MIR is checked by the validator, the self-build and the corpus.

**As built (task 3.1–3.2, `toolchain/pipeline/moves.nz`).** Three refinements of the rule above,
each logged (decisions-log, 2026-11-29):

- *Failure blocks keep their drops.* A failure block is shared by every failing statement of the
  function and drops every owning local, ones never assigned included: LIR's `drop` releases what the
  local holds and clears it, and LIR's `move` clears the local it takes from, so a drop of a moved
  local releases nothing. The rule's "exactly one drop … that no other path reaches" is therefore
  applied to the source paths (through `return` and `exit` alike); on a failure path from the copy,
  nothing may name the local but a drop. Without this, any call between the copy and the drop (the
  common case: a value passed on) would keep the copy.
- *Excluded locals:* parameters, task lists, a closure's captures, a local a field borrow writes,
  and the local it borrows from (a borrowed field points into the value a move would hand on, and
  could outlive it).
- *Where it runs:* in `pipeline build` (what `nazm build` generates) and `pipeline mutants`; the
  printing modes (`mir`, `lir`, `ops`, `tables`, `runtime`, `cost`, …) print the seed's MIR and what it
  lowers to unless `--moves` is given, so `nazm mir`, `nazm lir`, `nazm explain-cost` and every
  comparison with the seed are unchanged; `--no-moves` turns the pass off in a build too (for the A/B
  of task 4.1).

The validator gains a state, *moved* (empty because a `move` took the value on every path): a read
of it is "after a move took its value", and a `drop` of it in a source block is a defect (a failure
block's is not, as above). Two mutants hold it to that (`mutants.nz`, kinds 5 and 6): a `drop` added
after a `move`, and a `copy` made a `move` where its block reads the local again.

## Risks

- **A stale assumption that a box is a `Vec`.** Every place `ops.nz` treats a `vec` kind is
  checked: retain, release, equality, the helper key, `box_get`. The interpreter runs Core IR and is
  unaffected. The self-build's corpus is the oracle, with new box programs added to it, built with
  and without a heap limit and run with the memory report.
- **Memory never returned.** Written above; a program dominated by boxes then by other data peaks
  higher than with the old heap. Measured in task 4.1.
- **Seed comparisons.** Listed in the proposal; programs without boxes keep byte-identical units.
