## 1. The map

- [x] 1.1 A slot holds its entry's position and the top 15 bits of its hash; every map's order
      unchanged (the same keys, values and `top`, in the same order, as `main` for a program of
      inserts, removals, growth and replacements, interpreted and built) — 2026-12-21: 865.2M ->
      863.4M instructions; splitting the probe and the insertion into functions of their own was
      tried and dropped (897M: ThinLTO inlined none of them)
- [x] 1.2 The four mutants whose lines moved repointed, each killed by its declared killer

## 2. The byte scan

- [x] 2.1 `nz.str_scan` (runtime ABI 66): checked against a byte loop in C for every string of 0
      to 40 bytes, every start and end, eleven byte values including -1 and 256, under
      AddressSanitizer (no load outside the string)
- [x] 2.2 `scan.nz` rewrites the idiom in `pipeline build` only; `ops.nz` lowers `str_scan` with
      the loop's checks
- [x] 2.3 A program whose loop is the idiom prints and fails as the same loop written so it is not
      (`i = 1 + i`), built `-O2`, `-O0` and with Nazm's own generator; the failures at a negative
      start and past the end of the string are the same message, position and status
- [x] 2.5 `toolchain/commands/tests/scan.sh` holds the rewrite (which loops become the call, the same answers
      and failures as the plain loop at -O2, -O0 and on nzcg), in the contained self-build beside
      `unroll.sh`; eight mutants in `xtask/mutations/mutations.toml`, each applied and run (2026-12-28)
- [ ] 2.4 `tests/expected.txt` written again (2026-12-21: the runtime identity and the box programs'
      runtime units moved, their LIR text did not); `run.sh` in full (the seed comparisons) by the
      main session's contained gate

## 3. Evidence

- [x] 3.1 Instructions retired for `words.nz`, before and after each change, with Rust's —
      2026-12-21 (performance log): 865.2M -> 863.4M -> 776.5M; Rust 648.8M (1.33 -> 1.20)
- [x] 3.2 The main session times `words` in a quiet window — 2026-12-28: 101.7 -> 95.2 ms (-6.4%), 1.43 times
      Rust's 66.7 ms; the 1.3 target is not met (performance log)
