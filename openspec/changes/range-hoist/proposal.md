## Why

M6 of the 0.13 plan (`docs/internal/language-study.md` 5.1, row 3): range analysis to remove or hoist
overflow and bounds checks the compiler can prove redundant, then groundwork for loop vectorisation. A SIMD
type is out of scope (1.0).

S2 of the 2026-12-18 goal (`docs/internal/decisions-log.md`, *S2*; `docs/internal/performance-log.md`,
*n-body at -O2, diagnosed and counted*) read n-body's optimised code and found every check already gone:
at `-O2` and through ThinLTO, LLVM's induction-variable analysis proves the counters inside `0..5`, folds
every index check and every counter's overflow check. So S2 chose unroll hints and kept every check, and
range analysis was left as "the step S2 didn't take".

What is still true, and what this change answers:

- **The checks are in the text the pipeline hands on.** n-body's own functions carry 34 index checks
  and 24 overflow-checked operations in their LIR (this change counts them), all provably unable to fail.
  LLVM removes them at `-O2`; **nzcg removes none**: it has no value-range analysis, so every one of them
  is a compare and a branch in its code, on every turn of every loop.
- **The proof is the compiler's to make once.** An analysis over LIR, before either backend, gives both
  backends the same proofs, and is the base any loop vectorisation of the toolchain's own needs (a loop
  is vectorisable only once no check is left in it).
- **Safety is not negotiable.** A check is removed only where it provably cannot fail. Moving a check
  (hoisting it out of a loop, or versioning the loop) changes *when* a failing program fails unless the
  hoisted check fails at the same index, place and diagnostic: this change removes and never moves.

## What Changes

- **`toolchain/pipeline/range.nz`**: an interval analysis of each function's `i64` variables over its
  LIR (with branch refinement, widening at loop headers, narrowing), plus one relational fact: a variable
  bounded by a length read from memory (`i < ints_len(v)`), while nothing writes memory. A check —
  a branch one of whose successors fails — whose condition is proved is replaced by a `jump` to the
  successor that does not fail; an overflow-checked operation whose check went becomes the plain one
  (`add.nsw` for the LLVM backend, which writes `add nsw`; `add` for nzcg); a failure path no longer
  reached becomes `unreachable`; the condition's values, read by nothing else, go.
- **Both backends.** The pass runs in `pipeline build` on every unit before the LLVM text or nzcg's
  input is made; `pipeline range CORE.json` prints the result and what it removed.
- **Only when optimising.** `nazm build` passes `--no-range-hoist` at `-O0` (the default, and the
  self-build's level), so that text stays the seed's byte for byte, as S2 did with `--no-unroll-hints`;
  `nazm build --no-range-hoist` (hidden) turns it off for an A/B; the seed comparisons (`build.sh`,
  `pipeline/tests/run.sh`) pass it in every mode.
- **Only for nzcg by default** (2026-12-28): LLVM removes the same checks itself, so on the LLVM backend `nazm build`
  leaves the pass out unless `--range-hoist` (hidden).
- **Vectorisation groundwork**: the check-free loops it leaves are recorded per function (design §6);
  no vectorising transform yet.

## Authority sections touched

- `docs/internal/architecture.md`: a new §7 entry for the range analysis (what it proves, where it runs,
  the switch).
- `docs/internal/performance-log.md`: the instruction counts, before and after, for n-body, words,
  binary-trees and fib, at `-O2` and on nzcg.
- `docs/internal/decisions-log.md`: the decisions below.
- No change to `docs/user/spec.md`: what a program means is unchanged (every overflow and bounds check
  of the language keeps its meaning; a removed check is one that could not fail).

## Versions

No semantic epoch, runtime ABI, schema or standard-library change. LIR gains three operation names
(`add.nsw`, `sub.nsw`, `mul.nsw`) that only the pipeline writes and only its own LLVM text reads; nzcg
is never handed them.
