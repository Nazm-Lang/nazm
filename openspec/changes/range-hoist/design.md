## Context

The evidence is in the proposal (*Why*). What this builds on:

- LIR (`nazm.lir/2`, `docs/internal/architecture.md` §7.82) as the pipeline writes it: per function, `var xK
  CLASS` declarations, then blocks `bN:` numbered by position, each a list of instructions ending in one
  terminator (`jump`, `branch`, `switch`, `return`, `fail`, `unreachable`). Variables are read and written only
  with `get` and `set`; values `vN` are defined once.
- How a check is lowered (`toolchain/pipeline/ops.nz`): an overflow-checked operation is `vD, vO = add.ovf vA, vB`
  then `branch vO, bF, bK` with `bF` calling `nz.fail` and jumping to a block that ends in `fail`; an index check
  is `cmp uge vI, vN` (a fixed array) or `cmp lt vI, 0`, `cmp ge vI, vL`, `or` (a sequence or a string, `vL` its
  length loaded from its header) and a `branch` to a block calling `nz.h.fail.index`.
- `toolchain/pipeline/unroll.nz` (S2): the same kind of reading of one function's LIR, and the precedent for a
  switch that keeps the seed comparisons exact (`--no-unroll-hints`).

## 1. Where it runs

`range.nz` rewrites each unit's LIR text (`rh_unit`) in `pipeline build`, before `llvm_unit` (the LLVM text) and
before `lir.txt` (nzcg's input), so both backends are handed the same proofs. It is a function of one unit's
text: no other unit, no Core IR, no type table. `pipeline range CORE.json` prints the units after it and the
counts (`range: N checks, M removed, K made plain; L loops, F with no check`).

It is on in `pipeline build` unless `--no-range-hoist`. `nazm build` passes `--no-range-hoist` at `-O0` (the
default, the contained self-build's level and the level of every seed comparison) and when asked (`nazm build
--no-range-hoist`, hidden as `--no-unroll-hints` is). On the LLVM backend it passes the switch at every level unless
`--range-hoist` (hidden) is given: measured 2026-12-28, the pass gained nothing there and cost 2-3% of `words`' build
and 5.5 s of the pipeline's own (performance log). So at `-O0` the text is the seed's, byte for byte, and
`build.sh` and `pipeline/tests/run.sh`, which pass the switch in every mode, compare what they compared before.

## 2. What a check is, and when one is removed

A **check** is a `branch vC, bT, bF` in a block that does not fail, exactly one of whose successors **fails**:
every path from it ends in `fail`, or in a call of the runtime's `nz.report` (which does not return). The
failing set is the least one closed under "every successor fails", so a loop that does not fail is never in it.

A check is removed when the analysis proves `vC` always takes the successor that does not fail: the terminator
becomes `jump` to it. **Nothing is moved**, so whatever is left fails where it failed: the same index, the same
place, the same diagnostic. Hoisting a check out of a loop (or versioning the loop on a precondition) would
change *when* a failing program fails unless done with the care of §7; this change does neither.

Then, in a function where a check went:

- an overflow-checked operation whose check went and whose overflow bit nothing else reads becomes the plain
  operation: `add.nsw`, `sub.nsw` or `mul.nsw` for the LLVM backend, which `llvm.nz` writes as `add nsw` (so
  LLVM keeps the fact it can no longer read off the intrinsic), and `add`, `sub`, `mul` for nzcg;
- a block no longer reached from the entry keeps its label and becomes `unreachable` (no renumbering);
- a constant, `get`, comparison, logic or `select` value that was read before and is read by nothing now goes.

## 3. The analysis

An abstract interpretation of one function over intervals, with branch refinement.

**Domain.** For each `i64` variable (numbered densely; others are not followed) an interval [lo, hi] inside the
`i64` range at each block's entry; for each `i64` value an interval and whether it is *exact* (its arithmetic
could not wrap); bits are [0, 1] intervals. The analysis' own arithmetic is checked (`rh_add_ok`, `rh_sub_ok`,
`rh_mul_ok`): a bound that would leave the `i64` range is never computed.

**Values.** A constant is itself; `get xK` the variable's interval; `add`, `sub`, `mul` the interval arithmetic
when every bound is an `i64` (exact), otherwise unknown (the plain operation wraps); an overflow-checked
operation the same, and when not exact but its check fails into a failing block, the true result's bounds that
are `i64`s (only the path where it did not overflow goes on); its overflow bit is false when the result is
exact; `zext` and `sext` from `i8`, `i16`, `i32` and bits their range; `srem` and `sdiv` by a positive constant
(no division by zero, no `MIN / -1`); `and` with a value not negative; `select`; comparisons (unsigned ones only
when neither side can be negative); `or`, `and`, `xor` of bits. Anything else — a load, a call, a parameter, a
narrower integer — is unknown.

**Edges.** On each edge of `branch vC`, the variables whose current value the comparison reads are narrowed
(`lt`, `le`, `gt`, `ge`, `eq`; `ult` and `ule` against a bound not negative also prove the index not negative,
which is how one unsigned check covers both ends), through `or` on the false edge and `and` on the true edge.
An edge whose narrowed interval is empty, or whose bit is known the other way, is not taken.

**Iteration.** Blocks that do not fail, reachable from the entry, in reverse post-order, until no entry
changes. A loop header (the target of a back edge of the depth-first walk; every cycle has one) whose entry has
grown three times is widened: a bound that moved goes to the `i64` limit — but only for the variables its own
loop writes (its back edges' sources and what reaches them without the header), so an outer counter read in an
inner loop keeps its bounds. Then three narrowing rounds rebuild every entry from its predecessors' edges,
without widening; from a state every edge respects, such a round gives another (the transfer is monotone), so
each round's result is sound. A function that has not settled in 64 rounds, or whose blocks times variables
exceed 2,000,000, is left as it is.

**One relational fact: an index below a length.** The intervals cannot prove `i < ints_len(v)`. A *place* is
an `i64` in memory at a pointer and an offset — the pointer a value, or a pointer variable written once at the
top of the entry block (nothing jumps back to it). The analysis keeps, for each variable, the place it equals
(`n = ints_len(v)`) and the place it is below (`i < n` on the loop's true edge), and for the values of the block
being walked the same. Any instruction that may write memory (a store, a copy, a call, anything not known to be
pure) ends every such fact, and so does a new block for values. `cmp ge vI, vL` with `vI` below the place `vL`
was just loaded from is false; with `vI` not negative by its interval, the whole index check is false.
Concurrent writers are not a concern this adds: the optimised build already assumes the same of its loads.

## 4. Why this is sound, in one place

- Variables change only by `set` (no address is ever taken of one); values never change.
- Every interval over-approximates every execution reaching that point without failing; refinement only drops
  values an edge excludes; widening only grows; narrowing starts from a sound state and stays sound.
- A removed check's condition was proved for every execution that reaches it; the failing path itself is never
  edited, only left without a way in.
- Where the analysis does not understand an instruction, the value is unknown; where it does not understand a
  function's shape (a label out of position, an instruction after a terminator), the function is left as it is.

## 5. What it does to the benchmarks (instructions, median of three host runs)

Recorded in `performance-log.md`. At `-O2` nothing measurable: n-body's and fib's executables are the same bytes as
without the analysis (LLVM proved all of it already, as S2 found); words and binary-trees move by less than 0.1%.
On nzcg (`--backend nazm --opt-level 2`), which has no range analysis of its own: n-body −9.5%, words −8.0%,
fib −1.4%, binary-trees 0.

## 6. Vectorisation groundwork

A loop can be vectorised only when no turn can end it but its exit: no check left in it. The analysis already
finds each loop (header, back edges, body) and knows which checks it removed; `rh_loops` counts, per function,
the loops and those with no check left (`pipeline range`'s `L loops, F with no check`). That is the list a
vectoriser starts from. The vectorising transform itself (beyond `vectorize.nz`'s one `Ints` sum idiom) and a
SIMD type are not in this change.

## 7. Not done, and why

- **Hoisting and loop versioning.** A check hoisted out of a loop must fail at the same index, place and
  diagnostic, after the same side effects; that is versioning (a precondition chooses an unchecked copy or the
  original loop), which duplicates blocks and renumbers them. Nothing measured needs it yet: at `-O2` LLVM leaves
  no check in the measured loops, and on nzcg the removal above is the gain. Left for when a measured loop needs it.
- **More relations** (`i <= j`, offsets `i + 1 < n`, lengths through calls known not to change them): each is a
  new proof obligation; added when a measured loop needs one.
- **At -O0.** The analysis is cheap enough to run there, and would speed nzcg's default builds once M2 makes nzcg
  the `-O0` backend, but `-O0` is where the seed comparisons are taken. Turning it on there is the main
  session's call, with `--no-range-hoist` added to those comparisons (they already pass it).

## 8. Risks

- **A wrong proof removes a check that could fail.** Mitigated by the shape of the proof (§4), by `range.sh`'s
  failing programs (an index at, past and below the bounds; overflow at the largest and least `Int`; a
  multiplication past it; a length changed by a call), each held to fail identically on five builds, and by
  mutants that break the proof (§9).
- **The pipeline's cost.** One more read of each unit's text, only when optimising (never at -O0, the self-build's
  level); not yet measured on a large build — the main session's, with the timing.
- **LIR it does not expect.** It reads only what it recognises and leaves the rest unknown or the function as it is.

## 9. Mutants

`xtask/mutations/mutations.toml`, each killed by `toolchain/commands/tests/range.sh` (verified by applying it by
hand; no cargo test runs a Nazm-built program on the host):

- the overflow bit known false without the exactness check (a check removed that can fail: `wrap`, `minimum`);
- a strict comparison narrowed as if not strict (`atlen`);
- the unsigned narrowing without its bound's sign (`negative`);
- a memory write not ending the place facts (`sequence`);
- widening every variable at a header, not only the loop's own (`removed fixed` counts fewer).
