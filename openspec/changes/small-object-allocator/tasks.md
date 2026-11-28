## 1. B — the one-block box

- [ ] 1.1 `rtbox.nz`: `nz.box_new`, `nz.box_retain`, `nz.box_release`; the registry rows; the
      toolchain's runtime revision 52 with its history line; `stability.md`'s row
- [ ] 1.2 `ops.nz`: `box_fresh`, `box_fill`, `box_get`, retain, release, equality and the `box.T`
      helper key for every box but a field-by-field record's
- [ ] 1.3 `rtgen.nz`: `Needs.boxes`; `vec_drain`'s box path only where a program has a box
- [ ] 1.4 Box programs in the self-build's corpus (deep chain, tree, equality, boxes in records,
      enums and vectors, a failure while boxes are live), run as the seed's builds run them

## 2. A — the object allocator

- [ ] 2.1 The `box` unit: small (per-thread lists, chunks, the shared batch list), counted and
      plain definitions of `nz.obj_alloc`/`nz.obj_free`, chosen as the small-block heap is
- [ ] 2.2 The self-build builds the box programs without a heap limit too, and compares output,
      status and the memory report with the seed's builds

## 3. M — moves in MIR

- [ ] 3.1 The pass (design.md, *M*), with the seed comparison taken with it off
- [ ] 3.2 Validator mutants for a drop after a move, and a move of a local used later
- [ ] 3.3 The self-build and the corpus with the pass on

## 4. Measurement (a quiet window the copyright holder chooses; never by the building agent)

- [ ] 4.1 `python3 bench/compare/compare.py NAZM OUT --runs 10 --only bintrees` against C, Rust and
      Go: time and peak memory at depth 18, before and after each of B, A and M
- [ ] 4.2 Whether sequence headers, strings and closures should move to sized frees too

## 5. Decisions for the copyright holder

- [ ] 5.1 The seed comparisons that now differ by design (proposal, *Impact*): accept them, and
      re-point `toolchain/pipeline/tests/run.sh`'s *ops*, *doc*, *rt* and *obj* lines for box
      programs and the runtime identity, `capabilities` and `reload --check` lines, to the
      toolchain's own expectations
