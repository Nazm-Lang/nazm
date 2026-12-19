## 1. B — the one-block box

- [x] 1.1 `rtbox.nz`: `nz.box_new`, `nz.box_retain`, `nz.box_release`; the registry rows; the
      toolchain's runtime revision 52 with its history line; `stability.md`'s row
- [x] 1.2 `ops.nz`: `box_fresh`, `box_fill`, `box_get`, retain, release, equality and the `box.T`
      helper key for every box but a field-by-field record's
- [x] 1.3 `rtgen.nz`: `Needs.boxes`; `vec_drain`'s box path only where a program has a box
- [x] 1.4 Box programs in the self-build's corpus (deep chain, tree, equality, boxes in records,
      enums and vectors, tasks), run as the seed's builds run them (27da7c1c) — 2026-11-28, at 55900449 (clean tree): `cargo xtask contained --profile p4t4 selfbuild` (nazm backend) passed in 884.8 s and `cargo xtask contained --profile p4t4 linux-selfbuild` (llvm, `--release`) passed in 1160.5 s: stages 1 = 2 = 3 (9 of 9), Core IR 9/9, corpus 68 agree 0 disagree (with `boxes.nz` and `boxes_tasks.nz`), interpreter 70/70, `nazm-check` byte for byte, the 256 MiB probe stopped with N0406. A failure while
      boxes are live is not yet a program of its own (the `fail_*` corpus programs hold no box)

## 2. A — the object allocator

- [x] 2.1 The `box` unit: small (per-thread lists, chunks, the shared batch list), counted and
      plain definitions of `nz.obj_alloc`/`nz.obj_free`, chosen as the small-block heap is
- [x] 2.2 The self-build builds the box programs without a heap limit too, and compares output,
      status and the memory report with the seed's builds (`toolchain/selfbuild/boxes.sh`, 55900449) — both
      self-builds above: `boxes: 6 agree, 0 disagree` (boxes, boxes_tasks, bintrees; with and without a heap
      limit; nazm backend and llvm `--release`). Not run: `toolchain/pipeline/tests/run.sh` (the seed
      comparison; box programs differ there by design, task 5.1)

## 3. M — moves in MIR

- [x] 3.1 The pass (design.md, *M*), with the seed comparison taken with it off (`moves.nz`, 2aeb429c;
      on in `pipeline build` and `mutants`, the printing modes only with `--moves`; refinements in
      design.md, *As built*)
- [x] 3.2 Validator mutants for a drop after a move, and a move of a local used later (`mutants.nz`
      kinds 5 and 6; the validator's *moved* state)
- [x] 3.3 The self-build and the corpus with the pass on — 2026-11-29: `cargo xtask contained --profile
      p4t4 selfbuild` at 2aeb429c (nazm backend) passed in 920.9 s and `linux-selfbuild` at 55cf00e4
      (llvm, `--release`) passed in 1218.7 s: stages 1 = 2 = 3 (9 of 9), Core IR 9/9, corpus 68 agree
      0 disagree, boxes 6 agree, `runtime-abi.sh` 3 of 3, interpreter 70/70, `nazm-check` byte for
      byte, the 256 MiB probe stopped with N0406 (Linux: L1 and `linux-build.sh` 10 of 10).
      `run.sh -j 1` host-run at 55cf00e4: moved MIR valid for 1552 of 1552 inputs, 84620 of 84620
      mutants caught (kinds 5 and 6 included), every seed comparison as at 5bfcbd22 (MIR 1552, LIR
      1080, runtime units 1054, object cache 1054/6029 units, digest equal, `expected.txt` 10 of 10)

## 4. Measurement (a quiet window the copyright holder chooses; never by the building agent)

- [x] 4.1 `python3 bench/compare/compare.py NAZM OUT --runs 10 --only bintrees` against C, Rust and
      Go: time and peak memory at depth 18, before and after each of B, A and M
      *(2026-11-29: the whole and M measured, `performance-log.md`: main 2,289.0 ms and 50.1 MiB; M's A/B 2,290.2 against
      2,341.5 ms without moves. Still open: the 0.11.0 baseline on the same harness, and B and A apart.)*
      *(2026-12-10, `performance-log.md`: 0.11.0 3,611.3 ms and 98.3 MiB on the same harness; B and A apart,
      interleaved: 0.11.0 3,652, before B 3,583, B 2,346, B and A 2,310, main 2,316 ms; B is the gain. Closed.)*
- [x] 4.2 Whether sequence headers, strings and closures should move to sized frees too
  - Decided 2026-12-08 (decisions log): not in 0.12.0. binary-trees' gain is the boxes' (performance log, 2026-11-29: 2,289 ms and 50.1 MiB at depth 18, the move pass 2.2% of it), and boxes already free by size; moving the other three changes the runtime's busiest paths and its ABI with no measurement that a program gains. Revisited for 1.0 only if a profile of a string- or closure-heavy program (`words`) shows the header free among its costs.

## 5. Decisions for the copyright holder

- [x] 5.1 The seed comparisons that now differ by design (proposal, *Impact*): accept them, and
      re-point `toolchain/pipeline/tests/run.sh`'s *ops*, *doc*, *rt* and *obj* lines for box
      programs and the runtime identity, `capabilities` and `reload --check` lines, to the
      toolchain's own expectations — decided 2026-11-28 (decisions-log): accepted; the re-pointing is 5.2
- [x] 5.2 The re-pointing: `run.sh` compares box programs and the runtime identity with the
      toolchain's own expected files, not the seed's; `nazm inspect`/`capabilities` and
      `reload --check` print the toolchain's runtime ABI (52), their seed-agreement lines moved to the
      toolchain's own test as `linux-build.sh` did; `stability.md`'s two ABI rows merged once the seed's
      docs test no longer holds the main row (before the 0.12.0 gate; `run.sh` was not run on this branch)
      — done 2026-11-29 (5bfcbd22): `--seed-boxes`/`--seed-runtime` for the seed comparisons,
      `tests/expected.txt` for the toolchain's own, `runtime_text.py`'s `OWN` list, `runtime-abi.sh`;
      the two stability rows stay (the seed's frozen docs test holds the first). `run.sh -j 1`
      host-run at 5bfcbd22 (102 min): full set MIR 1552/1552, LIR tables, ops (document) and `--debug`
      1080/1080, runtime units 1054/1054 (26 refused by `nazm build`), object cache 1054/1054 (6029
      units), 81644 of 81644 mutants caught, the runtime digest (seed's runtime) equal, store reader 9
      of 9, `expected.txt` 10 of 10
