## 0. Decisions for the copyright holder (before R1 starts)

- [x] 0.1 Regions under a heap limit: (a) chunks counted, `N0406` up to one chunk earlier
      (recommended); (b) exact per-box reservation, which edits the counted heap; or (c) no regions
      under a limit (proposal, open question 1)
- [x] 0.2 Peak memory: may a slice raise peak RSS on a program if the A/B shows a speed gain, or
      must the bench set never rise (open question 2)
- [x] 0.3 Reuse: owned-parameter clones (`f@own`), owned locals only, or no P2 until a program
      needs it (open question 3)
- [x] 0.4 Accept the seed comparisons that differ by design, taken with the passes off, with
      `expected.txt` digests for the rest (open question 4)

## 1. P1: borrowed reads (no runtime change)

- [x] 1.1 `mir.nz`: `Rvalue.PayloadBorrow`; `box_get_borrow` among the primitives; the printers
- [x] 1.2 `borrows.nz`: the pass (design.md, *P1*), after `moves` in `main.nz`. On in
      `pipeline build` and `mutants`; the printing modes only with `--borrows`; `--no-borrows`
      turns it off in a build
- [x] 1.3 `ops.nz`: `PayloadBorrow` through `read_borrowed`; `box_get_borrow` copies the value's
      bits with no retain
- [x] 1.4 `verify.nz`: borrowed locals have no drop, only borrow uses, and a live root
- [x] 1.5 `mutants.nz`: kinds 7–10; `run.sh -j 1` on the host. Every mutant caught; seed
      comparisons with `--no-borrows` as before
      2027-01-01, on the host: `run.sh -j 1` over the base set and the codegen programs (298 files): 62,018
      mutants, all caught; kinds 7 to 10 made 7, 117, 43 and 178 times; 215 borrowed MIRs valid; every seed
      comparison agrees. The mutants alone over those, the front end's test programs and the toolchain's
      own: none missed
- [ ] 1.5b The same suite with the front end's test programs (2,666 files with `compiler/`), whose seed
      comparisons were not run: `NAZM=PATH/TO/nazm toolchain/pipeline/tests/run.sh -j 1` with no files
      named
- [x] 1.6 Self-build and corpus with the pass on (`selfbuild`, `linux-selfbuild`): stages
      1 = 2 = 3, the corpus agrees with the seed's builds, `boxes.sh` agrees
      2027-01-01, `cargo xtask contained --profile p4t4`: both passed, 107 corpus programs agree in each,
      `boxes.sh` 12 of 12 with this pass's programs among them
- [ ] 1.6b `build.sh`, now with `--no-borrows` on the Nazm side, over its whole set (three programs were
      run on the host), and the Windows and WASI self-builds: `NAZM=PATH/TO/nazm
      toolchain/commands/tests/build.sh`, `toolchain/selfbuild/windows-selfbuild.sh`,
      `cargo xtask contained wasi-run`
- [x] 1.7 A/B, `--no-borrows` against the default, `--opt-level 2`, interleaved in random order, medians, with the
      `--no-borrows` program against a copy of itself as the control; aarch64 macOS, 2027-01-01, load average 4.5 at the
      start, so not a quiet machine (the instruction counts do not depend on it). `bintrees` at depth 18, no heap limit
      (12 runs): time -7.9% (control -0.5%), instructions -13.8%, peak memory the same; with a 2 GiB limit (7 runs): time
      -4.6% (control -0.1%), instructions -6.4%. `fib`, `words`, `nbody`, no heap limit: instructions within 0.01%, time
      within 0.1% (control within 0.2%). 6.1's warm-up and run counts are not met and are still to be run

## 2. R1: regions

- [x] 2.1 `regions.nz`, analysis only: region-closed types, producers (the fixpoint), consumer
      sites and free points. A `pipeline regions` mode lists each accepted site and each refused
      one with its reason, so tests can hold it (design.md, *R1*, "As built", for what was decided
      on the way)
