## Context

The evidence is in the proposal (*Why*). The laws this builds on:
- `docs/internal/architecture.md` §7.119 (the small-block heap), §7.120 (whole-program
  optimisation), §7.121 (one-block boxes and the object allocator) and §7.122 (supervision);
- the memory constitution in `docs/user/spec.md`. Rule 2: parameters are borrowed. Rule 4: the
  mechanism is free. Rule 5: crossing is decided by kind.

The seed is frozen, so everything below is in `toolchain/`. Runtime additions go in `rtbox.nz`
(the toolchain's own runtime file), never in the generated `rtext.nz`, whose `OWN` list stays
empty for this change.

### What the toolchain does today, step by step, for one binary-trees node

`bench/compare/nazm/bintrees.nz`: `make` builds
`Tree.Node(left: box_new(make(d - 1)), right: box_new(make(d - 1)))` and `check(t)` matches and
recurses on `box_get(l)` and `box_get(r)`.

| step | MIR (`lower.nz`) | LIR and runtime (`ops.nz`, `rtbox.nz`) |
| --- | --- | --- |
| make the box | `Primitive("box_fresh")`, `Primitive("box_fill")` | `nz.box_new(32)` → `nz.obj_alloc(32)`, count 1, `nz.seq_allocated` += 1; the value stored at 8 |
| match in `check` | `Switch` on the borrowed parameter, `Payload` for `l` and `r` | `read_owned`: `nz.box_retain` on each |
| `box_get(l)` | `Primitive("box_get")` into a temporary | `read_element`: the `Tree` copied out, its two boxes retained through the `ret` helper |
| end of the arm | `Drop` of the temporaries and of `l`, `r` | the `vel` helper and `nz.box_release` on each: decrements that never reach 0 |
| drop the tree | `Drop` of the result in the caller | `nz.box_release` → at 0, `nz.vec_free(h, vel, -32, q)` → the queue → `nz.vec_drain`'s box path → `vel` on the value → `nz.obj_free(h, 32)`, `nz.seq_reclaimed` += 1 |

In the small configuration `nz.obj_alloc` and `nz.obj_free` are a free-list pop and push
(`rb_obj_small`). Under a heap limit they are `malloc` and `free`, renamed to the counted heap
(`rb_obj_plain`). Depth 19 retires about 234 instructions per node with no limit (Goose: 28).

## P1: borrowed reads

**Rule.** In MIR, after `moves`, a new pass `borrows.nz` rewrites two reads into borrows:
- `Assign(d, Payload(base, …))` becomes `Assign(d, PayloadBorrow(base, …))`, a new rvalue that
  lowers like `FieldBorrow` through `read_borrowed`;
- `Assign(d, Primitive("box_get", [b]))` becomes `Primitive("box_get_borrow", [b])`, which copies
  the bits at `h + 8` with no retain.

It does so when all of the following hold:
1. The read's *root* is a parameter, or an owning local that nothing writes, moves or drops between
   the read and the last use of anything borrowed from it. The root is found by following `base`
   and `b` back through earlier borrows. A parameter lives for the whole call (rule 2).
2. Every use of `d` is a borrow use:
   - an argument of a `Call` (arguments are borrowed);
   - the base of a `Field`, `FieldBorrow`, `Payload` or `PayloadBorrow`;
   - a `Switch` scrutinee, an operand of `Compare` or `Hash`, the source of `box_get` or
     `box_get_borrow`;
   - a `Copy` into another local that itself meets this rule.

   Any other use keeps the read owned: `Return`, a `Variant`, `Record` or `box_fill` operand,
   `SetField`, `SetElement`, `Spawn`, `Closure`, a `Move`, or a primitive outside the list.
3. `d` is not a parameter, a task list, or a field-borrow base.

A borrowed local is not owning. It has no `Drop` on any path, failure blocks included, the same as
a `FieldBorrow` local today (`mutants.nz`, `owning`).

**Why it is sound.** A box's value is written once, by `box_fill`, before the box is shared, so
the bits a borrow copied cannot change while the root lives. The root lives because condition 1
holds on every path, and a parameter lives because the caller keeps it (rule 2). No value moves
between tasks (`N0321`), so no other thread touches the root.

**Validator** (`verify.nz`):
- a borrowed local has no `Drop`;
- every use of a borrowed local is a borrow use;
- on every path, a borrow's root is not dropped, moved or written while a borrow derived from it
  is live. This is a backward liveness pass over borrow locals, using `moves.nz`'s machinery.

**Mutants** (`mutants.nz`, new kinds):
- 7: a borrowed local returned;
- 8: the root's drop moved before the borrow's last use;
- 9: a borrowed local stored into a `Variant`;
- 10: a `Drop` added for a borrowed local.

**Expected.** In `check`, the retains and releases of `l` and `r` and of both `box_get` copies go:
about a dozen count steps and four helper calls per inner node. This is an estimate. The move pass
removed fewer pairs and measured 0.7–2.2%. No runtime change and no ABI bump. The seed comparison
is taken with `--no-borrows`.

**As built (tasks 1.1–1.5, `toolchain/pipeline/borrows.nz`).** Where the code differs from the rule
above, and what the rule left out:

- **One assignment.** The rule does not say that the read must be all that assigns `d`. It must be: a
  local read from a box on one arm of an `if` and built on the other owns the built value, and with
  its drops deleted that value leaks. The pass takes a local with exactly one assignment, and the
  validator refuses a borrowed local that anything but a borrow assigns.
- **Every link, not only the root.** A borrow is refused when *anything* it was read through is
  dropped, moved, assigned or written into while it is live, field borrows included. So
  `box_get(p.first)` is borrowed from `p`, and `p.first = ...` ends it: a write into a field is a write
  of the root. A read refused for this becomes an owner itself, whose drop then ends what is borrowed
  from it, so the rest are checked again until nothing changes.
- **Every edge.** Liveness follows failure edges and loops' back edges. On a failure edge the
  statement's own write or move is taken to have happened, which refuses a little more than needed.
  A `defer` that reads through a borrow on the way out of a failing task is covered this way
  (`sched/cases/sv.borrowed_reads`).
- **Payloads have their own reason.** "Written once by `box_fill`" is about boxes. A payload is sound
  for another reason: it is read from a local of this frame, which no other handle can reach, and
  which the pass has checked nothing writes. A `Vec` or a `Cell` read through a borrowed handle is
  still read by its own primitive, which takes a reference, so what another handle writes into
  it is never borrowed.
- **Strings do cross tasks**, by their atomic count, so "no other thread touches the root" is not
  quite the reason. The reference the root holds is this frame's, and no other task can give it back.
- **Append in place** is the one operation that reads a count (`str_append`, count 1). It is only ever
  `s = str_append(s, ...)` on a local that holds a reference of its own, and a borrow's root holds
  another, so the count it sees is above 1 with the borrow as without it. The choice, and the
  strings the memory report counts, are the same. P2's reuse test needs the same argument.
- **Condition 3 against condition 2.** The base of a `FieldBorrow` is a borrow use in condition 2 and
  excluded in condition 3. It is accepted: the exclusion is the move pass's, where a move clears the
  base. Here nothing clears it, and the field borrow is one more link that is checked.
- **Copies.** A copy of `d` into a local that does not itself meet the rule keeps `d` owned, as the
  rule says. Soundness does not need this, since the copy takes a reference of its own.
- **A read that owns nothing** (an `Int` payload) is left as it is.
- **The scrutinee's own copy stays.** `match t` on a parameter first copies `t` (`_s = copy _t`), and
  the payloads are borrowed from that copy. In `check` this is the one retain and release that is left
  per node. The pass rewrites two kinds of read, and a copy is neither.
- **The validator works forwards**, not backwards as written above: a borrow stands from its read
  until something it was read through is gone, and a read after that is refused. It shares no code
  and no direction with the pass, so a mistake in one is not repeated in the other. It follows field
  borrows too, which nothing checked before.
- **Mutant 8** puts a drop of the root before the use and leaves the root's own drop where it was: a
  drop of an empty local is no fault, so the borrow check alone can catch it. Kinds 7 to 10 count as
  caught only when the validator says the sentence of the check they are for, and `pipeline mutants`
  says for each kind how many were made.
- `--seed-boxes` turns the pass off, since the seed's box has another layout.

## R1: regions for values that die together

### The idea

A *producer* is a function whose result's boxes are all made during the call. A *consumer site*
is a call to a producer whose result is used only as a borrow and is dropped all at once. At such
a site the toolchain:
- opens a region in the caller's frame;
- calls a clone of the producer (`f@r`) that takes the region as a hidden first parameter and makes
  the result's boxes from it;
- frees the region where the result is dropped, normal and failure paths alike.

Box types below are spellings. `BT(T)` is the set of `Box[U]` types reachable from `T` through
fields, variants, array elements and box values.

### Region-closed types

`T` is region-closed when everything it owns is a box in `BT(T)` or plain data: `Int`, `Bool`,
numbers, and records, enums and arrays of these. A `Str`, `Vec`, `Ints`, `Strs`, `Bytes`, `Chan`,
closure, handle, `TaskStart`, `TaskHandle` or `Atomic` anywhere inside makes `T` not region-closed.
R1 handles only region-closed types. Freeing a region then never needs to release anything outside
it. `Tree` is region-closed.

### Producers (the escape analysis, callee side)

`f` returning `R` is a producer when:
1. `R` is region-closed;
2. no parameter type of `f` and no capture can hold a type in `BT(R)`. Statics hold only numbers,
   `Bool`s and atomics (`spec.md`, `statics`). So every `BT(R)` value in the result was made during
   the call;
3. every `box_fresh` of a type in `BT(R)` whose handle *may* reach the return value *must* reach it
   on every path to a normal `Return`. Reaching it means being filled into a box, `Variant` or
   `Record` that itself reaches it, or being returned. Those boxes are the *region boxes*. A
   `box_fresh` that cannot reach the return stays a heap box. A `box_fresh` that may but need not
   reach it makes `f` not a producer;
4. every call in `f` whose result type meets `BT(R)` and may reach the return value is to a producer
   (computed as a fixpoint over the call graph; recursion is allowed), and it must reach the return
   on every path, as in 3.

Condition 3 is what bounds memory. A region holds only what ends up in the result, so a region is
never larger than the tree it frees (proposal, open question 2). A producer with a loop that
overwrites a result-bound local fails 3 and is not cloned.

The clone `f@r` is `f` with `box_fresh` of region boxes made `Primitive("box_fresh_in", [r])` and
calls to producers made calls to their clones with `r` passed on. Each producer is cloned once, and
only if some consumer site needs it.

### Consumer sites (the escape analysis, caller side)

At `Assign(v, Call(f, args))` with `f` a producer for `R`, let `A` be the smallest set of locals
that contains `v` and also:
- the target of any `Copy` or `Move` of a local in `A`;
- the target of any `Payload`, `PayloadBorrow`, `Field`, `FieldBorrow`, `box_get` or
  `box_get_borrow` read from a local in `A`, if that target's type meets `BT(R)`.

The site is accepted when:
1. every use of a local in `A` is one of:
   - a borrow use as in P1, where for a `Call` argument the callee's result type and every other
     parameter type cannot hold a type in `BT(R)`, and the callee is not reached by
     `CallIndirect`;
   - a `Drop`;
   - a read listed above.

   This refuses `Return`, a constructor operand, `box_fill`, `SetField` and `SetElement`, `Spawn`,
   `Closure`, every channel primitive, and any primitive not on an allowlist.
2. there is a set of program points, the *free points*, one on every path from the call to the
   function's exit, at each of which no local in `A` is live. Each is placed at the `Drop` of the
   last local of `A` that dies there.

The callee condition in 1 is type-based. A callee can only keep a region box by returning it or
storing it into something reachable from another argument. It cannot keep the borrowed argument
itself (rule 2), and statics hold no boxes. So if neither its result type nor its other parameters'
types can hold a `BT(R)` type, nothing from the region outlives the call. `check(t: Tree) -> Int`
passes. So would `size(t: Tree, acc: Vec[Int]) -> Int`, because `Vec[Int]` cannot hold a `Box[Tree]`.

### MIR and LIR

- A new local type `Region`, like `Tasks`. It is a 32-byte frame slot `{cur, end, chunks, count}`,
  zeroed at function entry, and owning.
- `Primitive("region_open", [r])` before the call. `Primitive("region_free", [r])` at each free
  point, replacing the `Drop` of the dying local of `A`. Every `BT(R)` box that local owns is in
  the region, and plain data needs no release.
- The failure blocks drop every owning local (`moves.nz`, *As built*). The `Region` local's drop
  is `nz.region_free`. Freeing an unopened or already freed (zeroed) header does nothing, as
  dropping a never-assigned local releases nothing.
- `box_fresh_in` lowers to an inline bump with the slow path out of line:
  `p = cur; q = p + round8(8 + size); if q > end { p = nz.region_grow(r, n) }`. Then the count is
  set to the sentinel 2^62 and `nz.seq_allocated` += 1 (plain in a program of one thread, atomic
  otherwise, as `rb_count`). The block is `8 + size(T)` bytes with no class rounding.
- **The sentinel.** Every existing box operation works unchanged on a region box:
  - `nz.box_retain` adds one;
  - `nz.box_release` subtracts one and never reaches 0, so it never calls `nz.vec_free`;
  - equality compares blocks and then values;
  - `box_get` reads at 8.

  So `check` needs no clone and does not need to know whether its tree is in a region. P2's
  uniqueness test (count 1) never succeeds on a region box.
- **The memory report.** A region box counts as one sequence allocated when it is made, and
  `nz.region_free` adds the region's count to `nz.seq_reclaimed`. The report at exit equals the
  seed's build. Ending the program while a region is live leaves the same boxes unreclaimed as
  the seed's build would. The interpreter is unchanged (it runs Core IR); the corpus compares the
  two.

### The `region` runtime unit (`rtbox.nz`)

- `nz.region_grow(r, n)`. A new chunk of `max(16 KiB, 2 × the last)`, at most 1 MiB, or a chunk of
  its own for `n` above a quarter of that. The chunk is linked through its first word and the
  block returned.
- `nz.region_free(r)`. Walks the chunks, adds `count` to `nz.seq_reclaimed` and zeroes the header.
  Chunks go to a per-thread chunk cache of at most 8 MiB, and past that to `free`. Chunks taken
  from the cache are reused before `malloc` is asked.
- **Configurations**, chosen as the object allocator's are (§7.121):
  - *small* (hosted, no heap limit, no C): the cache. Thread-local, `noinline` in a program with
    more than one thread (§7.119's preemption rule); plain globals, inlinable, in a program of one
    thread.
  - *counted* (a heap limit): no cache. Chunks are `malloc` and `free`, renamed to the counted
    heap, so every chunk byte is reserved before it exists, `N0406` stays the counted heap's
    message and status, and host-run's ceiling holds. The difference is that `N0406` can come up
    to one chunk earlier than the seed's build. This is open question 1; this design takes option
    (a).
  - *plain* (C, `--lib`, a prebuilt runtime, a board): `malloc` and `free`, no cache.
- `Needs.regions` links the unit only into a program with a consumer site. Every other program's
  units stay byte for byte as before.

### Tasks, supervision, channels

- **A region never crosses a task.** Region values are box values, and a box never crosses into a
  task by argument, capture or channel (`N0321`; channels `N0390`). The consumer analysis also
  refuses a `Spawn` argument and every channel primitive. The validator re-checks this, so it
  holds even if the checker's rule were weakened.
- **The header lives in a frame.** A pool task's frames are saved and put back at the same
  addresses (copied stacks, runtime ABI 40), so the hidden `ptr` to a header stays valid when its
  task parks and resumes, on any worker. Only that task dereferences it.
- **No thread-local pointer is held across a preemption point.** The chunk cache is reached only
  inside `noinline` runtime functions in a program with tasks. The bump fast path touches only
  the frame header.
- **Cancellation and kill** (SV2, SV3) leave through the failure edge, whose blocks drop every
  owning local, so they free the region. Deferred blocks run on that edge (`nz.sv_unwinds_defers`)
  before the frame's locals are dropped, as today.
- `scope` and `spawn` need nothing new. No region value can reach a spawned task, so a scope's
  join does not interact with region frees.

### FFI

- Only `Int`, `Bool`, `Str`, opaque handles, C-layout structs and export-name callbacks cross into
  C (`spec.md`, *Foreign functions v3*). No box crosses, so no region value reaches C. The
  consumer analysis refuses `foreign` calls with a region-derived argument anyway, which costs
  nothing.
- An export's body may be called from any thread, during or after a C call. A region it opens is
  on its own frame. In a program that calls C, R1 uses the *plain* configuration (no cache), so a
  foreign thread needs no Nazm thread-local state.

### Validator and mutants for R1

**Validator** (`verify.nz`):
- every `box_fresh_in` names a `Region` parameter or an opened `Region` local;
- every path from a `region_open` reaches exactly one `region_free` of the same local before
  another `region_open` of it or the exit (a failure block's drop counts);
- the consumer condition re-checked from scratch at every `region_free`: no local derived from the
  call's result is live after it, and every use of one is allowed;
- the producer conditions 2 and 3 re-checked for every clone. A region box is filled only with
  plain data or with region boxes and clone results.

**Mutants** (new kinds):
- 11: `region_free` moved before a later use of a derived local (use after free);
- 12: a `region_free` deleted (a leak, also caught by the corpus's memory report);
- 13: a region-derived local returned;
- 14: a region-derived local passed to a `Spawn`;
- 15: a borrowed call kept, but with a callee whose result type can hold the box type;
- 16: a heap box (a parameter's) filled into a region box in a clone;
- 17: a second `region_open` with no free between.

The validator must reject every one. The mutation campaign maps each kind to the check it tests
(mutation campaign law: new and responsibility-mapped mutants at the milestone gate).

### What the seed would need

The same consumer and producer analyses in `crates/nazm-mir`, the `Region` lowering and
`box_fresh_in` in `crates/nazm-lir`, and the `region` unit and `nz.region_*` symbols in
`crates/nazm-runtime`. None of this is done (frozen). Seed comparisons use `--no-regions`.

**As built (tasks 2.1–2.9, `toolchain/pipeline/regions.nz`).** Where the code differs from the text
above, and what the text left out:

- **When a region is freed.** "Where no local in `A` is live" and "where the result is dropped" are two
  places. The code frees right after the drop that gives up the last name of the *whole* value, which is
  where its boxes were freed before. Not earlier, though that would save memory, and not later.
- **A part that outlives the whole.** The text bounds a region by its tree but says nothing of
  `let l = left(t); t = Leaf; ...`: the one part would keep every box of the tree, which the old code had
  freed. The conservative rule was taken: a site is refused when any part still has an owner where the
  whole has none. Borrowed parts own nothing, so `match` on a tree is not refused. So a region never holds a
  box the old code would have freed, but for the room at the end of its chunks.
- **On some paths only.** A site is refused when at a drop it cannot be said whether the local holds the
  value (`let mut t = Leaf; if c { t = make(d) }`), or when one of its locals also holds something else. A
  path that leaves the function without a drop refuses it too.
- **A producer's loop.** "A producer with a loop that overwrites a result-bound local" is refused only when
  the value overwritten may be lost. `l = Cons(i, box_new(l))` puts each turn's list in the next one's box,
  so every box reaches the result, and it is accepted.
- **Only makers of many boxes.** A region costs a chunk. A producer that can make only a few boxes (it
  neither calls itself for its result nor makes boxes in a loop, nor calls one that does) is left alone.
- **Chunks start at 256 bytes, not 16 KiB.** A recursive function with a site has a region open in every
  frame, so 16 KiB each would take far more than the boxes did. A chunk is the largest power of two that is
  no more than all before it, from 256 bytes to 1 MiB; the header has a fifth word for their sum (40 bytes).
  What a region holds beyond its boxes is at most about what they take. `N0406` may come early by that much
  (decision (a)).
- **The cache is 8 MiB only in a program of one thread.** What a thread keeps is lost when it ends, and a
  program may start many, so with more than one thread each keeps at most 256 KiB.
- **On macOS a program of one thread keeps every chunk** (2027-01-01, task 2.10c). Chunks past the 8 MiB went
  to `free`. macOS leaves a freed chunk's pages with the process until the system wants them, and its `malloc`
  often gives the next chunk a new place, so the same bytes were held twice. Counted on `bintrees` at depth 18
  at the highest resident size: 28.0 MiB of chunks in use, and 26.5 MiB of freed ones, 26.0 of them still
  resident. The regions themselves ask for less than the boxes did (34.7 MiB at most at once, against 40.0). Kept,
  the chunks a program holds are what its regions held at once, as the box lists (§7.119) have always kept
  their blocks. Nothing is added where a box is made. It costs this: after its largest region a program
  does not give the chunks back, as it did not before regions. On Linux `free` does give them back (a program
  that makes one large tree and then a large vector peaks at 73 MiB, and at 130 if they are kept or there are
  no regions), and regions raise `bintrees` by 3% there, so Linux is left as it was; Windows was not measured.
- **Still so on macOS:** a program with more than one thread, and one with a heap limit, give their chunks
  back and can hold them twice. The limit's own count is of live chunks, so `N0406` is not earlier for it. It was not
  seen in the first A/B under a limit because the program without regions is larger there (48 bytes a box,
  not 32). Chunks of at most 16 KiB hold both kinds to what the boxes took (44 MiB), for up to 2.6% more
  instructions and 10 MiB more than the best case: a trade-off, not made. Measured (tasks, 2.10d): under a
  limit regions still take less than boxes did; with four busy threads and no limit, 10 to 18% more.
- **MIR.** The hidden parameter is the *last*, so an argument's place is the same in `f` and `f@r`.
  `region_open` takes nothing and its destination is the region; it emits no code, since the header is zero
  at a function's start and after each free. There is no `region_free`: a region is freed by `drop _r`, and
  the value's own drop stays before it, so the ownership check of the other locals needs no exception. In a
  failure block the region's drop is the last, after every drop that may reach into it.
- **`box_put`.** In a clone, a `box_fill` followed by the drop of its value is made one `box_put`, which
  moves the value in. Region boxes are never counted to zero, so the reference taken and given back for
  each child was work for nothing. The validator treats it as a move.
- **Deferred blocks.** A function whose failure blocks do anything but drop and join (a `defer` that runs on
  the way out) is neither a producer nor has a site: the block could end the program between a failure and
  the free, where the memory report would differ.
- **The bump** is `nz.region_box`, a runtime function. An LLVM unit gets a copy of it to inline
  (`available_externally`), as the counting functions are (`rb_inline_region_box`); with `--backend nazm` it
  is called.
- **Off** under `--seed-boxes` and `--layout soa`, where a box is not one block.
- **The validator** follows, forwards and through every failure edge, the set of places each local's boxes
  may have been made in: outside, in each region, or in one freed since. `regions.nz` works from types and
  owners instead. Beyond the four checks above it refuses a region freed later than its value, and, backwards
  from the `return`, a clone's box that may not reach the result.
- **Mutants** 18 to 23 were added: a free moved past the next statement, a region's box thrown away, a
  region's box of a string, a box of no region in a clone's result, a region not freed on failure, and a
  value dropped after `box_put` took it. Kind 14 cannot be made from a real `spawn`, since no task takes a
  box: the mutant starts a function that takes the tree.
- **What is left per node.** `match t` on a parameter still copies the scrutinee first (*P1*, as built), so
  `check` takes and gives back a reference to each child. That is the largest remaining cost in `check`.
- The runtime ABI is 72 (65 to 71 were taken), and the law is `architecture.md` §7.124 (§7.123 is the range
  analysis's).

## H: smaller nodes

- **The niche layout.** An enum is laid out without a tag when:
  - exactly one variant carries fields;
  - that variant's first field in layout order is a handle that is never null (`Box[U]`, `Vec[U]`,
    `Ints`, `Strs`, `Chan`);
  - every other variant carries nothing, and there is at most one such variant.

  The null handle in that slot is the empty variant; the size is that of the payload. `Tree` and
  `Option[Box[U]]` qualify. `lay` (`lir.nz`) and every place `ops.nz` reads or writes a tag
  change:
  - constructing a variant, `Switch`, `payload_offset`;
  - the `ret`, `vel`, equality and hash helpers;
  - `lldebug.nz`'s enum description.

  No enum crosses into C (`N0381`), so no C layout changes. The interpreter runs Core IR and is
  unaffected. `--no-niche` keeps today's layout for the seed comparison.
- **The 8-byte classes.** The object allocator's classes become 16, 24, 32, 40, 48, 56 and 64
  bytes, then 16-byte steps to 256 (19 classes; `rb_class`, `rb_obj_small`). The smallest stays
  16: a batch handed to the shared list is linked through its first block's second word
  (`nz.obj_spill`, `nz.obj_refill`). No entry's contract changes, but the runtime digest does.
- **Shrinking only the box's own header gains nothing.** The value must start at an offset aligned
  to 8 (`rb_value_offset`), so a 4-byte count still puts it at 8. The only shrink that pays is the
  value's own tag.
- **Expected.** A `Tree` box goes from 32 bytes to 24 in a region (bump, no rounding) and in the
  small configuration. Under the counted heap there is no change on macOS, whose `malloc` rounds
  24 to 32. On binary-trees that is a quarter fewer box bytes, about 32 MiB to 24 MiB for the
  stretch tree. Speed gains, if any, come from cache footprint.

### As built, 2027-01-01

The law is `docs/internal/architecture.md` §7.125. What differs from the above, or was open:

- **Any field may be the handle**, not only the first. Fields lie in the order of their names, so "the first"
  would make the layout hang on what a field is called: `Cons(head: Int, tail: Box[List])` has its box second.
- **An enum of one variant** with such a handle loses its tag too. There is nothing to tell apart.
- **Never null**: `Box`, `Vec`, `Ints`, `Strs`, `Chan`, `Chan[T]`, and the other handles of the same kind (the
  cells and chains of the library). Each place that makes one was read: a null is `N0406` before it is stored.
  Left out: a string, whose pointer nothing promises (so `Option[Str]` keeps its tag); function values, which
  are two words; `Select` and a task's handles, which no one boxes.
- **No niche in a niche.** `Option[Tree]` has a tag, for a null inside is already `Leaf`. A handle inside a
  record of the payload is not looked for: it would save a word in rarer programs, and each place that asks
  would have to walk the type.
- **Alignment.** Every layout asks at most 8: an `Int128` is laid at 8, and the LLVM text loads and stores it
  with `align 8`. `malloc`'s callers in the runtime ask no more either, and a region's blocks were 8 apart
  already. A tagless enum has its payload's alignment, 4 on wasm32 where it holds only 4-byte handles.
- **Classes: 8-byte steps up to 256** (32 of them), not 16-byte steps above 64. One rule needs no table and no
  branch: the class is `(n + 7) >> 3`, fewer instructions than before. The cost is more lists for blocks of 72
  to 256 bytes, each of which may hold a 16 KiB chunk.
- **Zeroed and moved-out locals.** All zero is the empty variant, and a drop of it does nothing. In an enum
  without an empty variant the drop still tests the handle, and does nothing when it is null.
- **A box whose value is not made yet.** `box_new(f())` takes the block and then calls `f`. Where `f` failed, the
  box was dropped with whatever its block had held, and a block used before held the handles of the last box: they
  were released twice. This is older than the niche: a program of safe code crashes that way in 0.13.2
  (`tests/language/cases/boxes-unfilled.nz`), and the tag only hid it while the block was new, for garbage is
  seldom a tag. `box_fresh` now writes the value as owning nothing, one null where there is no tag; a region's box
  needs it not, for its drop never looks inside.
- **Equality** compares a tag made from the handle. **Order** and **hash** do too, but no program reaches that:
  no type with such a handle has a derived order or hash.
- **`give`** looks for a second name through the same test. **Regions**: a count that starts at 2^62 is in the
  box, not in the handle, so nothing changes. **Debug information** describes integers, `Bool` and `Str` only, so
  `lldebug.nz` did not change. `--layout soa` lays a box out as a `Vec` of one, never null either.
- **Printing modes** keep the tag unless given `--niche`, as with the regions, so the comparisons with the seed
  hold. `pipeline lir --niche` prints `"niche":AT,"payload":0,"tag":null`.

What it saves, peak memory and instructions retired, built `--opt-level 2` on aarch64 macOS (not speed, which
task 3.4 measures):

| program | tag | no tag |
| --- | --- | --- |
| `bintrees` 18 | 34.7 MiB, 7.22 G | 27.0 MiB, 5.93 G |
| `bintrees` 18, `--no-regions` | 44.2 MiB, 13.97 G | 33.6 MiB, 12.23 G |
| `bintrees` 18, `--heap-limit 2G --no-regions` | 49.8 MiB, 31.97 G | 49.8 MiB, 30.22 G |
| lists of up to 1,000,000 boxes | 32.0 MiB, 1.12 G | 24.7 MiB, 1.05 G |
| the same, `--no-regions` | 42.2 MiB, 2.66 G | 32.0 MiB, 2.56 G |

Under a heap limit without regions the memory is the same, as expected above: a block is `malloc`'s, which gives
32 bytes for 24. With regions and a limit, the peak varies from run to run by more than the difference.

## P2: in-place reuse (Perceus)

**Rule** (`reuse.nz`, after `regions`). The rewrite applies when all of these hold:
- `Drop(x)` of an owning local `x` of a box type, with box bytes `n`;
- it is followed on every path by `box_fresh` of a type with the same `n`, in the same block or in
  one the drop's block dominates;
- nothing names `x` in between.

The `Drop` becomes `tok = Primitive("box_reuse", [x])` and the `box_fresh` becomes
`Primitive("box_fresh_from", [tok])`. `tok` is an owning local of a new type `Token`. Its drop,
used only by failure blocks between the two, is `nz.box_token_free`: `nz.obj_free` with one
sequence counted reclaimed.

**Runtime.**
- `nz.box_reuse(h, f, n, q)`: if `h`'s count is 1, release the value with `f` and the queue `q`,
  count one sequence reclaimed, and return `h`. Otherwise decrement and return null.
- `box_fresh_from` uses the block when it is not null (count 1, one sequence counted allocated),
  or else calls `nz.box_new`.

The memory report equals the seed's build. A plain count read is a sound uniqueness test because a
box's count is non-atomic and a box never crosses a task, so only the owning task's thread touches
it. A region box's sentinel is never 1, so its block is never reused.

**Limits.** Parameters are borrowed, so Koka's typical win (reuse of a consumed argument in
`map`-like functions) does not apply. Only owned locals do, such as a call's result consumed and
rebuilt in the same function. Open question 3 asks whether to add owned-parameter clones.
Reuse can raise peak memory, because a block is held across the code between drop and fresh; the
desk study cites the frame-limited reuse paper on this.

**Mutants:** reuse with a different `n`, and reuse where `x` is read after the drop.

**ABI:** `nz.box_reuse` and `nz.box_token_free` mean a revision bump.

## R3: count-free region boxes (not proposed)

A region box needs no count, which would make a `Tree` node 16 bytes, C's size. But every retain
and release site would then have to know statically whether a box is in a region: box types split
by region-ness and every function cloned over it. Cost XL. Revisit only if, after R1 and H,
binary-trees' memory is still the gap that matters.

## Alternatives and order

Gains are estimates from the code walk above. Each is measured before the next slice starts.

| option | binary-trees time | binary-trees memory | elsewhere | effort | ABI | verdict |
| --- | --- | --- | --- | --- | --- | --- |
| **P1** borrowed reads | the count traffic in `check`; est. −10 to −25% instructions | none | every program that matches on enums or boxes, the toolchain included | M | none | **1st**: cheapest, no runtime change |
| **R1** whole-region arenas (chunk lists, a chunk cache) | the per-node free path and most of the allocation; est. 1.5–3x after P1 | about the same (no class rounding; chunks reused) | programs that build trees that die together | L | 65 | **2nd**: the largest gain |
| Per-scope data stacks (Goose) | R1 plus a little (a free is one store, not a chunk walk) | similar | same | XL: a data stack per task in its spawn block; LIFO breaks when an outer region allocates while an inner one is live (Goose keeps N stacks); copied stacks must carry it | yes | not proposed; revisit if a profile shows chunk handling after R1 |
| **H** niche layout + 8-byte classes | small (cache footprint) | −25% box bytes in a region and the small configuration; 0 under the counted heap on macOS | `Option[Box]` and tree enums everywhere | M | digest | **3rd** |
| Box header shrink alone | 0 | 0 (alignment) | — | S | — | rejected |
| **P2** Perceus reuse | 0 (frees and allocations are in different functions) | 0 | owned-local rebuilds only (open question 3) | M | yes | **4th**, only once a program shows the need (task 5.1) |
| R3 count-free region boxes | more | 24 → 16 bytes a node | — | XL | yes | not proposed |

**What all of it might reach.** After P1 and R1, a binary-trees node costs a bump, a fill, a
borrowed traversal with checked arithmetic and the stack check. That plausibly lands in the
300–600 ms range at depth 18, against Java's 340 and Koka's 473. This is a guess, to be measured.
Goose's 187 ms also needs nodes of 16 bytes or fewer and no count word (R3), or an explicit pool.

## Measurement (a quiet window the copyright holder chooses; never by the building agent)

Each slice is A/B'd with one toolchain and its switch (`--no-borrows`, `--no-regions`,
`--no-niche`, `--no-reuse`), built `--opt-level 2`, run interleaved A B A B, with one warm-up
and 10 runs each (as the move pass's A/B, performance log 2026-11-29):

1. **Main target:** `bench/compare/nazm/bintrees.nz` at depth 18.
   - Under `--heap-limit 2G` through `cargo xtask host-run`.
   - With no heap limit by the holder's quiet-window procedure, as the language study's window 2
     ran the released build.
   - Time, peak RSS and instructions retired.
2. **No regressions** on `fib`, `words` and `nbody` (`python3 bench/compare/compare.py NAZM OUT
   --runs 10 --only fib,words,nbody --host-run`), on `bench/programs/channels.nz` and the other
   `bench/programs/` (`cargo xtask bench`), and on the self-build's stage time.

   A regression is a median worse by more than 1% with ranges that do not overlap. A slice with
   one does not merge without the holder's decision. A cold-build regression is accepted only
   under 10%.
3. The whole `compare.py --only bintrees` table against C, Rust, Go and Java, after each slice that
   gains.

## Risks

- **A wrong escape decision is a use after free.** Hence three independent guards: the analysis,
  the validator re-checking every region from scratch, and a mutant for each check. Plus corpus
  programs built to be refused: a tree returned, stored in a `Vec`, passed to a function that
  returns a `Box[Tree]`, captured, holding a `Str`. Each must run as the seed's build does.
- **Peak memory.** Bounded by producer condition 3. Measured per slice (open question 2).
- **Compile time.** Three new MIR passes and the producer clones. Measured on the self-build.
- **Seed comparisons.** Taken with the passes off. What is the toolchain's own is held to
  `toolchain/pipeline/tests/expected.txt` digests, as `small-object-allocator` 5.2 did.
- **ABI collisions.** Draft #94 (SV8) names revision 63. Whichever lands later takes the next free
  number and its history line.
