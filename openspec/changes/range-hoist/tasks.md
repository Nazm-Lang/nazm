## 1. The analysis

- [x] 1.1 `toolchain/pipeline/range.nz`: read a function's LIR (blocks, variables, values), the failing blocks,
  the loops (reverse post-order, back edges, headers, bodies)
- [x] 1.2 Intervals of `i64` variables and values, exact arithmetic, branch refinement, widening at headers for the
  loop's own variables, three narrowing rounds, the bounds of 64 rounds and 2,000,000 entries
- [x] 1.3 The place facts (`i < ints_len(v)` while nothing writes memory)
- [x] 1.4 The rewrite: a proved check a `jump`, its overflow-checked operation plain (`add.nsw` for LLVM, `add`
  for nzcg) when nothing else reads its bit, blocks no longer reached `unreachable`, dead conditions dropped
- [x] 1.5 `llvm.nz` writes `add.nsw`, `sub.nsw`, `mul.nsw` as `add nsw` and so on; `unroll.nz` reads `add.nsw` as
  an addition (its counters are made plain by the analysis before it runs)
- [x] 1.6 Vectorisation groundwork: loops and loops with no check left counted per unit (`rh_loops`)

## 2. Wiring

- [x] 2.1 `pipeline build` runs it on every unit for both backends; `pipeline range CORE.json` prints the result
  and the counts; `--no-range-hoist` turns it off
- [x] 2.2 `nazm build` passes `--no-range-hoist` at `-O0` and when given `--no-range-hoist` (hidden)
- [x] 2.3 The seed comparisons pass it in every mode: `toolchain/commands/tests/build.sh`,
  `toolchain/pipeline/tests/run.sh`

## 3. Tests and mutants

- [x] 3.1 `toolchain/commands/tests/range.sh` and `range/*.nz`: removed counts; the same output, status and
  diagnostic at `-O2`, on nzcg and at `-O0`, with and without the analysis; `-O0` text unchanged
- [x] 3.2 `range.sh` in the contained self-build (`toolchain/selfbuild/selfbuild.sh`, beside `unroll.sh`)
- [x] 3.3 Mutants in `xtask/mutations/mutations.toml`, each killed by `range.sh` (applied by hand)
- [ ] 3.4 The contained self-build (`cargo xtask contained selfbuild`) with `range.sh` in it — the main session's
- [ ] 3.5 The mutation campaign over the new entries — the main session's

## 4. Evidence and authorities

- [x] 4.1 Instruction counts, before and after, median of three host runs: n-body, words, binary-trees, fib at
  `-O2` and on nzcg, and the ratio to Rust (`performance-log.md`)
- [x] 4.2 `docs/internal/architecture.md` §7.123; `docs/internal/decisions-log.md`
- [x] 4.3 The pass's own cost, 2026-12-28 (performance log): off by default on the LLVM backend for it