- [x] 2.2 Corpus programs for the analysis (`toolchain/codegen/tests/programs/regions*.nz`):
      - accepted: bintrees' shapes, a tree made and checked in a loop, nested sites, a producer
        that fails half-way, a site inside a task's body;
      - refused: a tree returned, stored in a `Vec`, passed to a function returning `Box[Tree]`,
        captured, a tree holding a `Str`, a producer that may overwrite a result-bound local (one that
        puts each turn's value in the next one's box is accepted).

      `pipeline regions` output held in `expected.txt`
- [x] 2.3 `mir.nz`: the `Region` local type; `region_open`, `box_fresh_in`, `box_put` (a region is
      freed by its `drop`); the producer clones `f@r` with the hidden parameter, the last
- [x] 2.4 `rtbox.nz`: the `region` unit (`nz.region_grow`, `nz.region_free`, the chunk cache) in
      the small, counted and plain configurations; `Needs.regions` in `rtgen.nz`; the runtime
      revision (72) with its history line; `objcache.nz`'s digest;
      `stability.md`'s row
- [x] 2.5 `ops.nz`: the bump (`nz.region_box`, inlined by LLVM) with the sentinel count and the
      memory-report count; the `Region` drop after the value's, and last in failure blocks
- [x] 2.6 `verify.nz`: the four region checks (design.md, *Validator and mutants for R1*), that a region
      goes with its value, and that a clone's boxes reach its result
- [x] 2.7 `mutants.nz`: kinds 11–23, each caught only by the sentence of its check
      2027-01-01, on the host: `run.sh -j 1` over the base set and the codegen programs (303 files): 11,842
      mutants, all caught; kinds 11 to 23 made 19, 19, 1, 2, 7, 16, 19, 13, 16, 16, 16, 19 and 14 times, in
      the codegen programs and `bintrees` only, since no other input has a site; 219 MIRs with regions
      valid; every seed comparison agrees
- [ ] 2.7b The kinds mapped to their checks in the release's mutation campaign, and the same suite with the
      front end's test programs: `NAZM=PATH/TO/nazm toolchain/pipeline/tests/run.sh -j 1` with no files named
- [x] 2.8 `boxes.sh` gains the region programs, built with and without a heap limit: output, status
      and the memory report equal the seed's builds; the 256 MiB probe still stops with `N0406`
      2027-01-01: 20 of 20 in the Linux self-build
- [x] 2.9 Self-build and corpus with regions on (`selfbuild`, `linux-selfbuild`): stages 1 = 2 = 3;
      `runtime-abi.sh` at 72; `run.sh -j 1` with `--no-regions` for the seed comparisons
      2027-01-01, `cargo xtask contained --profile p4t4`: both passed, 111 corpus programs agree with the
      seed's builds in each, and 113 run by the self-built interpreter; `sched sv.regions
      sv.borrowed_reads`: 50 of 50. On the host, 303 programs built with and without `--no-regions` under
      a 256 MiB limit: 136 agree in output, status and memory report and none differs; 114 do not build on
      their own (refused programs, modules, C), 53 have no heap for the host runner to hold
- [ ] 2.9b `build.sh`, now with `--no-regions` on the Nazm side, over its whole set, and the Windows and
      WASI self-builds: `NAZM=PATH/TO/nazm toolchain/commands/tests/build.sh`,
      `toolchain/selfbuild/windows-selfbuild.sh`, `cargo xtask contained wasi-run`
- [x] 2.10 A/B, `--no-regions` against the default, `--opt-level 2`, `bintrees` at depth 18, in random order, medians, with
      a copy of the `--no-regions` program as the control; aarch64 macOS, 2027-01-01, load average 7.4 to 8.6, so not a
      quiet machine (the instruction counts do not depend on it). No heap limit (7 rounds): time -44.7% (control +0.1%),
      instructions -47.8%, **peak memory +30%** (44.3 to 57.7 MiB). With a 2 GiB limit (5 rounds): time -67.1% (control
      -0.4%), instructions -75.1%, peak memory +2.4%. Output the same
- [ ] 2.10b The same in a quiet window, with 6.1's counts
- [x] 2.10c Why peak memory grew without a limit, and the fix (design.md, "As built": on macOS a program of one
      thread keeps every chunk). aarch64 macOS, 2027-01-01, `--opt-level 2`, peak resident MiB (lowest to
      highest of 3 to 5 runs) and instructions, `--no-regions` / regions before / regions now:

      | program | no regions | before | now |
      | --- | --- | --- | --- |
      | `bintrees` 14 | 4.1, 0.66 G | 4.5, 0.35 G | 4.5, 0.35 G |
      | `bintrees` 16 | 12.1, 3.04 G | 11.5, 1.59 G | 10.6, 1.59 G |
      | `bintrees` 18 | 44.3, 13.82 G | 36.7 to 57.3, 7.21 G | 34.7, 7.21 G |
      | `bintrees` 20 | 172.8, 62.04 G | 189.2 to 194.7, 32.32 G | 131.2, 32.29 G |
      | lists of up to 1,000,000 boxes | 42.2, 2.68 G | 66.6 to 72.4, 1.21 G | 32.0, 1.17 G |
      | trees of three, then a vector, by turns | 149.9, 1.21 G | 168.0 to 180.8, 0.77 G | 137.2 to 138.8, 0.76 G |

      Held by `toolchain/commands/tests/region-memory.sh BIN WORK` (macOS, run by hand) and by
      `regions.nz runtime` in `toolchain/pipeline/tests/expected.txt`. A Linux build of `bintrees` is the same
      file as before. The runtime's contract is as it was, so the revision stays 72; its digest moves
- [x] 2.10d The same with more than one thread and under a heap limit, aarch64 macOS, 2027-01-02, `--opt-level 2`, peak resident
      MiB (median of 7 runs) and instructions. Under a limit regions take less, with and without threads. Without one, four
      tasks that each make and drop whole structures peak 10 to 18% higher, for 60 to 75% fewer instructions: kept.

      | program | no regions | regions | limit 1G, no regions | limit 1G, regions |
      | --- | --- | --- | --- | --- |
      | `bintrees` 18, one thread | 33.6, 12.21 G | 27.0, 5.92 G | 49.8, 30.20 G | 27.1, 6.47 G |
      | `bintrees` 16 in each of four tasks | 32.5, 16.72 G | 38.4, 6.66 G | 61.4, 27.44 G | 38.8, 7.11 G |
      | lists of up to 1,000,000 boxes, one thread | 32.0, 2.55 G | 24.7, 1.05 G | 47.4, 8.40 G | 24.8, 1.05 G |
      | the same lists, ten in each of four tasks | 75.8, 4.20 G | 84.4, 1.02 G | 287.3, 8.58 G | 88.2, 1.02 G |

- [x] 2.10e Peak memory on Windows (a Windows 11 PC, 2027-01-02, the same programs, 5 runs): the working set is the same with regions as
      without, 27 to 29 MiB for one thread and for the trees in tasks, 60 to 73 for the lists in tasks. Committed memory is at
      most 2 MiB more for one thread and 15% more for trees in four tasks (41.4 to 47.4)
- [x] 2.11 `docs/internal/architecture.md` §7.124 (the law: what a region is, the two analyses, the
      sentinel, the configurations, tasks and FFI)

## 3. H: smaller nodes

- [x] 3.1 `rtbox.nz`: classes of 8-byte steps from 16 to 256 (design.md, *H*, As built); the shared list
      still links through a block's second word
- [x] 3.2 `lir.nz` `lay` and `ops.nz`: the niche layout (design.md, *H*), `--no-niche` for the seed
      comparison; `lldebug.nz` describes no enum and did not change
- [x] 3.3 Corpus: enums of the niche shape in boxes, vectors, records and tasks, compared (none can be
      hashed), under `--layout soa` and on wasm32 (4-byte handles); every self-build
      2027-01-01. `cargo xtask contained --profile p4t4 linux-selfbuild` (llvm, `--release`): stages 1 = 2 = 3
      (9 of 9), 115 corpus programs agree with the seed's builds, `boxes.sh` 28 of 28, `runtime-abi.sh` at 73.
      On macOS the nine programs, built by themselves twice, are the same bytes (llvm), and the three builders
      with the nazm backend. `sched sv.niches sv.regions sv.borrowed_reads`: 75 of 75. On macOS 23 programs,
      each in 36 builds (tag or none; llvm at 0 and 2, nazm; with and without a heap limit; regions, no
      regions, `--layout soa`): one output, status and balanced memory report each. WASI under wasmtime, 6
      programs in 5 builds each, as natively. `run.sh` over 36 files: every seed comparison agrees, 5,820
      mutants caught of 5,820. Ten mutation entries, each applied by hand and caught. Under the address
      sanitizer's heap checks (no regions, a heap limit) 10 programs report nothing with and without the tag;
      its stack checks do not survive a task's failure, in either layout
- [ ] 3.3b The other self-builds with the new layout: `cargo xtask contained selfbuild`,
      `toolchain/selfbuild/windows-selfbuild.sh`, `cargo xtask contained wasi-run`; and `build.sh`, now with
      `--no-niche` on the Nazm side, over its whole set
- [ ] 3.4 A/B in a quiet window (section 6), `--no-niche` and the previous classes against the default

## 4. P2: in-place reuse: not built (2027-01-01)

`bench/programs/rebuild.nz` (5.1) is the program it was for: a search tree's inserts, removals and a pass that rebuilds it all.
It makes 8,086,366 boxes, and its MIR has no `drop` of a box followed by a `box_fresh`: a parameter is borrowed, so the old tree
is let go by the caller after the new one is made. The rule would find nothing there. What would is a parameter a function
owns (design.md, open question 3), which is a change to how calls own their arguments; the tasks below wait for it.

- [ ] 4.1 `reuse.nz`, `nz.box_reuse`, `nz.box_token_free`, the `Token` local type; the runtime
      revision
- [ ] 4.2 `verify.nz` and mutants: reuse of another size, reuse where the local is read after the drop
- [ ] 4.3 Self-build, corpus, `boxes.sh`; A/B on the program of 5.1 and section 6's regression set

## 5. Programs to measure what binary-trees does not

- [x] 5.1 A Nazm-only program in `bench/programs/` that rebuilds boxed structures, with its `.expected`: `rebuild.nz`.
      P2 would do nothing for it (section 4)
- [x] 5.2 Check whether `words` or the toolchain's own self-build has consumer sites
      (`pipeline regions` over the corpus and `toolchain/`), and report the count
      2027-01-01: none, in `words`, the pipeline, the code generator or `nazm`; over the base set only
      `bintrees` has any (3)

## 6. Measurement (a quiet window the copyright holder chooses; never by the building agent)

- [ ] 6.1 For each slice, interleaved A/B with one toolchain and the slice's switch: one warm-up and
      10 runs a side, depth 18. Time, peak RSS and instructions retired:
      - `bench/compare/nazm/bintrees.nz` under `--heap-limit 2G` through `cargo xtask host-run`;
      - the same with no heap limit by the holder's procedure (as the language study's window 2)
- [ ] 6.2 No regression: `python3 bench/compare/compare.py NAZM OUT --runs 10 --only
      fib,words,nbody --host-run`, `cargo xtask bench` (`bench/programs/`, `channels.nz`
      among them), and the self-build's stage time. A regression is a median more than 1% worse
      with ranges that do not overlap, or a cold build more than 10% slower
- [ ] 6.3 After each slice that gains: `compare.py --only bintrees --runs 10` against C, Rust, Go and
      Java; `docs/internal/performance-log.md`'s entry; `docs/user/performance.md` updated only from
      measured figures
