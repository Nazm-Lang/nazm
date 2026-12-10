## Context

Surveyed 2026-10-20 at `637a62ba`. The released `nazm` is the Rust workspace (`crates/`, ~170k
lines); 0.10.0 is released for `aarch64-apple-darwin` only. Written in Nazm and compared with it:

| piece | where | state |
| --- | --- | --- |
| front end | `compiler/` (`diagnose.nz`) | Core IR `/3` with sources; R2 3.1, 3.2, 3.4 still open |
| pipeline | `toolchain/pipeline/` | MIR, LIR, runtime units (LLVM IR text) for macOS aarch64/x86_64, Windows x86_64, Linux (internal) |
| code generator | `toolchain/codegen/` | LIR → Mach-O, ELF, COFF objects, line tables, unwind |
| interpreter | `toolchain/interp/` | `run --interpret`'s behaviour on the R4 suites |
| commands | `toolchain/commands/nazm.nz`, `mcp.nz` | 23 of 43 commands; the MCP server less three tools |
| harness | `toolchain/harness/` | `nazm-check` (16 gates), `nazm-mutate` (plan, apply, try), 175 CLI test files |
| self-build | `toolchain/selfbuild/selfbuild.sh` | Linux aarch64, contained, stages 1–3 identical (R6) |

The builder is three programs — front end, pipeline, code generator — glued by a shell script; the
program units it writes are the code generator's, the runtime's are LLVM IR text assembled by the
platform's `clang -c`, and `cc` links. There is no `nazm build` written in Nazm.

## Goals / Non-Goals

**Goals:** the plan for 10.1 and 10.2 — every user-visible capability of the Rust `nazm` either
carried by the Nazm-built one, or named here as dropped by a decision of the copyright holder; an
order of slices in which every slice leaves a working, tested tree; slice 1.

**Non-goals:** the release gate (10.3); new language; performance work beyond keeping the LLVM path
(the measured comparison is the quiet window's); timings.

## What the released `nazm` must still do

### Commands

Carried today (R5), each compared byte for byte with the Rust command over every input:
`fmt`, `init`, `check`, `doc`, `fix`, `lsp`, `test`, `interface`, `docs`, `bindgen`, `reload-check`,
`doctor`, `lock`, `update`, `publish`, `yank`, `snapshot`, `delta`, `diagnostics`, `resolve`,
`references`, `patch` (`fix`, `rename`, `apply`), `attest` (`sign`, `verify`), and `nazm-mcp`.

Not carried, with what each waits on:

| command | Rust | waits on | slice |
| --- | --- | --- | --- |
| `build` | `build/` 3.8k + `nazm-lir` 15.6k | a driver in Nazm (none exists); LLVM IR text of program units (only the runtime's is generated in Nazm) | 4, 5, 6 |
| `run` | `compiled_run.rs`, `interpret.rs` | `build` (the default leg was Cranelift, which is not ported: design decision 3 of `rewrite-in-nazm`); the interpreter inside `nazm` | 7 |
| `repl`, `comptime` | `live.rs` | the interpreter inside `nazm` | 7 |
| `test` (whole) | carried, but its two legs run the `nazm` `NAZM_TEST_DRIVER` names | `run`, `build` | 7 |
| `core-ir`, `mir`, `lir`, `runtime build`/`verify` | `core_ir.rs`, `mir.rs`, `lir.rs`, `runtime_artifact.rs` | wiring the front end and the pipeline into `nazm`; `runtime build` needs `clang` and `ar` as the Rust one does | 8 |
| `capabilities` | `capabilities.rs` | the Nazm backend's own table (no Cranelift column) | 8 |
| `inspect` | `inspect.rs` | MIR digests (the pipeline has them) and the backend's static tables | 8 |
| `obligations`, `explain-cost`, `explain-flow` | `obligations.rs`, `explain.rs` | MIR facts from the pipeline | 8 |
| `trace`, `profile` | `trace.rs`, `profile.rs`, `run_profile.rs` | `test`'s cases run; the runtime's profile counters | 8 |
| `context` (+ MCP `semantic_context`) | `context.rs`, `nazm-service` | R2: a function's effects — what it requires, what a caller must assume, the first call that requires each — are not published by `compiler/facts.nz` | 9 |
| `repo` (+ MCP `repository_map`, `task_context`) | `repo.rs`, `nazm-repo` 3.8k | a port of the map and the task planner | 9 |
| `bench` | `bench.rs` | `build`; timings | 10 (done: carried, compared without timing, S10.1) |
| `accel` | `accel.rs` + two C providers | `build`; the providers are C the platform's `clang` compiles | 10 (the kernel carried; the run refused, S10.2) |
| `contract` | `contract.rs`, `contract_wasm.rs` | the EVM backend and the WebAssembly target — **deferred targets** (question 1); and the `web3` profile, which is slice 11's | 10 (command line carried, `--evm`/`--wasm` and a loaded contract refused, S10.3) |

R5's own refusals, which are also something the user has today (slice 11): `check` with
`--cache-report` and the cache, profiles other than `general`, `--profile-report`, `--source-root`
outside the root module's directory; `lsp` with two open documents, completion, signature help,
semantic tokens, code actions, call hierarchy, rename of an exported name in a declared workspace,
index queries after the errors R2's index is not promised for (`N0203`, `N0305`, `N0334`, `N0386`,
`N0610`, `N0101`); the same index refusals in `patch`, `references`, `resolve` and the MCP server;
`fix` with a directory as its root; TOML forms `toml.nz` does not read; the MCP inputs the port
reads differently (a line that is not JSON, an `id` neither integer nor string, a first message
that is not `initialize`).

### `nazm build`'s flags

Without a Nazm `build` the cut-over has none. The flags fall in four groups:

1. **The driver** (slice 4): FILE, `-o`, `--json`, `--target` (the macOS triples, Windows x86_64),
   `--objects` with `link.txt`, `--link`, `--no-cache` and the object cache (`toolchain/pipeline/objcache.nz`),
   `--heap-limit` (the counted heap in the LIR, not the self-build's `sed`), `--stack-size`, the
   one-thread decision the self-build makes from the runtime text, `--deny-warnings`,
   `--backend nazm`. TLS's libraries. Linking with `cc`/`clang` (macOS) and MinGW-w64 (Windows).
2. **The LLVM path** (slice 5): `--backend llvm`, the default; `--opt-level`; `--emit-ir`; `--debug`
   on it; `--layout soa`; `--release` (canaries, PIE, strip, ad hoc signature). Needs LIR → LLVM IR
   text in Nazm: a port of `nazm-lir`'s `op/llvm.rs`, `op/soa.rs` and `debug.rs` (~2k lines). Without
   it every program is the R9 generator's code, which is correct but slower (`r9-code-generator`
   tasks: fib 454 against LLVM's 247 on x86_64), and the performance target is out of reach.
3. **Packages and evidence** (slice 6): the manifest's `heap-limit`, `--locked`, `--features`,
   `--function` and the rest of the selection, `--profile`, `--lib`/`--shared` with the header,
   `--runtime DIR`, `--provenance`, `--attest-with`, `--sbom`, `--build-report`, `--summary-json`,
   `--timings`.
4. **Deferred targets** (question 1): `--board`, `--stack-watermark`, and every triple the pipeline
   refuses (R3 8.3): Linux (user-facing), `wasm32-unknown-unknown`, `wasm32-wasip1`, Android, iOS,
   the five boards. `--backend cranelift` is gone by decision 3 of `rewrite-in-nazm`; the flag is
   refused by name with the backend's new list.

### The rest of the toolchain

- **The standard library and the documentation corpus.** The Rust binary carries `library/` inside
  it (`nazm-sema/src/stdlib.rs`, `include_str!`) and its documentation corpus; the Nazm commands read
  them from `NAZM_LIBRARY`. Slice 12 decides between generated modules of string constants (as
  `mcptools.nz` is generated) and a directory installed beside `bin/`; the archive layout follows.
- **The harness** (slice 13, R7 6.2 and 6.3): the contained runner, `host-run`, the mutation
  campaign runner (warm workers, journal, resume, verification cache), `xtask bench` and the
  benchmark crates, fuzzing.
- **The tests are the contract** (slice 14): the black-box suite run against the Nazm-built `nazm`
  (`rewrite-in-nazm` decision 5) — the Rust CLI tests with `NAZM_BIN` and R7's Nazm tests — and R2's
  3.1, 3.2, 3.4 closed by it. `toolchain/harness/tests/stays-rust.txt`'s 64 tests of Rust APIs are
  revisited: each ported through the CLI or kept as a test of the seed.
- **The chain** (slices 15–17): the self-build driven by the Nazm `nazm build`; the released set
  (`nazm`, `nazm-mcp`, and whatever slice 4 puts under `libexec/`) built by Nazm for
  `aarch64-apple-darwin`, `x86_64-apple-darwin` and `x86_64-pc-windows-gnu`; the fixpoint on macOS.
- **The release path** (slice 18): `scripts/host-archive.sh`, `release-candidate.sh`,
  `reproducible-check.sh`, `sign-release.sh`, the contained `release` and `archive` workloads, CI,
  the Homebrew formula — all from the Nazm-built binaries.

### What stays the Rust seed

Every crate under `crates/` (frozen at the cut-over commit, changed only to keep the seed building
the toolchain: `rewrite-in-nazm` decision 4), with its Rust-API tests and `fuzz/`'s cargo-fuzz
targets as tests **of the seed**; `nazm-codegen-clif` (Cranelift) lives only there. `xtask` stays
until slice 13 replaces what it runs; after that only what builds the seed. Nothing of the seed is
shipped.

## Decisions

1. **The order is by what unblocks the most with the least, and every slice keeps the tree green.**
   No slice switches a user-facing path before its Nazm replacement agrees with the Rust one on the
   suite that slice names; the released binary changes only at slice 18.
2. **Each port is compared with the Rust command it replaces, byte for byte, as R5 does**, and a
   difference is a defect of the port; a refusal is counted apart, with its reason, and every
   refusal is on this design's list or a slice's.
3. **Slice 1 is R6's first gap**, not the `build` driver: 14 lines against several thousand, and it
   unblocks three slices (7's interpreter inside `nazm`, 13's `nazm-check` as the gate, 14's suites)
   and puts two more programs in the self-build's fixpoint. The driver comes after the scripts that
   test it are lawful under the R6 rule (slice 2) and after Core IR's two missing positions
   (slice 3), which a `--debug` build needs.
4. **Model per slice.** Marked **Opus** where the slice makes design decisions that later slices
   rest on: 4 (the driver's process structure — the front end, pipeline and code generator as
   modules of one program or as `libexec/` children, the object cache's identity, the counted heap
   in the LIR), 7 (`run` without Cranelift, the interpreter inside `nazm`), 13 (the contained
   runner and fuzzing in Nazm), 16 (the macOS fixpoint, after question 2). The rest are ports
   against an oracle (Sonnet).

## Slices

Sizes: **S** under ~300 changed lines, **M** under ~2k, **L** under ~6k, **XL** more.

| # | slice | size | model | leaves |
| --- | --- | --- | --- | --- |
| 1 | R6 gap 1: interpreter and `nazm-check` on `Chain[T]`; both in the self-build, compared there | S | Sonnet | **done** (`tasks.md` 1) |
| 2 | Every comparison script lawful under R6: built by the checkout with `--heap-limit`, run contained or through `host-run`; `host-run` passes the exit status through and reports apart from stdout | M | Sonnet | the suites runnable as the runbook allows |
| 3 | R6 gap 2: `callee_at` and a payload binding's `at` in `--coredoc-sources` (R2, `compiler/`) | M | Sonnet | Core IR equal to the reference's whole; equal line tables |
| 4 | `nazm build` in Nazm, the driver (group 1); `selfbuild.sh`'s glue replaced by it | L | **Opus** design, Sonnet port | `build --backend nazm` agreeing on the corpus |
| 5 | LIR → LLVM IR text in Nazm; `build`'s group 2 | L | Sonnet | the default backend, `--release`, `--debug` |
| 6 | `build`'s group 3 and `nazm runtime build`/`verify` | M | Sonnet | `build` whole for the kept targets |
| 7 | `run` (compiled and `--interpret`), `repl`, `comptime`, `test` without `NAZM_TEST_DRIVER` | M | **Opus** design | the interactive tier |
| 8 | `core-ir`, `mir`, `lir`, `capabilities`, `inspect`, `obligations`, `explain-cost`, `explain-flow`, `trace`, `profile` | M | Sonnet | the inspection commands |
| 9 | R2's effect facts; `context`; `repo` (port of `nazm-repo`); the MCP server's three tools | L | Sonnet | the agent commands whole |
| 10 | `bench`, `accel`; `contract` per question 1 | M | Sonnet | every command routed |
| 11 | R5's refusals (above), with R2's hand-backs | L | Sonnet | no refusal a user meets that Rust does not |
| 12 | The standard library and the documentation corpus without `NAZM_LIBRARY` | S | Sonnet | a `nazm` that runs from its archive alone |
| 13 | The harness remainder: contained runner, `host-run`, mutation campaign runner, bench, fuzz (question 3) | XL | **Opus** design | `xtask` needed only for the seed |
| 14 | The black-box suite against the Nazm-built `nazm`; R2 3.1, 3.2, 3.4 closed; `stays-rust.txt` revisited | L | Sonnet | the tests are the contract |
| 15 | The self-build through Nazm's `nazm build`: seed → 1 → 2 → 3 for the released set, contained | M | Sonnet | the chain of decision 7 on Linux |
| 16 | The fixpoint on macOS, aarch64 and x86_64 (Rosetta), per question 2 | M | **Opus** | 10.1's fixpoint |
| 17 | Windows x86_64 executables built by Nazm; the host-safe suite on the Windows host (`ssh win-dell`); `windows-toolchain` W3 | M | Sonnet | the third release target |
| 18 | The release path switched to the Nazm-built binaries; third-party notices of the shipped binary | M | Sonnet | **the cut-over** (10.1) |
| 19 | The seed frozen: a gate on `crates/` and `xtask/`'s seed part; `docs/internal/bootstrap.md`'s chain | S | Sonnet | 10.1 closed |
| 20 | The authorities (10.2): architecture, bootstrap, capability matrix, support, licensing, runbook | M | Sonnet | 10.2 closed |

Slices 8–12 depend only on 4 (and 7 for `trace`/`profile`); they can run in any order between 7
and 14. Slice 13 may run beside any of them (it touches only `toolchain/harness/` and `xtask/`).

## Open Questions — settled by the copyright holder, 2026-10-20

All four recommendations below were **accepted on 2026-10-20**. On the first, one correction to its
wording: the removed targets are not after-1.0 work. 0.11.0 ships macOS and Windows only, and each
removed target returns with its domain track (`v1-every-domain`) before 1.0, which waits for every
domain. The second extends the R6 rule: the macOS self-build may run on the host as serial
`cargo xtask host-run` steps, recorded in `docs/internal/runbook.md` when slice 16 lands.

The questions as they were put:

1. **The deferred targets.** The Rust `nazm` — the 0.10.0 release included — builds for Linux,
   WebAssembly, WASI, Android, iOS and five boards, and `contract` compiles to EVM and WebAssembly.
   The 2026-10-15 narrowing defers all of them in the Nazm pipeline until after 1.0. A cut-over
   before they are ported takes them away. **Recommended:** cut over without them and record each as
   removed for 1.0 in `docs/user/support.md` and `docs/user/stability.md` (their port is after-1.0 work already
   decided), rather than holding the cut-over for R3 8.3 and an EVM back end.
2. **The macOS fixpoint.** The runbook keeps the self-build contained, and the container is Linux:
   a macOS fixpoint runs macOS executables, stage after stage. **Recommended:** a *serial host
   self-build* — every step one `cargo xtask host-run` (2 GiB, one at a time, the withdrawal
   conditions as now), the stage loop outside the runner — recorded as an extension of the R6 rule.
   The alternative is a macOS virtual machine with a memory ceiling as a second contained runner.
3. **Fuzzing after the seed.** R7 left fuzzing as cargo-fuzz targets of the Rust compiler's
   in-process APIs; after the cut-over they fuzz the seed, not the shipped toolchain.
   **Recommended:** coverage-guided fuzzing of the Nazm programs through slice 5's LLVM path —
   `clang`'s SanitizerCoverage and libFuzzer, the platform's, not bundled — with the R7 differential
   generators beside it; the alternative is differential fuzzing only.
4. **Where the harness must be by the cut-over.** `rewrite-in-nazm` decision 1 puts the harness in
   Nazm before publication. **Recommended:** the released `nazm` cuts over at slice 18 while slice
   13 may finish after it, before the release gate (10.3) — which runs the mutation catalogue and
   fuzzing and so needs it.

## Risks / Trade-offs

- **`build` is the largest single port** and the one everything after it rests on; slice 4 is split
  from 5 and 6 so the driver is settled on the generator the self-build already uses.
- **Containment friction.** Every comparison of a Nazm program is contained or one `host-run` at a
  time; slice 2 makes that a property of the scripts rather than of the person running them.
- **The suite against the Nazm `nazm` (slice 14) will find what the per-command comparisons did
  not** — that is its purpose; it is placed before the chain and the release path, not after.

## Slice 4 — `nazm build` in Nazm: the driver (design, 2026-10-20)

Group 1 of `build`'s flags (above), on Nazm's own code generator. The Rust `build --backend nazm`
is the oracle: its objects, its executables, its words and its statuses (decision 2).

### S4.1 Process structure: the front end in process, the pipeline and the generator as stages

`nazm build` is a command of the Nazm `nazm` (`toolchain/commands/build.nz`). It runs:

| step | where | what it holds |
| --- | --- | --- |
| the front end | **in process**: R2's `fx_check_in`, as `nazm check` runs it (`check.nz`, `front.nz`) | the whole compilation, then nothing: its diagnostics are written as the Rust build writes them and its Core IR document (`fx_core_document_with_sources`, what `compiler/diagnose.nz --coredoc-sources` prints) to the working directory, and the facts are let go before any stage starts |
| the pipeline | **a stage**: `nazm-pipeline build` (`toolchain/pipeline/main.nz`) | MIR, LIR (every unit, the heap's renaming applied), the runtime's units and a plan, written as files |
| the code generator | **a stage**: `nzcg` (`toolchain/codegen/main.nz`), once over every unit | one object per unit |
| the runtime's units | the platform's `clang -c`, as the Rust build compiles LLVM units | one object per unit |
| the link | the platform's `clang` (`cc` driver), MinGW-w64's for Windows | the executable, or `--objects DIR` |

Why not one program: the `nazm` program would carry the pipeline (its runtime text alone is 16k
lines) and the generator beside every command, and the front end building `nazm` itself — the
self-build's largest step, 1.3 GB of 2 GiB — would grow toward the limit; and the three would hold
one heap where now each is freed by its process ending. Why not the front end as a stage too: the
diagnostics must name the files as the user named them, which is `check.nz`'s port (already compared
byte for byte with the Rust `check`); a child would have to run the front end twice or `compiler/`
would grow a third driver mode. The pipeline and the generator are already programs, compared with
their Rust originals (R3, R9), and already in the self-build's fixpoint: the driver adds glue, not a
new builder. `compiler/` does not change.

The stages are found by `NAZM_PIPELINE` and `NAZM_NZCG` (the Rust build's variable), or in the
directory `NAZM_LIBEXEC` names (`nazm-pipeline`, `nzcg`); the standard library by `NAZM_LIBRARY`,
as every R5 command. A missing one is refused by name, status 4, before anything is compiled (the
Rust build's `--backend nazm` with no generator). Where they are installed is slice 12's.

### S4.2 The R6 rule when `nazm build` runs its stages on the macOS host

The rule (`docs/internal/runbook.md`, *What may run on the host*): one Nazm-built program at a time,
built with a counted heap of at most 2 GiB, admitted by `host-run`'s checks, under a deadline, its
peak recorded, anything heavier contained. The driver keeps it as follows.

1. **The driver is a host stage itself.** The Nazm `nazm` is built with `--heap-limit` of at most
   2 GiB and started on the host only by `cargo xtask host-run` (`toolchain/lib/stage-run.sh`), which
   admits it, holds the one-stage lock, and puts it and every child in one process group under one
   deadline.
2. **Each stage is admitted by host-run's checks before it starts.** The driver reads the stage's
   image as `host-run` does (`xtask/src/host_run.rs`): the counted heap linked (`nz.heap_malloc` in
   the file), one `N0406` limit in it, at most 2 GiB. Otherwise it refuses, status 4, with
   `host-run`'s name for the refusal (`no-counted-heap`, `no-heap-limit`,
   `ambiguous-heap-limit`, `heap-limit-too-large`), before anything is compiled. It does this
   everywhere, not only on the host: an unbounded stage is never run.
3. **One stage at a time.** The stages run strictly in sequence, the driver waiting on each. While
   one runs, the driver holds no work of its own: the front end's facts were released before the
   first stage started (its live counted heap is then the paths and the plan), and it starts no
   thread but the one draining the stage's error stream. The generator is run once over every unit,
   where the Rust build runs one `nzcg` per unit in parallel. The pipeline and the generator never
   run beside each other, beside the front end, or beside another `host-run`.
4. **The peak and the withdrawal conditions.** `host-run`'s `/usr/bin/time -l` reports the largest
   resident set of the driver and the children it waited for, and holds it to the driver's limit
   plus 256 MiB; so each stage is built with a limit no larger than the driver's (the self-build and
   the scripts build all four with the same `--heap-limit`). The driver also reads each stage's own
   peak (`process_peak_memory`) and applies the two conditions `host-run` applies, to the stage's own
   limit: a peak more than 256 MiB past it, or an `N0406` that did not end the stage with status 2.
   Either is reported as `WITHDRAWAL CONDITION`, `host-run`'s marker
   (`~/.cache/nazm-host-run/withdrawn`, or under `NAZM_HOST_RUN_DIR`) is written, and the build
   fails; a marker already there refuses the build (`withdrawn`), as it refuses `host-run`.
5. **Heavier stays contained.** A build is one driver and at most one stage. The self-build (many
   builds in a row), the suites and the comparison over many programs run contained, or on the host
   as a script starting one `host-run` at a time (`toolchain/commands/tests/build.sh`).

What this adds to the accepted rule, stated so the copyright holder can see it: while a stage runs,
two Nazm-built processes exist — the waiting driver and the stage — where `host-run` alone admits
one. The driver plays `host-run`'s part for its stage (the same image checks, one at a time, the
same withdrawal conditions); the counted heaps are the driver's small residue and the stage's ≤ 2
GiB, and the measured peaks (S4.6) are recorded with each run. If that reading is not accepted, the
fallback costs nothing in the design: the macOS host builds with a Rust-built `nazm` driving the same
stages, or contained only.

**Accepted by the copyright holder, 2026-10-20:** the waiting driver and one checked stage count as
one stage at a time under the R6 rule (`docs/internal/runbook.md`, *What may run on the host*).

### S4.3 What the stages are handed, and the counted heap in the LIR

`nazm-pipeline [--target T] build CORE.json OUTDIR STACK HEAP` (new, `toolchain/pipeline/main.nz`)
lowers once and writes `OUTDIR/lir.txt` (every unit as `nazm lir --ops` prints it), `OUTDIR/rt/NAME.ll`
(the runtime's units) and `OUTDIR/plan.txt` (the units' artefact names in link order, whether the
program has one thread, whether it calls C, whether it reaches TLS). The renaming `nazm build` does
in Rust is the pipeline's, not a `sed` of the driver's: under a heap limit every unit's imports of and
calls to C's `malloc`, `realloc` and `free` become the counted heap's (`nazm_lir::op::count_heap`),
every runtime unit but the stack's likewise, and the `heap` unit holds the limit; with no limit, a
hosted program that calls no C gets the small-block heap the same way (`small_heap`, `small`). The
runtime is the Nazm backend's: every part (the Rust backend's `baseline`), TLS where a unit reaches
it, `single` as the program decides it — not only the parts the units reach, which is the LLVM
backend's runtime; on Windows the C library's `snprintf` and `strtod` are MinGW's
(`c_library_for`).

### S4.4 One thread, the target and the link

- **One thread** is the pipeline's decision (`main` holds no `SpawnCap`, `NetCap` or `ForeignCap`):
  it goes to the generator as `--one-thread` and to the runtime's `single`, from the plan — not read
  back out of the runtime's text, as `selfbuild.sh` did.
- **Targets:** `aarch64-apple-darwin` (the default on Apple silicon), `x86_64-apple-darwin`,
  `x86_64-pc-windows-gnu` (objects with `--objects`, or linked where MinGW-w64 is the host's), and,
  for the self-build only, the two Linux triples, which must be named (`docs/user/support.md`: Linux
  is not a supported target). The Rust build refuses Linux for `--backend nazm`; the port's
  acceptance of it is the one intended difference, and the comparison does not count it.
- **Compiling the runtime's units and linking** are the Rust build's (`crates/nazm-cli/src/backend.rs`):
  `clang` with an environment of nothing but `PASSED` and `ZERO_AR_DATE=1`; `-O0 -Wno-override-module
  -c` and `-target` for a target not the host's, `-ffunction-sections -fdata-sections` on ELF; the
  link in the working directory under the output's own name, the objects in link order, the system
  libraries after them (none on macOS, `-lm` on Linux, MinGW-w64's on Windows), `-Wl,-dead_strip` or
  `--gc-sections`; TLS's libraries only when the first link fails and the program reaches TLS; the
  output published by rename. `--objects DIR` writes `NN-NAME.o` and `link.txt` as the Rust build
  does.

### S4.5 The object cache

An object is a function of the unit's LIR text, the generator, the target, the runtime and whether the
program has one thread; the key is the BLAKE3 digest of those (the generator's file digest, the
target, the runtime's ABI revision and digest — `nazm-pipeline runtime-digest` — the one-thread bit
and the LIR text), and the entry is R3's envelope (`toolchain/pipeline/objcache.nz`, `nazm.object/1`)
in the project's store, as the Rust build files its Nazm-backend objects. A runtime unit is LLVM text
and is keyed exactly as R3 defined it (`object_key` over the text, the backend identity and the
configuration `clang -###` resolves). The Rust key digests its in-memory LIR module, the port's the
module printed — one function of the other — so the two stores never confuse an entry; they do not
share one either. `--no-cache` compiles everything and reads nothing. The first implementation
neither reads nor writes the store (a cache is derived data: its absence changes no object), as
`check.nz` did with the check cache; the keyed store follows in this slice or the next and is listed
in `tasks.md` until then.

### S4.6 What is carried, refused and compared

Carried: FILE, `-o`, `--json`, `--target`, `--objects DIR`, `--link FILE`, `--no-cache`,
`--heap-limit`, `--stack-size`, `--deny-warnings`, `--backend nazm`, TLS's libraries. Refused by name
with status 6 (R5's convention): `--backend llvm` — the default, so `nazm build FILE` needs
`--backend nazm` until slice 5 — and `cranelift`; every flag of groups 2–4; a package's build (its
manifest's `heap-limit`, `--locked`, `--features`); `--help` and clap's usage errors (the help text is
not ported in this slice); a construct the pipeline cannot lower (its own message, status 6).

The comparison (`toolchain/commands/tests/build.sh`): over `tests/compat/v1/{run,trap,refuse,check}`,
`compiler/conformance/` and `toolchain/codegen/tests/programs/`, the Rust `nazm build --backend nazm`
(its `nzcg` run through a wrapper that takes `host-run` one at a time) against the Nazm-built one
(through `stage-run.sh`): standard output, standard error and status, the executable byte for byte,
and with `--objects` every object and `link.txt`. Agree, differ, refused (status 6, with its reason)
and skipped (the reference cannot build it) are counted apart.

### S4.7 The self-build through `nazm build`

`selfbuild.sh`'s builder becomes `nazm` (the driver and the front end), `pl` and `cg`; `fe` is still
built, for the Core IR reference check. Stage 0 is the seed's `nazm build --heap-limit`; stage *s*
builds every program with stage *s−1*'s `nazm build --backend nazm --no-cache --heap-limit 2G
--target T`, its `pl` and `cg` as the stages. The glue (`build_with`, the `sed`, the `awk` split, the
`grep` for one thread, `clang -c`, `cc`) is gone. The fixpoint compares the executables; the Core IR
check runs the last stage's `fe --coredoc-sources` beside the seed's `core-ir --with-sources`.

### Slice 4 — the evidence

- **The summation rewrite.** The first run found two programs (`tests/compat/v1/run/stdlib.nz`,
  `compiler/conformance/sequences.nz`) whose objects differed: the Rust build rewrites the summation
  idiom in Core IR before MIR (`nazm_service::vectorize`, N66) and `nazm lir --ops`, which R3 was
  compared with, does not. `toolchain/pipeline/vectorize.nz` ports it; `pipeline build` applies it.
- **The comparison**, `toolchain/commands/tests/build.sh` on the macOS host (one `host-run` at a
  time; the reference's `nzcg` through `host-run` too), 2026-10-20: 123 inputs
  (`tests/compat/v1/{run,trap,refuse,check}`, `compiler/conformance/`,
  `toolchain/codegen/tests/programs/`) × 6 modes (`exe`, `heap` with `--heap-limit 64M`, `objects`,
  `x86` and `windows` with `--objects`, `cached` built twice over one object store): **738 agree, 0
  differ, 0 refused** — executables, every object and `link.txt`, standard output and error and
  the status byte for byte, the refusals and check failures with their diagnostics included.
  Largest host-run peak (the driver with its stages, and the reference's `nzcg`): 77 MiB; no
  withdrawal condition.
- **The self-build through `nazm build`**, `cargo xtask contained selfbuild` (heap limit 2 GiB per
  built program), 2026-10-20: **passed** — stage 0 (the seed) built `nazm`, `pl`, `cg`; stages 1–3
  each built 9 programs through the previous stage's `nazm build --backend nazm`; stage 1 vs 2 and
  2 vs 3: 9 executables identical, 0 differ; Core IR: 9 documents identical to the reference's;
  66 corpus programs built by stage 3 run as the seed's builds do; 68 run by the self-built
  interpreter as by the seed's; `nazm-check` byte for byte (16 gates); the heap probe stopped with
  `N0406` at 224.6 MiB resident. Peak resident memory of a whole build (the driver and the stages
  it waited for): largest 1,483.9 MiB, `nazm build` of `toolchain/commands/nazm.nz` (the front
  end in process); `pl` 579–593 MiB, `cg` 285–292 MiB. The first run found the driver reading a
  stage's heap limit from the first `the heap limit of` text in its image — the pipeline carries
  that text as a template — and so taking the stage as unlimited: fixed (`bd_limits`).

## Slice 5 — the LLVM path (2026-10-20)

Group 2 of `build`'s flags on the default backend: `--backend llvm` (now the default), `--opt-level`,
`--emit-ir`, `--debug`, `--release`, `--layout`. The Rust `build` is the oracle, as in slice 4.

- **Where it lives.** In the pipeline stage, not the driver: `nazm-pipeline build --llvm`
  (`toolchain/pipeline/main.nz`) writes each unit as LLVM text (`OUTDIR/NAME.ll`) beside the runtime's
  units (`OUTDIR/rt/NAME.ll`) and the plan; there is no code-generator stage on this backend, so the driver
  starts one stage and `clang`. The emitter reads the unit's instruction text (what `nazm lir --ops`
  prints) rather than LIR structures: `ops.nz` already writes that text and the generator's reader
  already depends on its grammar. Two additions the LLVM text needs and the printed form lacks are
  written only for it (a flag in the needs map, so `nazm lir --ops` is unchanged): the binding each
  variable and slot holds (`vname`/`sname` lines, shown as comments) and the root file's name.
- **Ports.** `llvm.nz` is `op/llvm.rs` (failure bit or unwinding per target, `notail` in call cycles,
  weighted branches, the inlined stack check, `nz.failed_now` read in place); `lldebug.nz` is `debug.rs`;
  `llpost.nz` is what `LlvmText::generate` does after the text (plain thread-local state in a
  one-thread program, `inline_reference_counting`, the counted or small-block heap's renaming) and
  `release.rs`'s `stack_protected`; `ops.nz` gains `op/soa.rs` (`--layout soa`, for both backends). The
  runtime is the units' reach (`runtime_units`, as `pipeline runtime` already gave it), not the Nazm
  backend's every part; `--link` turns the small-block heap off, as the Rust build does.
- **The driver.** `clang -O{n} -Wno-override-module -c` per unit (a section per function on ELF,
  `-flto=thin` for whole-program), the link as `Backend::link` (`-flto=thin -Wl,-mcpu,CPU` at `-O2` and
  above on macOS, `-Wl,-pie` for `--release`, then `strip` and `codesign --force --sign - --options
  runtime`), `dsymutil` for `--debug`, `--emit-ir` beside the output. `--release` conflicts, its
  usage refusals (exit 5) and `--layout`'s are the Rust build's. This slice filed no LLVM object and kept no ThinLTO cache; slice 6 does both (*Slice 6*, *The object stores*).
- **A `--debug` executable is not reproducible between two processes**, Rust or Nazm: its debug map holds
  the build's working directory (`prog.nazm-PID/`), so the comparison does the units' text and objects
  byte for byte and the executable through `dwarfdump`.
- **Not carried by slice 5** (done in slice 6): `--build-report`, `--summary-json`, `--timings`, `--lib`, the
  flags of groups 3 and 4.

### Slice 5 — the evidence

- **The text**, the pipeline's against the Rust `build --emit-ir` over the 78 programs of
  `tests/compat/v1/{run,trap}`, `compiler/conformance/` and `toolchain/codegen/tests/programs/` that
  the Rust build builds: every unit and every runtime unit byte for byte for `aarch64-apple-darwin`,
  `x86_64-apple-darwin`, `x86_64-pc-windows-gnu`, `--heap-limit 64M`, `--debug` and (host) `--release`.
- **The comparison**, `toolchain/commands/tests/build.sh`, one `host-run` at a time, 123 inputs × the
  modes `llvm`, `llvm-heap`, `llvm-objects`, `llvm-x86`, `llvm-windows`, `llvm-x86exe`, `llvm-ir`,
  `llvm-irexe`, `llvm-O1`, `llvm-O2`, `llvm-O3`, `llvm-debug`, `llvm-debugexe`, `llvm-release`:
  **1722 agree, 0 differ, 0 refused**; `soa` and `llvm-soa` (`--layout soa`) 246 agree, 0 differ;
  slice 4's six modes again: see `tasks.md` 5.1.
- **The self-build on the LLVM backend**: see `tasks.md` 5.3.

## Slice 6 — the rest of `build` (2026-10-20)

Group 3 of `build`'s flags, the forms of the command line, and `nazm runtime build` and `verify`, for the kept
targets. The Rust `build` is the oracle, as in slices 4 and 5; `toolchain/commands/tests/build.sh` compares
every mode below, and its `args` part (`tests/args/build.txt`) every command line.

- **Where it lives.** `buildcli.nz` declares the arguments as `cli.rs` does, with clap's help text, and reads them
  through `cli.nz` (extended with possible values, hidden arguments, the `u8` and size value parsers and clap's
  required-set ordering of a usage line). `build.nz` is the driver: `bd_prepare` (a package's directory is its
  `main`, `--locked`, the profiles), `bd_preflight` (`preflight`'s checks in the Rust build's order and words),
  the front end, the stages, `--build-report`, `--summary-json`, `--timings`, `--lib`, `--runtime`, and
  `runtime build|verify`. `archive.nz` is `archive.rs` for Mach-O and COFF members, `buildrt.nz` the runtime
  artifact's `fits`, `buildprov.nz` `provenance.rs` and the SBOM. The pipeline gained `--lib`, `--prebuilt`,
  `llvm-get`, `llvm-put`, `runtime-abi`, `runtime-artifact`, and the plan's `needs`, `shared` and `export` lines.
- **The object stores.** Every LLVM unit is looked up and filed under R3's keys through the `clang -###` probe,
  the runtime's and the standard modules' units in the user cache, the rest in the project's store; a
  whole-program link names the linker's cache `STORE/lto`. The report's `reused` and `stored` agree with the Rust
  build's (`report-cached`). Not carried: the relink cache (`link/`).
- **Not carried, by name (status 6):** the targets the cut-over removes where the Rust build would go on to build
  them, `--backend cranelift`, `--harness` (slice 7), a restriction profile other than `general`, a manifest's
  `heap-limit`, `[features]` and registry dependencies (the front end reads none), a runtime manifest that is not
  JSON. Where the Rust build refuses, so does this one, in its words (`decisions-log.md`).

## Slice 1 — the evidence

- The checkout's `nazm check` of `toolchain/interp/main.nz` and `toolchain/harness/check/main.nz`:
  before, 1 `N0359`, 13 `N0637`, 1 `N0300`, 1 `N0355` (interpreter) and 1 `N0300` (`nazm-check`);
  after, no errors. `toolchain/harness/mutate/main.nz` still checks.
- Both built by the checkout's `nazm build --no-cache --heap-limit 2G`: **passed**.
- Through `cargo xtask host-run` on the host, one at a time: the interpreter over five compatibility
  programs that reach the changed code (`arrays`, `equality`, `r1-patterns-tuples`,
  `collections-encoding`, `records`): standard output and error identical to the seed's `run
  --interpret`, status agreeing as zero or not (host-run reports only that) — **5 agree, 0 differ**;
  peaks 3–12 MiB. `nazm-check` over the tree: its 16 gates' report lines are each in `cargo xtask
  check`'s report — **agree**; peak 82 MiB; both exited 0.
- `cargo xtask contained selfbuild` with the interpreter and `nazm-check` added: see `tasks.md` 1.4.

## Slice 7 — the interactive tier (design, 2026-10-20)

`run` (compiled and `--interpret`), `repl`, `comptime`, and `test` without `NAZM_TEST_DRIVER`. The
oracles are `crates/nazm-cli/src/{compiled_run,interpret,live,test,harness}.rs` and `cli.rs`'s
declarations; every output, word and status is theirs (decision 2) except the differences S7.8
lists. Depends on slice 4 (the driver) and, for `test`'s native leg as the reference runs it, on
slice 5 (the default backend).

### S7.1 Process structure: the interpreter in process, the build as `nazm build` runs it

| command | what runs | in process | children |
| --- | --- | --- | --- |
| `run FILE` | the front end, the build, the program | the front end and the driver (S4.1) | the pipeline and the generator as stages (S4.2), the platform's `clang`, then **the program** |
| `run --interpret FILE` | the front end, then the interpreter | both | none |
| `repl` | per line: the front end over the session text, then the interpreter | both | none |
| `comptime FILE F` | the front end, then the interpreter on one function | both | none |
| `test PATHS` | per case: two legs | discovery only | `nazm run --interpret …`, and `nazm build …` + the executable, as the reference |

**The interpreter is a module of `nazm`, not a stage.** `repl` and `comptime` need it in process
(a REPL line is milliseconds of work; a stage per line would cost a process and a Core IR file per
line), and `run --interpret` then shares the path. It is bounded by the `nazm` process's own
counted heap (2 GiB in the development builds; the released `nazm` is built without a limit, as the
Rust one has none — slice 18 builds it so), so it needs no admission of its own. The `interp`
program stays (the self-build compares it with the seed's `run --interpret`); both are one code
path:

- **`toolchain/interp/entry.nz`** (new): `report`, `refused`, `show`, `memory_line` and the result
  handling move here from `toolchain/interp/main.nz`, made `pub`; `interp/main.nz` keeps only its
  argument parsing and calls them. Added: `pub fn interp_run(doc: Str, root: Str, std: Str, limits:
  Limits, args: Strs, json: Bool, reports: Reports, caps: Caps) -> Int` — load the Core IR document
  (`load`), make the VM (`vm_new`), `run_program`, and write the outcome exactly as `interp/main.nz`
  does today, returning the status (never `exit_with` inside); and `pub fn interp_constant(doc,
  root, std, limits, fid) -> Result[Str, Str]` (S7.4).
- **`toolchain/commands/interpret.nz`** (new): the only module of `toolchain/commands/` that imports
  `toolchain/interp/`. It never imports `compiler/syntax.nz` or `compiler/lex.nz` directly (`Prog`
  and `fail` are exported on both sides: `N0207`); it receives the Core IR document as a `Str` from
  `front.nz`'s functions. `run.nz` and `live.nz` (`repl`, `comptime`) import it.
- **The document is the seam.** The front end prints the document in process
  (`fx_core_document_with_sources`) and the interpreter `load`s that text — the path the self-build
  already compares. Building `Prog` from the facts directly is not done: it would be a second loader
  with no oracle.
- **Capabilities.** `toolchain/commands/nazm.nz`'s `main` gains `OutCap`, `TimeCap`, `NetCap` and
  `RandomCap` (it has `IoCap`, `ProcessCap`, `SpawnCap`, `VouchCap`), passed into the interpreter's
  `Caps`.
- **The runtime's own reports.** The Nazm-built `nazm` is itself a Nazm program: its runtime answers
  `NAZM_RESULT_REPORT`, `NAZM_MEMORY_REPORT` and `NAZM_SCHED_REPORT` when `main` *returns*
  (`crates/nazm-runtime/src/entry.rs`). So every command path of `nazm.nz` ends in
  `exit_with(status)` and `main` never returns (true today; a test holds it:
  `NAZM_MEMORY_REPORT=1 NAZM_SCHED_REPORT=1 NAZM_RESULT_REPORT=1 nazm run --interpret F` prints the
  interpreted program's lines only, as the Rust `nazm` does). The interpreted program's reports are
  the interpreter's `Reports` record, which `run.nz` fills from those variables — what
  `interp/main.nz`'s flags give it.

### S7.2 `run FILE [-- ARGS]`, compiled

1. **The flags** are `cli.rs`'s: `FILE`, `ARGS` after `--`, `--json`, `--interpret`,
   `--max-iterations N` and `--max-depth N` (both `requires = "interpret"`; the reference's value
   parsers and words: depth 0 and > 1,000,000 refused), `--locked` (accepted and ignored, as the
   reference does), `--harness SPEC` (hidden; S7.6). `--profile` and `--features` are refused by
   name, status 6, until slice 6 gives `build` packages; then `run` passes them on.
2. **The build** is `build.nz`'s, called as a function: `build_command`'s body becomes `pub fn
   bd_build(req: BuildRequest) -> Int` (`BuildRequest`: file, output, target, backend, opt level,
   heap limit, cache on/off, harness spec, `run_mode: Bool`); `build_command` parses its flags into
   a request and calls it. `run` calls it with: the host target; **`--backend nazm`**, the code
   generator (the reference's `run` used Cranelift at `OPT_LEVEL 2` for compile speed; Cranelift is
   gone by decision 3 of `rewrite-in-nazm`, and the R9 generator is the fast-to-compile backend that
   replaces it; `--backend llvm` stays `build`'s default); no heap limit (the reference passes
   `heap_limit: None`); the object cache on (the project store, and the user store once 4.4 lands);
   `run_mode = true`, which is the reference's `Choice.run`: no path line, no authority line, no
   build report, no checker warnings, and the native-only refusals (`UNSUPPORTED_CONSTRUCT`,
   `UNBOUNDED_SPECIALISATION`, `GENERIC_INSTANCE_LIMIT`) carry `build/lower.rs`'s run help and end
   with its `N error(s) in compiling this program. Nothing ran; …` line and status 1. A build that
   fails returns its status unchanged; nothing runs.
3. **Where.** The executable is `WORK/STEM` (`STEM.exe` on Windows) in `WORK = os_mkdtemp($TMPDIR
   or /tmp)`, mode 0700, made by this call; failing that, the reference's "cannot make a working
   directory…" words and status 4. On every path out the executable and `WORK` are removed (the
   driver already removes its own work directory). The directory's name is not observable (the
   reference's `nazm-run-PID`, the port's `nazm-` and twelve characters): not a difference.
4. **Arguments, environment, streams.** The program is started with `os_spawn_with(EXE, ARGS, "",
   ENV, 0)`: `ARGS` exactly as given after `--`; `ENV` this process's environment whole
   (`env_vars`), so `NAZM_RESULT_REPORT` and the rest reach the program as they do through the
   reference's inherited environment; the same process group (Ctrl-C reaches both, as with the
   reference). The language has no spawn with inherited streams, so `run` **relays**, in three
   tasks: this process's standard input to the child's (64 KiB reads; at end of input the child's
   input is closed; a write the child refuses — it closed its input — ends that relay quietly); the
   child's standard output to `os_stdout()` and its errors to `os_stderr()` with `os_write`, raw
   bytes, each chunk as it arrives. `run` waits for the child, then for both output relays to reach
   end of file; the input relay is abandoned (it may be blocked on a terminal; `exit_with` ends it).
   Failing to start: "could not run the built program: …", status 4.
5. **The status** is `compiled_run.rs`'s `passed_through`: the child's code; killed by signal `s`
   (`os_wait` answers `256 + s`) → `128 + s`; anything else → 255. `run` ends with `exit_with` of it.

### S7.3 `run --interpret`

`interpret.rs` in order: the root decided (`could not read…`/`is not a directory` → 3, else 1);
`--harness` applied when given (S7.6); the program loaded and checked by the front end in process
(all-`MODULE_NOT_FOUND` → 3; other errors: their diagnostics, `nazm: N error(s)`, 1); the document
printed and handed to `interp_run` with `--max-iterations`/`--max-depth` (defaults 10,000,000 and
512), the arguments after `--`, `--json` for a failure's rendering, and the reports from the
environment. Outcomes: a runtime failure is one diagnostic and status 2; a result is
`end_with_result`'s (`NAZM_RESULT_REPORT` set: printed, 0; an `Int` 0–255: the status, nothing
printed; outside: `N0416`, 2; any other value printed, 0). The `NAZM_MEMORY_REPORT` and
`NAZM_SCHED_REPORT` lines are the interpreted program's, on standard error, after the run. The front
end's facts are released before the VM is made (S4.2's discipline: one large structure at a time).

### S7.4 `comptime FILE FUNCTION [--max-iterations N] [--max-depth N]`

- **The boundary** is the reference's: one function of the **root module**, with **no parameters**
  and declared **`! {}`** (no effect, so it cannot reach the host), evaluated whole by the
  interpreter under the iteration and depth budgets — no time limit, no partial evaluation, nothing
  else folded. Nothing of the file's `main` runs; the file needs none.
- **The steps.** The file opened as `opened::opened` does (status 3 or 1 as there); the front end
  lowers it **without an entry** (the document's `entry` is `null` and every function of the root
  module is in it: the reference's `Entry::Absent`; the slice's first task checks that
  `fx_core_document_with_sources` of a file without `main` keeps every root function, and if it
  prunes from `main`, adds the entry-less mode to `compiler/core.nz` in this slice); the function
  looked up by name among the root module's facts and refused with `N0393` and the reference's three
  messages, label and help (absent; has parameters; not pure); then `interp_constant` with its id:
  the VM's entry set to that function (`Prog.entry`), run with no capabilities, the value rendered
  with the interpreter's `show` — the reference's `Display`.
- **Output and status.** The value and a newline on standard output, 0. Every error — a refusal, a
  check error, a runtime failure (`N0400`, `N0402`, `N0403`) — is rendered as text (never JSON) on
  standard error with status **1, not 2**: the reference's choice, kept.

### S7.5 `repl`

- **What the session keeps between lines: definitions only.** An ordered list of `{name, text}` —
  `fn`, `struct` or `enum` lines (with an optional `pub `), in first-given order; a redefinition
  takes its predecessor's place. **No `let` bindings, no values, no imports** carry from one line to
  the next (each expression line is a fresh program), exactly as `live.rs`.
- **A definition line** is checked as the session text — every definition joined by `\n`, then
  `fn main() -> Int { 0 }` — through the front end's in-memory check (`fx_check_over`, the session
  text as the root's contents, under the name `live.rs` gives it). Defining `main` is refused with
  the reference's sentence. On errors, a diagnostic whose span lies in another definition (by byte
  layout: `owner`) gives "redefining `g` is refused: `f` no longer checks against it" and the
  rendered diagnostics; the session is left unchanged. Otherwise `defined `n`` or `redefined `n``.
- **An expression line** is tried in three wrappers in order, and the first that checks is run in
  the interpreter with the default limits: `fn main(io: IoCap) -> Int ! { io } { EXPR }` → `= N`;
  `… { if EXPR { 1 } else { 0 } }` → `= true`/`= false`; `… { print(EXPR); print("\n"); 0 }` → the
  printed text and nothing else. None checks: the first wrapper's diagnostics. A runtime failure is
  shown rendered.
- **Commands** `:quit`/`:q`, `:reset` ("the session is empty"), `:defs`. No prompt; blank lines
  skipped; everything — errors included — on standard output, flushed after each line; status 0 at
  end of input or `:quit`.
- **Memory.** Each line's front-end facts and VM are let go before the next line is read; the
  session text is the only state. A line that drives `nazm` to its own heap limit ends the session
  with `N0406` (status 2) in the development builds; the released `nazm` has no limit.

### S7.6 `--harness SPEC` on `run` and `build`

`test`'s legs pass `--harness test:NAME`, `fuzz:NAME:CASES` or `bench:NAME:N` to `run --interpret`
and to `build` (`harness.rs`); `build.nz` refuses `--harness` today (`bd_later`). Ported as
`toolchain/commands/harness.nz`: the spec parsed (malformed: "`--harness X` is not `test:NAME`…",
status 5); the file's text transformed exactly as `harness::text` does (its `main` blanked with
offsets kept, the generated `main(nz_harness_io: IoCap, nz_harness_out: OutCap…)` appended, an `Err`
printed and `exit_with(2)`; fuzz inputs from the xorshift seeded 88172645463325252, lengths 0..64);
the result checked through `fx_check_over` with the transformed text in memory (the file on disk is
not rewritten), so diagnostics still name the user's file and its offsets.

### S7.7 `test` whole

- **The driver** is `NAZM_TEST_DRIVER` when set (the seam stays: the comparison scripts point it at
  the reference), else **this executable**, the reference's `current_exe()`. Nazm has no
  `current_exe`; the port resolves `arg(0)`: containing a `/`, `os_realpath` of it (relative to the
  working directory); otherwise the first `PATH` entry holding an executable file of that name, then
  `os_realpath`. Not found: the reference's driver-failure words, status 4. The "not carried"
  refusal (status 6) is removed.
- **Discovery and reporting are already the reference's** (`test.nz`, R5, byte for byte): a
  directory's `.nz` files sorted; `NAME.nz` with `NAME.expected` a golden case; every top-level
  `@test`/`@fuzz` function a case `STEM::fn` (`@bench` skipped); `@test(...)` with arguments expects
  status 2; `--filter` a substring; the legs `DRIVER run --interpret [--harness SPEC] FILE` and
  `DRIVER build [--harness SPEC] FILE -o TMP/caseI` + the executable, each with
  `NAZM_RESULT_REPORT=1`, sequential; the text report, `nazm.test/1`, `nazm.test-summary/1`;
  statuses 0, 1, 3, 4. This slice changes only that the legs now exist in the `nazm` under test. The
  `@cfg` feature/package/profile refusal stays until slice 6.
- **Under the R6 rule** `test` builds and runs programs without a heap limit, so in this repository
  it runs only contained (the runbook already lists it), and so does `run`'s compiled leg (S7.8).

### S7.8 What is compared, and the intended differences

- **Comparison scripts** (`toolchain/commands/tests/interactive.sh`, contained only, as `run.sh`
  is): over `tests/compat/v1/{run,trap,refuse,check}`, `compiler/conformance/`, `bench/programs/`,
  the interpreter's R4 suites and the 66 self-build corpus programs, the Rust `nazm run`, `run
  --interpret`, `comptime` (every parameterless `! {}` function of each file, and one refusal of
  each kind per file) and `test` (each directory) against the Nazm-built one — standard output,
  standard error, status, byte for byte; `repl` over scripted sessions
  (`toolchain/commands/tests/repl/*.in`: definitions, redefinitions refused and accepted, the three
  wrappers, `:defs`, `:reset`, runtime failures) against the reference. `run` is also given
  arguments, 1 MiB of standard input, programs ending 0–255, and one killed by a signal. Agree,
  differ, refused and skipped are counted apart.
- **Intended differences, not counted:** (1) `run`'s native-refusal help says the program
  "compiles, with Nazm's code generator" where the reference says "with Cranelift"; (2) the
  runaway-recursion wording (`N0403` "at N calls" against the fixed depth), accepted in slice 1 —
  compared by code, output and status; (3) a program whose grandchild keeps its standard output open
  keeps `nazm run` waiting until that pipe closes (the relay), where the reference returns at the
  child's exit; (4) a program the code generator refuses and Cranelift compiled — each listed with
  its construct; none is expected after R9, and any found is a generator defect for slice 5's
  backlog, not a reason to route `run` through LLVM.
- **Host smoke** (`host-run`, one at a time): `run --interpret`, `comptime` and `repl` (single
  processes, the interpreter inside the bounded `nazm`) over slice 1's five programs.

### Slice 7 — the evidence

`toolchain/commands/tests/interactive.sh`, the Nazm `nazm` against the Rust one, standard output, standard error and status byte for
byte (2026-10-21). `run --interpret`, `comptime` and the command lines on the macOS host, one `host-run` at a time, heap limit 2G;
`repl`, compiled `run` and `test` (which need standard input or build without a heap limit) in `cargo xtask contained run`, from a
checkout under `$HOME`, in slices of the corpus (`INTERACTIVE_SLICE=K/N`, a contained run is held to an hour).

| part | agree | differ | refused | intended |
| --- | --- | --- | --- | --- |
| command lines (`run` 57, `comptime` 20, `repl` 7) | 84 | 0 | 0 | 0 |
| `run --interpret` over 445 inputs, plain, `--json`, with arguments, and the three report variables | 1341 | 0 | 0 | 0 |
| `comptime` (every function of no parameters, the budgets, and a refusal of each kind per input) | 1448 | 0 | 0 | 0 |
| `repl` (6 scripted sessions) | 6 | 0 | 0 | 0 |
| `run`, compiled (445 inputs; arguments, 1 MiB of input, every status, a signal) | 451 | 0 | 1 | 12 |
| `test` (every directory of inputs in four variants, and a fixture of every kind of case) | 234 | 0 | 8 | 0 |

- **Refused by name.** `run`: `compiler/conformance/refused/expanding-instances.nz` (the pipeline refuses N0358 where the Rust
  build reports it); `test`: the `@cfg` of a feature, package or profile (R5's refusal, until slice 6 gives `test` packages).
- **Intended differences, counted apart.** Eleven native refusals whose help says "with Nazm's code generator" where the reference says
  "with Cranelift" (difference 1), and the failing links of two foreign-function programs (`ffi.nz`, `fail_callback.nz`), whose
  linker lines name the working directory and the code generator's offsets while the sentence `nazm` ends with is the same.
- **Found and fixed.** `comptime` showed a non-scalar result as `value`: the reference's `Display` (`record(7 fields)`,
  `variant 0(1 fields)`, floats) is `ie_show`. The usage line of a missing `FILE` listed the options in declaration order after a
  `requires` (`cli.nz`); `--` hands the next value to the `last(true)` positional (`run -- FILE` is a missing `FILE`);
  `--max-depth`'s message names the GiB of stack `stack_for` computes (saturating at `usize::MAX`); a program ending 6 is not a
  refusal; `--harness` reaches the compiled path.
- **The runtime's own reports** never fire: `NAZM_MEMORY_REPORT`, `NAZM_SCHED_REPORT` and `NAZM_RESULT_REPORT` set, `run --interpret`
  and compiled `run` print the program's lines only, as the reference does.
- **Not done here.** The compiled leg's source-root, package and `--features` runs (slice 6's packages); the host smoke of `repl` (a
  `host-run` has no standard input).

## Slice 9 — the agent commands whole (design, 2026-10-22)

`context` and `repo` are the two commands R5 left refused (design *The rest of the toolchain*) because an agent answer needs what the front
end did not yet publish and a repository reader that did not yet exist in Nazm. Both are ports against the Rust oracle, as R5's were:
`crates/nazm-service/src/context.rs` and `crates/nazm-repo` (3.8k lines) written over R2's facts, compared byte for byte. The model is
Sonnet; the one place a design choice was needed is below.

### S9.1 R2 publishes a function's effects (task 9.1)

`compiler/sema.nz` keeps what `analyse_effects` already settled — the first reason for each effect a function requires — in the checker
(`Ck.fnrs`, the list the function used to build and drop), and `ck_fn_published` writes what a caller in another module must assume of a
function (`declared_effects`, else `assumed`: every effect the compatibility bridge covers, `foreign` too where a parameter can carry a
`ForeignCap`). `compiler/facts.nz` publishes them: `fx_fn_declared`, `fx_fn_required`, `fx_fn_published`, `fx_effects_names`, and per
function `fx_reason_count` with `fx_reason_effect`, `fx_reason_start`, `fx_reason_end`, `fx_reason_source` (`builtin`, `spawn`, `inferred`,
`declared`, `undeclared`, `indirect`), `fx_reason_builtin` and `fx_reason_callee`. R2's own comparison grows a mode for them, as the call
graph and the provenance summaries had one: `compiler/diagnose.nz --effects` (`fd_effects`), `toolchain/frontend-tests/refdump effects` and
`toolchain/frontend-tests/run.sh effects`.

### S9.2 `context` (task 9.1)

`toolchain/commands/context.nz` is `LanguageService::context` over the facts: the entity at a byte (`name_at`, then the reference index), the
outline symbol of a function, record or enum, its signature, fields or variants, the entities its declaration uses grouped and ordered as
the reference's `LinkKey` orders them, the records and enums it names, every use, the direct checked calls in and out (the order of
`hierarchy.rs`: the declaring file as `Path` orders it, then the name's place, then the name), the diagnostics inside it, a function's
effects (S9.1) and its provenance. It is the one function (`ctx_packet`) that `nazm context`, the MCP tool `nazm.semantic_context` (through
the command) and `repo` (`ctx_module_packet`, for a definition of a compilation it opened) all use. It refuses, as `snapshot` does, what the
facts do not carry: the compilations whose errors leave the facts' index unlike the reference's (`N0203`, `N0386`, `N0305`, `N0101`,
`N0334`, `N0610`), a function whose signature or parameters the facts do not name, and a checker that stops.

### S9.3 `repo` (task 9.2)

Four modules, as the Rust crate has them: `repoload.nz` (`manifest.rs`, `repository.rs`, `cargo.rs`, `catalogue.rs`: the layout, the
Cargo workspace as Cargo describes it, the mutation catalogue, the schemas, the sources, the state — BLAKE3 over each input framed by its
class, its path and its bytes, in the order they are read), `repocomp.nz` (`sources.rs`: one root compilation, opened with the source
root as the directory durable keys are measured from; its durable definitions are the snapshot's, each with where its name is),
`repomap.nz` (`map.rs`: the entities, their canonical order and `validate`) and `repotask.nz` (`task.rs`: seeds, closure, classes,
budget). The documentation corpus is `docs.nz`'s (`Corp`, made `pub`); the diagnostic index is `semantic.nz`'s (`sd_*`).

TOML: the Rust crate reads the workspace's `Cargo.toml`s and the catalogue with the `toml` crate, whose forms those files use and the R5
reader (`toml.nz`) did not: multi-line basic and literal strings (the catalogue's `find` and `replace`) and dotted keys
(`version.workspace = true`). `toml.nz` reads both now; every other form it still refuses by name (status 6).

`serde_json::Value` objects have their members in key order (the crate is built without `preserve_order`), so every `content` object and
every object inside one is written in key order (`jo`); every other object is written in the order its struct declares its fields.

### S9.4 The MCP tools

`nazm-mcp` asks `nazm context --json` for `nazm.semantic_context` (the `file` joined to the source root as `Path::join` does, which needs the
source root `root::decide` chooses: `source_base`), and `nazm repo --map|--task --json --root DOCS` for `nazm.repository_map` and
`nazm.task_context` (`--docs` is the repository, as for the documentation tools). Their arguments are read as `serde` reads them, in `serde`'s
words (`check_task`).

### S9.5 What is compared, and the intended differences

- `toolchain/commands/tests/agent.sh` (host, one `host-run` at a time, heap limit 2G): `context` at the offsets
  `context-positions.py` chooses in every input (the declarations' names and ends, uses, and places that are no name), compact and indented;
  `args` (`tests/args/context.txt`, `repo.txt`); `repo --map` in both forms; `repo --task` over seeds read from the reference's map
  (`repo-seeds.py`: every package, source root, root, module, document, schema and profile, samples of the targets, definitions, sections,
  mutations and tests, every diagnostic of the bad examples, each under the default intent and the first few of each kind under every
  intent), the budgets, the stale state and the invalid requests. Both sides read a copy of the repository made once, so that nothing edited
  meanwhile moves the state.
- **Refused, not intended differences.** `repo` and the MCP tools without a repository named (`--root`, `--docs`): the default is the
  repository the reference was built from, which a port cannot know (as `docs`); a TOML form `toml.nz` does not read in a `Cargo.toml` or in
  the catalogue; a compilation the front end does not carry (the checker stops). `context`: the list in S9.2.

### Slice 9 — the evidence

`toolchain/commands/tests/agent.sh`, the Nazm `nazm` against the Rust one, standard output, standard error and status byte for byte
(2026-10-22), on the macOS host, one `host-run` at a time, heap limit 2G (peak resident of `repo --map`: 109 MB).

| part | agree | differ | refused |
| --- | --- | --- | --- |
| `effects` (R2: `diagnose --effects` against `refdump effects`, 437 inputs) | 437 | 0 | 0 |
| `context` (4 offsets per input of the 437, compact and the first indented) | 3635 | 0 | 99 |
| `context` command lines (`tests/args/context.txt`) | 52 | 0 | 1 |
| `repo --map` (both forms) and `repo --task` (568 requests: every package, source root, root, module, document, schema, profile, diagnostic of the bad examples; samples of targets, definitions, sections, mutations, tests; every intent for the first of each kind; budgets, stale state, invalid requests) | 568 | 0 | 0 |
| `repo` command lines (`tests/args/repo.txt`) | 54 | 0 | 2 |
| MCP tools (`agent.sh mcp-gen`, `mcp-serve`, `mcp-cmp`; 16 inputs of about 60 messages: the argument errors, `nazm.semantic_context` at 4 offsets, the repository map, `nazm.task_context` over every kind of seed, every intent, a budget and the stale state) | 16 | 0 | 0 |

- **Refused (status 6), counted apart.** `context`: 97 over 7 inputs whose errors leave the facts' index unlike the reference's (S9.2,
  as `snapshot`), 2 over a record whose fields the facts do not publish; the one command line is `--source-root` naming a directory that
  does not hold the root (the loader's refusal, as `snapshot`). `repo`: the two command lines that name no `--root`.
- **Found and fixed while comparing.** A standard module's functions are no call-hierarchy items (a `callees` list of a program that
  calls `@std/…` was longer); the effect reasons are in effect order (`io`, `spawn`, then the effect parameter), not the order the
  checker met them; a `Value` object's members are in key order (a diagnostic's `primary` inside `content`); clap's usage of a missing
  required group has no `[OPTIONS]` and a missing value of an option with possible values lists them (`cli.nz`, which `docs` shares).
- **The MCP tools** run contained only (the server reads standard input, which a `host-run` does not have; the container has no Python): `mcp-gen`
  on the host writes the messages and the reference's answers, `mcp-serve` contained answers them (at most five inputs per container run: the
  runner caps a container's output at 8 MB, and an answer is base64 on standard output), `mcp-cmp` on the host compares. 16 inputs (the `examples`,
  a few of the bad examples, the compatibility and conformance programs) agree, 0 differ. Three faults of the harness and one of the port were
  found, none of them an intended difference:
  - the hang: `stage-run.sh` gives a contained program the standard input of `$STAGE_STDIN` (`/dev/null` by default), so the `< "$i"` on the
    command was replaced and the server saw an empty input; the messages go in through `STAGE_STDIN` now. A session then takes about 100 s;
  - the reference drops answers: it serves requests concurrently and, at the end of its input, abandons those still being worked on (a repository
    map takes seconds), so a recorded session lost different answers at each run. The reference's session is recorded with its input kept open
    until every request is answered (`session_patient`, `mcp-compare.py`);
  - the absolute-path call names the checkout the messages were generated in; in the container it is `/src` (`mcp-serve` rewrites it);
  - the port: `nazm.task_context` is an answer (`isError` false) when its status is `complete` or `partial` (`TaskResult::Available`), not only
    `available`.

## Slice 10 — `bench`, `accel`, `contract` (design, 2026-10-22)

Every command of the table is now routed. `bench` is carried whole; `accel` as far as its kernel; `contract` as far as it loads. What each
waits on is below, and the model is Sonnet throughout: no design choice here was open, only what the comparison may take.

### S10.1 `bench`

`toolchain/commands/bench.nz` is `bench.rs`: the files named (a directory's `.nz` files, directly inside it, sorted), every `@bench` function
found as `test` finds its functions (`test.nz`'s `tc_marked`, whose helpers `tc_run_program` and `tc_own_path` it shares), each built by this
executable (`nazm build --opt-level 2 --harness bench:NAME:N FILE -o EXE`), run once, and one row per function: `STEM::FUNCTION`, its file,
the iterations, the nanoseconds together and per iteration, as `nazm.bench/1` with `--json` and as a line otherwise. The comparison
(`tests/tools.sh bench`, and `args`) **never takes a timing and never runs a benchmark**: no input holds a `@bench` function that builds. It holds
every word before and instead of a measurement: the usage errors and help, a path that is no file or directory, a directory with no `.nz` file,
a file that cannot be read as UTF-8 (skipped), a file with no `@bench`, a function whose harness `nazm build` refuses (each diagnostic is the
reference's, which the driver of each side wrote) and the statuses 0, 1, 3. The shape of a measurement is the part nothing here executes: its
line, JSON object and the parse of the harness's `nazm-bench: NS SINK` line are checked against the reference's format strings as a unit (the
functions on their own, `toolchain/commands/tests/`'s scratch check recorded in the evidence), and the clock is the one thing the two sides cannot
print alike (an intended difference, S10.4). The `@cfg` of a feature, package or profile is refused as `test` refuses it.

### S10.2 `accel`

`toolchain/commands/accel.nz` is `accel.rs` and `nazm_service::kernel`, up to the point a provider would run the kernel: the front end
(`toolfront.nz`, the shared load, inputs read between the load and the check, every diagnostic as `emit` writes it: no count), the function
found in the root module, the shape (`(T) -> T` or `(T, T) -> T`, `T` an `Int`, `Float32` or `Float64`), every function it reaches held to the
rules of an eligible one — each refusal `N0394` at the place the reference puts it (the name's span from the checker, the result type's from the
tree, any other from the Core IR object's `at`) — and the OpenCL C source, generated from each function's Core IR object (`fx_core_function`,
`nazm.core-ir/3`, which slice 8 compared byte for byte), the functions numbered as Core IR numbers them (`nz_f<N>`: the checker's function index).
`--print-kernel` prints it, byte for byte. Then the inputs as the kernel's type (`i64`, `f32` and `f64` as Rust's `from_str` reads them: a
token that does not read is the reference's sentence), the element ceiling, the number of inputs the kernel takes and their lengths.

**The run (slice 11d, task 10.2)** is carried: after the inputs are read as the kernel's type, `accel.nz` records the failure sites of the generated source
(code, message and Core IR place of each checked operation: `N0400` for an overflow, `N0401` for a division by zero), calls the interpreter once per element
(`interp/entry.nz`'s session: `cx_open`, `cx_call`, the float calls added in slice 11b) for the reference answer unless `--no-check`, writes the kernel and the
inputs (each element little-endian, the kernel's width) into a scratch directory, writes out the embedded C host (`accelc.nz`: the OpenCL host or the CPU provider's) and has the platform's `clang`
compile it with the reference's flags, runs it, reads its one JSON line and the results, folds them in index order (`add` checked as `ints_sum`, `min`, `max`; a float
sum rounded to `Float32` at each step for a `Float32` kernel), holds them to the interpreter's (bit for bit, every NaN alike; or the same failing element and code), and prints the `nazm.accel/3`
line with its keys in the reference's order (`serde_json`'s sorted one), the kernel's identity (blake3 over the cache's framing of the source, device, driver and host text) and, for a failure, the
diagnostic at the operation's place with `at element N`. `auto` tries the OpenCL provider first and falls back to the CPU provider as the reference does, with its message and `provider.reason`;
where the GPU ran it the CPU provider runs it too (`cross_check`). A provider that cannot run on the machine (no OpenCL off macOS, no GPU, no `fp64`) is refused as the reference refuses it.

- **Intended difference, shape compared only:** every measured time: `timings_ms.build` and `.run`, and the `ms` of a transfer and of the fold. `accel-run.sh` replaces each by `N` in both
  outputs before comparing and never records or asserts a value. Nothing else is masked: the identity, device, driver, thread count, checksum, fold, reference verdict, statuses and
  both streams are compared byte for byte.
- **Still refused:** the CPU provider on a Windows host (its link libraries are not carried, and Wine is not a verification: Windows is not claimed). The OpenCL provider is macOS's, as in the reference.
- **Written differently:** the Nazm side's scratch directory is `os_mkdtemp`'s, not `nazm-accel-`'s; no output names it.

**Evidence (slice 11d, 2026-10-25, `toolchain/commands/tests/accel-run.sh`, the macOS host, one `host-run` per case, two lanes, the Nazm `nazm` against the Rust one):**
tiny inputs (at most ten numbers) over the 89 functions of `tests/accel`, results, refusals, statuses and both streams byte for byte, the measured times masked in both:
`cpu` 178 agree / 0 differ / 0 refused (ints and floats, with inf, NaN, `-nan`, 2^24+1 and an `Int` overflow), `zip` 178/0/0, `reduce` 178/0/0 (`add` of the ints, `max` of the floats), `opts` 267/0/0
(`--scalar`, `--no-check --reduce min`, an empty input under `--reduce max`), `auto` 89/0/0 (the GPU provider here, the CPU cross-check), `opencl` 89/0/0, `errors` 397/0/0 (a bad input, two and three
inputs, an input that cannot be read, no such function). `ACCEL_ALL_OPS=1` adds `min` and `max` of the ints, `add` of the floats and the float runs of `auto` and `opencl` (a sample of three files, 54 cases, 0 differ).

### S10.3 `contract`

`toolchain/commands/contract.nz` carries the command line (`cli.rs`'s, byte for byte) and what `contract` does before it reads the program: it
loads it as `opened` does and ends with the loader's words and status where it cannot; `--upgrade-check` loads and checks both programs (it holds
no profile) and ends with the old one's status where neither loads or checks. **Refused by name (status 6):** `--evm` and `--wasm` — the
EVM back end and the WebAssembly target are **deferred targets** (open question 1: the cut-over drops them, each returning with its domain track
before 1.0; `docs/user/support.md` and `stability.md` record them as removed when slice 18 edits them); and everything else once the program
loads, because `contract` first holds the module to the `web3` profile (`accounts` with `--accounts`), whose rules read the whole compilation's
call graph and call sites and write witnesses with no table in Nazm — **profiles other than `general` are slice 11's** (task 11.1), as
`check --profile` — and then reads the contract's facts (`nazm_service::contract`: the state record, each entrypoint's reads and writes,
`conserved`, whether a caller is checked; keccak256 for `--accounts`; the interpreter for `--txs`), which R2 does not publish. A contract that
loads therefore gets the refusal, never an answer; that part of the command is **not carried** until slice 11 and a hand-back to R2
(`fx_contract_*`) are done.

### S10.4 What is compared, and the intended differences

`toolchain/commands/tests/tools.sh` (host, one `host-run` at a time, heap limit 2G; the `bench` and `args` parts build the pipeline too, since
`bench` has the Nazm `nazm` build each harness): `args` (`tests/args/{bench,accel,contract}.txt`), `bench` over the fixtures of `tests/bench`
and the ones the script writes (a file that is not UTF-8, one that does not parse, a program that does not check, an empty directory), `accel`
over `tests/accel` (40 kernels and near-kernels: every function of each, with ints, floats, a zip, bad input and three inputs; 42 of the 178
function-and-kind pairs are kernels the reference prints, 136 refused) and the first functions of every input of check (`--print-kernel`),
`contract` over every input of check, the contract examples, the template and the front-end corpus's contracts.

- **Intended differences, not counted:** (1) the numbers of a `bench` row (`total_ns`, `ns_per_iteration`) are the clock's and are not compared, nor taken;
  (2) none other.
- **Refused, not intended differences:** `bench` an `@cfg` of a feature, package or profile in a file; `accel` the CPU provider on a Windows host (the run is carried since slice 11d); `contract` `--evm`,
  `--wasm` and every program that loads (S10.3).

### Slice 10 — the evidence

`toolchain/commands/tests/tools.sh`, the Nazm `nazm` against the Rust one, standard output, standard error and status byte for byte (2026-10-22),
on the macOS host, one `host-run` at a time, heap limit 2G.

| part | agree | differ | refused |
| --- | --- | --- | --- |
| `args` (`tests/args/bench.txt`, `accel.txt`, `contract.txt`: 122 command lines, every kind of usage error, help, and what each command then does) | 88 | 0 | 34 |
| `bench` (14 inputs with and without `--json` and `--iterations`, three files together; no benchmark run) | 41 | 0 | 3 |
| `shape` (`bench-shape.nz`: five rows and sixteen harness lines, against the hand-applied reference formats) | 21 | 0 | 0 |
| `accel` (every function of the 40 fixtures with ints, floats, a zip, a bad input, two and three inputs, and the first three functions of every input of check, `--print-kernel`) | 1709 | 0 | 0 |
| `contract` (every input of check with and without `--interface`, the contract examples, the template and the front-end corpus's contracts with `--txs`, `--accounts`, `--upgrade-check`) | 18 | 0 | 985 |

- **Refused (status 6), counted apart.** `args`: 22 of `contract` (a program that loads, `--evm`, `--wasm`), 11 of `accel` (a valid run), 1 of `bench`
  (`@cfg(feature …)`). `bench`: the `@cfg` file, in three forms. `contract`: 985 programs that load, whose `web3` profile and contract facts the port
  does not carry; the 18 that agree are the usage errors and the programs that do not load.
- **Found and fixed while comparing.** `emit` writes the diagnostics of `accel` and of `contract --upgrade-check` and no count (`ci_checked`, which the
  other commands share, adds `nazm: N errors`); a `--upgrade-check` where one program loads is the reference's to say whether it is a contract, so it is
  refused unless neither loads; `nazm build` of a harness needs the pipeline (`NAZM_PIPELINE`) before it reports the file's errors.
- **A slip, recorded.** The first `bench` part held one fixture whose `@bench` function builds (a `.txt` file named on the command line): it ran, twice
  per form, the trivial `fn b() -> Int { 1 }` for 1000 iterations on each side — the one place a timing was taken. It was found by a `total_ns` that
  differed, replaced by a function that does not build, and no run of a `@bench` function that builds remains in the scripts.

## Slice 11 — R5's refusals (design, 2026-10-24)

Task 11.1: no refusal that a user meets in the Nazm `nazm` where the Rust one answers, but the deferred targets (question 1). The tool that counts is
`toolchain/commands/tests/refusals.sh` (contained, 8 at a time, or on the host): it runs both programs on every input and every command, counts a status 6 from
the Nazm side as a refusal with its reason, and prints `CMD: A agree, D differ, R refused`. The inputs are the tracked programs of the example, compatibility,
conformance, code-generator, refusal, transfer and front-end corpora and (`REFUSALS_RS=1`) the Rust suites' own programs, 2865 in all; the language server's scripted
sessions (`lsp-gen.sh`, Python, on the host) and `patch`'s cases (`patch-gen.sh`) are written beforehand.

### S11.1 What was closed, and how

- **The index after errors.** The facts' reference index no longer has gates for `N0203`, `N0305`, `N0334`, `N0386`, `N0610`, `N0101` (R2 records as the reference does).
  `fx_check_service` is the compilation as the service analyses it: a module, over what the loader loaded when it reported errors (an import it could not resolve is no edge).
- **`check --profile`**: all 15 profiles over R2's facts, the pipeline's profile facts and loop bounds; `@cfg(profile = "…")` holds for the profiles in force.
- **`contract`**: the profile, the contract's facts, `--interface`, `--accounts` (keccak256), `--upgrade-check`, `--txs` (the interpreter through a call session).
- **The language server**: semantic tokens, code actions, call hierarchy, signature help (calls and constructions), several open documents (each analysed against the
  buffers, published in the order of identity paths; references from every compilation holding the file; workspace symbols across them), rename of an exported name across
  a declared workspace (N89) and rename over several documents. R2 records, for these, the written type names (`ck_written_type_at`), a call's instantiation as
  the types that existed when it was made (`ck_site_label`, `subst_found`), the binding a local entity is (`ck_ref_binding`, `ck_binding_slot`).
- **`patch`**: a file other than the root (the file's own compilation, as the service opens it), a workspace rename (one engine in `rename.nz`, over the open documents, shared with the
  language server), a local declared in a closure; the MCP `nazm.semantic_patch` in any file of the compilation.
- **`snapshot`, `diagnostics`, `context`**: a function defined twice (the one kept has a solution that holds nothing, so the provenance digest is the reference's), a package import the
  loader cannot resolve (no syntax recovery), an enum with a variant or a payload field written twice.
- **Found and fixed while comparing**: a plan's text is the loader's (a file without a final line break gets one), so the reference answers a rename of such a file with
  "the program changed while the rename was being planned"; the method of a plain impl of what is no trait, and a function that redefines a built-in, are read for their signature only.

### S11.3 What is compared, and what still differs

`refusals.sh` over 2865 inputs (and `patch-cases.txt`, 2870 cases), contained, 2026-10-24. check, fix, resolve, snapshot, diagnostics, patch: 0 differ, 0 refused. `lsp-*` (14 scripted modes,
2846 inputs each, `multi` 2822), contained, after slice 11c: every mode 0 differ, 0 refused (completion included: `complete`, `holes`). The last differences closed: a code action is offered only while the
open text is the text the loader gave the file (a file without a final line break has none, as the reference's plan is stale at once); an unresolved package import (`N0508`) is no syntax
error for signature help or completion, as `N0205` is not; the `for#item` the parser makes for a `for` pattern, and the qualifier of a method call's receiver (`m::T.f(x)`), are read as the reference's
tree reads them. `obligations`, `explain-flow`, `explain-cost`: 5 programs differ (`patterns-001`, `flow_v3-015`, `native_units-032`); `explain-cost` refuses 3 (`N0357`/`N0358`; counted before slice 11b closed `N0357`, not re-measured: S11.3 is the current account). These are open items, not intended differences.

Slice 11b, contained, 2026-10-25, a sample of 152 inputs (every third of the main corpus and the five of the open items): `obligations`, `explain-cost`, `mir`, `lir`, `explain-flow`, `contract`
(five forms), `check` and `check --profile` (`web3`, `accounts`, `embedded`, with and without the report) all agree, but: `lir` of `ffi_v2-012` (the reference refuses a C symbol defined twice, `N0383`, in
its lowering; the pipeline does not check it), `explain-flow` of `flow_v3-015` (the flow facts of a function exported to C: where the note is placed, an R2 hand-back), `contract --upgrade-check` of
`patterns-001` (the reference's message for a module that is not a contract). `native_units-032` agrees now. The MCP sessions of three files (the argument errors of the float and Unicode wording, the
patch tool's, and a session with no `--docs`) agree. `pf_enforce` now holds a program the checker warns of to the profiles, as the reference does (`contract` of `patterns-001`).

### S11.2 What stays refused, and why

- `contract --evm` and `--wasm`: deferred targets (question 1).
- **Polymorphic recursion** (`N0357`) is closed (slice 11b): `toolchain/pipeline/expand.nz` is `instance.rs`'s expanding-cycle rule over Core IR (nodes are a function's type
  parameters, a call adds an edge from each parameter its type argument mentions, expanding when it is more than the parameter; a closure's calls are its function's; one
  diagnostic per cycle). The pipeline renders it (status 3) and `ci_staged` writes it with `nazm: N errors`; the profile path treats it as the reference does, as MIR facts that were
  not computed (`the program's call graph was not computed`, `contract facts were not computed`). One input (`expanding-instances.nz`) agrees in `mir`, `lir`, `explain-cost`,
  `contract` (all forms) and `check --profile` (with and without `--profile-report`).
- `check --cache-report` without `--no-cache`: stays refused. The report's counts (`reused`, `missed`, `rejected`, `declined`, `stored`) are the check cache's own state, which the Nazm
  `nazm` does not keep (R5: the cache is not carried); a count made up for a fresh cache would be wrong for every later run. Closing it is the cache's port, not a report.
- **Manifests** (slice 11b): `heap-limit` (validated as `heap_size` does; the build refuses a package that sets one: the build's heap limit is its own flag) and a `[features]`
  table that no `default` enables (validated; `--features` naming a declared feature is refused, as `@cfg(feature ...)` is not evaluated) are read. Still refused: `[registry]` and
  registry dependencies (the registry solver, N90), a dependency's `features` and a `default` feature (both enable features), an array of tables.
- **MCP** (slice 11b): the float and Unicode `Debug` wording of `serde`'s argument errors is written (floats as the reference prints them, up to 15 significant digits; the characters
  of the common scripts as they are and the rest as `\u{..}`; any other character stays refused); the repository tools with no `--docs` read the repository the standard library
  (`NAZM_LIBRARY`) sits in, where the reference reads the one it was built from. `mcp-compare.py` tests the patch tool's argument errors and the no-`--docs` session
  (`agent.sh mcp-gen` writes it; `mcp-serve` runs it without `--docs`).
- `accel`'s run (hand-back 10.2): closed in slice 11d (S10.2). What stays refused is the CPU provider on a Windows host.
- A document named by two spellings of one path (a link), an MCP argument error whose `serde` wording needs a character outside the common scripts' Unicode `Debug` formatting (the float wording and the common scripts are written, slice 11b), and `repo` and the MCP
  documentation tools with no repository named (the reference was built from one; a port cannot know).
- A hover on a local of a method whose impl the reference drops for a generic reason (`generic_impls-009`): one input of the sample.
## Slice 12 — a `nazm` that needs no `NAZM_LIBRARY` (2026-10-24)

**How the Rust `nazm` does it.** The standard library and the core prelude are `include_str!`ed into `nazm-sema` (`stdlib.rs`, `prelude.rs`): no
installation directory. The runtime is inside the binary too. Only the code generator and (for the Nazm `nazm`) the stages are files, found from the
executable (`../libexec/nazm/`). `nazm docs` reads the checkout the binary was built from, which an archive does not have.

**Decision: carried, as generated modules of string constants, not a directory beside `bin/`.** A Nazm program cannot ask for its own path (`args`
excludes the program's name; there is no `os_exe` primitive, and adding one would change the runtime and every backend), so "a directory beside `bin/`"
is not findable. The library is `compiler/stdlib_data.nz` (`gen-stdlib.py`: `sd_std(name)`, `sd_prelude()`), read by `compiler/load.nz` and
`toolchain/interp/entry.nz` where `library` is "" (the three reads of `load.nz`: the module, the prelude, the prelude table). `NAZM_LIBRARY`, where set,
still wins (the comparison scripts and the harness use it; `NAZM_NO_LIBRARY=1` unsets it in `run.sh`, `tools.sh`, `agent.sh`, `inspect.sh`). Every
command's "set NAZM_LIBRARY" refusal is gone. The documentation corpus is `toolchain/commands/docsdata.nz` (`gen-docsdata.py`, the fourteen documents of
the manifest, 2.5 MB): `nazm docs` and the MCP docs tools without `--root` answer from it.

**Intended differences.** (1) Without `--root`, `docs` answers from the corpus carried at build time; the Rust one from the live checkout. The two agree
while the corpus is unchanged (compared); regenerate `docsdata.nz` with the docs. (2) The binary grows by about 15 MB (one `strs_push` per line).
(3) The stages `nazm-pipeline` and `nzcg` are found by `NAZM_PIPELINE`/`NAZM_NZCG`/`NAZM_LIBEXEC`, else `libexec/nazm` beside the `bin/` of the first `nazm`
on `PATH` (links followed; `util.nz` `ut_libexec`): INSTALL.txt already says to put `bin/` on `PATH`. A `nazm` run by path and not on `PATH` needs
`NAZM_LIBEXEC` until a primitive for the executable's path exists (open, slice 15-18). Still refused: `repo` and the MCP `repository_map` / `task_context`
without `--root`/`--docs` (they map a repository's catalogue and schemas, which an archive does not hold).

**Archive layout** (`scripts/host-archive.sh`, slice 18 to adopt): `bin/nazm`, `libexec/nazm/{nazm-pipeline,nzcg}`, the licence files and `docs/user/`.
Nothing else: no `library/`.

### Slice 12 — the evidence

`toolchain/commands/tests/archive.sh`: the Nazm `nazm` copied into that layout in a scratch directory with no checkout, run from a scratch work
directory (a copy of `examples/`) with an empty environment (`env -i`, `PATH` holding the archive's `bin/`), against the Rust `nazm` run the same way;
standard output, standard error, status byte for byte; macOS host, one `host-run` at a time, heap 2G.

| part | agree | differ | refused |
| --- | --- | --- | --- |
| `check`, `check --json`, `interface`, `doc` of the 61 `.nz` files of `examples/`, `run` of the 6 top-level programs among them | 250 | 0 | 0 |
| `docs --index --json`, `docs --index`, `docs --section` of four ids, no `--root` | 6 | 0 | 0 |
| `tools.sh` with `NAZM_NO_LIBRARY=1`: `args` / `bench` / `shape` (as slice 10) | 88 / 41 / 21 | 0 | 34 / 3 / 0 |

## Slice 13 — the harness remainder in Nazm (design, 2026-10-20)

R7's 6.2 and 6.3: the contained runner, `host-run`, the mutation campaign runner, `bench` and
fuzzing, written in Nazm, so that `xtask` is needed only to build and test the seed. Question 4
(accepted) lets this finish after the cut-over (slice 18), before the release gate (10.3).

### S13.1 The programs

| program | source | runs where | replaces |
| --- | --- | --- | --- |
| `nzx` | `toolchain/harness/nzx/main.nz` | the macOS host, started directly | `cargo xtask contained`, `cargo xtask host-run` |
| `nazm-mutate` (extended) | `toolchain/harness/mutate/` | `session` inside the container; `plan`, `check`, `apply`, `restore`, `recover` anywhere | `xtask mutate`, `mutate-recover` (for non-seed entries) |
| `nazm-fuzz` | `toolchain/harness/fuzz/main.nz`, `shim.c`, `targets/*.nz` | inside the container | `fuzz/run.sh`, the Rust `nazm-fuzz` |
| `nazm-bench` | `toolchain/harness/bench/main.nz` | inside the container | `xtask bench` |

`toolchain/harness/build.sh` builds the four with the checkout's `nazm` (`stage.sh`'s
`stage_checkout_nazm`: the seed before slice 18, the Nazm-built `nazm` after) into `target/nzx/`:
`nzx` with `--heap-limit 256M`, the others with `2G`. Inside the container a workload's first step
builds what it runs the same way, from `/src` into `/work/nzx/`. They share `toolchain/harness/lib/`
(`run.nz`'s bounded child, `scratch.nz`) and a new `lib/procs.nz` (S13.4's process tree).

**The runners are themselves Nazm-built processes on the host** (**question 5**, below): `nzx` is
built with a counted heap of 256 MiB and, as its first act, checks its own image exactly as
`host-run` checks a stage (`nz.heap_malloc` present, one `N0406` limit, at most 256 MiB; refusal
`runner-unbounded`, status 1), finding its image from `arg(0)` as S7.7 does. It holds no work of its
own: it reads an image, starts one child, drains it into bounded buffers and waits.

### S13.2 `nzx host-run` — the port of `xtask/src/host_run.rs`

The runbook's contract (*What may run on the host*), byte for byte with the Rust runner: the
arguments (`--deadline-secs` 1–3600, default 900; `--report FILE`; `--max-output-mib` 1–256, default
4; hidden `--margin-bytes`, only tighter, ≤ 256 MiB); the admission order and the eleven refusal
names (`not-macos`, `host-environment`, `usage`, `no-executable` — a regular executable file of at
most 512 MiB —, `no-counted-heap`, `no-heap-limit`, `ambiguous-heap-limit`, `heap-limit-too-large`,
`withdrawn`, `another-stage-running`, `contained-workload-running`) with `host-run: refused [NAME]:
WHY` and status 1; the state directory (`NAZM_HOST_RUN_DIR`, else `~/.cache/nazm-host-run`); the lock
(`os_try_lock` on `DIR/lock`, exclusive, held for the run); `docker ps -q --filter
label=nazm.owner=nazm-contained-runner` non-empty → refused; the run (`/usr/bin/time -l -o
DIR/time-PID.txt EXE ARGS`, standard input null, a new process group, both streams drained to the cap
in tasks, `os_wait_until` against the deadline, then `os_kill_group(pgid, 9)`); the report line word
for word, the Rust `Debug` spelling `exit Some(N)` included; the withdrawal conditions (peak
unreadable unless the deadline was reached; peak > limit + margin; `error[N0406]` without status 2)
with the marker, `WITHDRAWAL CONDITION` and status 70; statuses 124, 125, 126, otherwise the
program's. Its tests are `xtask/tests/host_run.rs` ported to `toolchain/harness/nzx/tests/
host_run.nz`, run against both runners (the refusals need no stage; the runs use a fixture built
with `nazm build --heap-limit 16M`).

`stage-run.sh` uses `target/nzx/nzx host-run` when it exists and `cargo xtask host-run` otherwise,
until slice 19 removes the second.

**S13.2 as built (2026-11-01), the differences from the text above, all logged in `docs/internal/decisions-log.md`:**
(1) the stage's two streams are spooled to files in the state directory and copied out in chunks (a 256 MiB
heap cannot hold two 192 MiB buffers); (2) the image is read in 1 MiB chunks with a 4096-byte carry;
(3) the runner finds its own image with `/proc/self/exe` or `ps -p PID -o comm=` (there is no `arg(0)` of
the program's name; `test.nz` does the same), the check runs before anything else, and the refusal reads
`nzx: refused [runner-unbounded]: WHY`, status 1; (4) the lock slots are the reference's two (`lock`,
`lock-2`, since 2026-10-22), not one; (5) the tests are `toolchain/harness/nzx/tests/host_run.sh` (a script
running every case of `xtask/tests/host_run.rs` against both runners, plus three new ones) and
`tests/host_run_self.nz` (the reference's unit tests and the image check, interpreted), not a Nazm test
program, which on the host would be a third Nazm-built process; (6) a stage that leaves a process holding
its pipes is ended with its group after 5 s; (7) the usage line says `nzx host-run`, and an
operating-system error is worded by Nazm's `io_error_show`.

### S13.3 `nzx contained [--platform amd64] [--profile P] [--cache bench] WORKLOAD` — the port of `contained.rs`

- **Workloads:** every one the Rust runner has — `probe`, `cache [list|clear]`, `tests`, `selfhost`,
  `bootstrap`, `selfbuild [stages=N]`, `release`, `archive`, `mutate`, `bench`, `fuzz [SECONDS]
  [TARGET…]`, `run COMMAND…` — with the same deadlines, profiles (P1, P4T4, the `p4w*` names;
  defaults `tests`, `selfhost`, `fuzz` P4T4, the rest P1), export policies (allowlists, sizes,
  destinations) and final line (`contained: NAME OUTCOME in Xs — stdout N B, stderr N B,
  oom_killed=…, survivors=N`); plus `mutate-seed` (S13.4). The table is data in
  `nzx/workloads.nz`: name, script, deadline, default profile, cache namespace, export policy.
  `tests`, `selfhost`, `bootstrap`, `mutate-seed` and `selfbuild`'s seed step run `cargo` *inside*
  the container: they build or test the seed, and the runner does not care what its script runs.
  `mutate`, `fuzz` and `bench` get new scripts that build and run S13.1's programs.
- **The `docker run` argv** is `run_argv`'s element for element: `run --rm` (or `run` with an
  export), `--name nazm-WORKLOAD-PID`, the three labels, `--memory` and `--memory-swap` equal (4096
  MiB default), `--cpus`, `--pids-limit 512`, `--storage-opt size=8G`, `--ulimit fsize=536870912`,
  `--tmpfs /scratch:rw,exec,size=512m`, `--init`, `--network none`, `--log-driver none`, the
  read-only bind of the checkout at `/src`, the optional cache volume at `/work/target`, the five
  `--env` (`NAZM_CONTAINED=1`, `NAZM_PROFILE`, `NAZM_CARGO_JOBS`, `NAZM_TEST_THREADS`,
  `CARGO_TARGET_DIR`), `--platform linux/amd64` when asked, the image, `sh -c "cd /src && …"`. A test
  asserts the never-present list (`--privileged`, `--cap-add`, `--device`, `--pid`, `--ipc`,
  `--userns`, `-v`, `--volume`, the Docker socket). `nzx contained --print-argv WORKLOAD` (hidden)
  prints the argv one element per line; the comparison diffs it with the Rust runner's for every
  workload and profile (an `xtask contained --print-argv` of the same shape is added to the seed's
  runner for this, its only change).
- **Volumes and keys:** namespaces `mutate`, `src`, `bench`; the name `nazm-verify-NS-KEY16`; the
  key BLAKE3, length-prefixed, over `nazm.verification-cache`, the cache version `1`, the image id,
  the image's `Config.Env`, BLAKE3 of `Cargo.lock` and of `rust-toolchain.toml`, and the profile —
  the Rust key exactly, so both runners share the volumes during the overlap (a test computes both
  for the same inputs). Labels, two generations per namespace, the 16 GiB emptying guard, and `cache
  list`/`clear` touching only owner-labelled volumes: as Rust.
- **Supervision:** refuse (`Unavailable`) with either containment variable set or `docker info`
  failing; reap stale containers by the exact Rust rule (the owner label, the name `nazm-W-PID` with
  the label's pid, this host — `uname -n` —, `ps -p PID` dead; nothing else, never by name alone);
  refuse a missing image with the `docker build …` hint; start; drain both streams in tasks to the 4
  MiB caps, counting the total; at the deadline `docker kill NAME` (the container, not the client);
  `docker inspect -f {{.State.OOMKilled}}`; the outcome in the Rust order (Timeout; MemoryLimit — OOM
  or 137; Passed or OutputOverflow; Failed(code)); on Passed only, the export.
- **Export:** `docker cp NAME:SRC -` read as a tar stream by `nzx/tar.nz` (ustar: name, size,
  typeflag, 512-byte blocks): the manifest first (≤ 4096 B; lines `name size`; names on the
  allowlist, none twice, sizes within the policy), then each file; a symbolic link, a directory or a
  size that disagrees with its header refused; staged under `$TMPDIR/nazm-export-NAME` and moved to
  the destination only when every file validated. Then `docker rm -f`.
- **Accounting** as Rust: wall-clock seconds in the final line (no timing is claimed from it), the
  cgroup's `memory.peak` only for `tests`, survivors counted by `docker ps -aq --filter name=nazm-`.
  Logs are printed, not stored, except the campaign journal (S13.4).
- **New, stated:** `nzx contained` holds the host-run lock (`~/.cache/nazm-host-run/lock`) for the
  container's life, refusing with `host-stage-running` when it cannot take it — so a host stage and
  a container never overlap by construction (the Rust runner relies on `host-run`'s `docker ps`
  alone), and two `nzx contained` never run at once.

**S13.3 as built (2026-11-01), the differences from the text above, all logged in `docs/internal/decisions-log.md`:**
(1) the reference's `xtask contained` gained the hidden `--print-argv` (after the options, before the
workload; the pid is fixed at 1; `docker image inspect` and, for `bench` and `archive`, `docker run --rm ...
uname -sm` are the only calls to the daemon; no directory and no volume is made): the `docker run` arguments one
element a line on standard output, and `plan: NAME deadline=… memory=… export=…` on standard error, which both
runners print and `tests/contained_argv.sh` diffs; `probe` prints the six cases' plans separated by `--`;
(2) the table is `nzx/workloads.nz` (pure: profiles, bounds, scripts, `run_argv`, the option checks), not data
read from a file, and until 13.4 to 13.6 the scripts of `mutate`, `fuzz` and `bench` are the reference's own;
(3) the host-run lock is **both** slots of `host-run`'s state directory (`lock`, `lock-2`: the reference has two
since 2026-10-22), taken for the whole life of every `nzx contained` except `--print-argv`; refusal
`nzx: refused [host-stage-running]: …`, status 1; (4) the container's two streams are spooled to files in a scratch
directory (kept to the 4 MiB cap, counted beyond it) and copied out as bytes, where the reference prints them
lossily as UTF-8; (5) the host name in the labels is `hostname`, as the reference, not `uname -n`; (6) the
tar header is parsed by `nzx/tar.nz` and the stream read by `supervise.nz`: the manifest and each artefact are
written to the staging file a chunk at a time, so no artefact is held whole; a Rust `{:?}` of a string is
`debug_quote`'s (ASCII only); (7) the tests are `tests/contained_argv.sh` (both runners, every workload), `tests/
contained_self.nz` (the pure parts, interpreted) and `tests/contained_run.nz` (the supervisor against the real
daemon, interpreted by the seed, run only with the container turn held): not a Nazm-built test program started on
the host.

### S13.4 The mutation campaign runner

- **Which entries.** One catalogue, `xtask/mutations/mutations.toml`. An entry whose `file` is under
  `crates/`, `xtask/` or `fuzz/` mutates the seed: it stays the Rust campaign's (`nzx contained
  mutate-seed`: the existing in-container `xtask mutate` session). Every other entry (`compiler/`,
  `library/`, `toolchain/`: 238 at `84ed3a61`) is the Nazm campaign's (`nzx contained mutate`).
- **Killers are mapped, not rewritten.** A killer `{package = "nazm-cli", test = T, name =
  "FILE::fn"}` maps to the Nazm test `toolchain/harness/cli/FILE.nz`, function `fn`, run as `$NAZM
  test --filter FILE::fn toolchain/harness/cli/FILE.nz` (R7 decision 1), when that file and
  function exist and `stays-rust.txt` does not list the test. Other killers have no mapping. An
  entry with no mapped killer is reported `unmapped` (a count, never a verdict) and is decided by the
  full tier alone. The schema is unchanged (`plan.rs` is the seed's and rejects unknown fields); a
  Nazm-only killer field waits for slice 19, when the Rust gate is frozen.
- **The session** (`nazm-mutate session`, inside the container; one container is one session — the
  warm-worker law): the tree copied to `/work/mut` (`.git`, `target/`, `.nazm/` excluded, fresh
  modification times); the toolchain built once from the copy — the released set (`nazm`,
  `nazm-pipeline`, `nzcg`, `nazm-mcp`) and the harness tools — with the checkout's `nazm build
  --heap-limit 2G` into `/work/mut-bin/`; each unique mapped killer run once on the pristine tree
  (the mutation baseline, keyed by the tree's digest, the killer and the parallelism, held for the
  session; a failing one refuses the session); then each selected mutant in turn, bucketed by the
  set of programs its file reaches, then first killer, then catalogue order:
  **apply** (exactly once; the v2 backup record `nazm-mutate apply` already writes);
  **build** — only the programs whose `use` closure holds the file (the `use "…"` lines followed
  transitively from each program's root; a `library/` file is in every closure), rebuilt into
  `/work/mut-bin/`; a failure is `UNUSABLE`;
  **judge** by tiers — Direct: each mapped killer; Focused: each mapped killer's whole file; Full:
  the whole Nazm suite (every `toolchain/harness/cli/*.nz` and the `toolchain/*/tests` suites), and
  only Full may say `SURVIVED`;
  **restore** and read back (digest equal, else `NOT RESTORED` and the session stops);
  **journal**. Pass 1 decides at Tier 1; deferred mutants get the Full baseline once, then pass 2 —
  the runbook's law, unchanged. At the end the tree must digest to what it began as. Before every
  killer run, `.nazm/` caches under the copy are removed, except the object store, which is keyed by
  the generator's digest and the LIR text and so cannot answer for an unmutated toolchain.
- **Deadlines and process trees** (`lib/procs.nz`, the port of `procs.rs`): every build and test in
  its own process group; at a deadline the tree walked by parent id (`ps -A -o pid=,ppid=`), stopped,
  then killed (`kill -KILL -- -PGID`); after an ordinary exit the group swept; a watchdog `sh -c
  'read _; kill -KILL -- -PGID'` in its own group, its standard input held by the session, kills the
  group if the session dies. Build 1800 s, killer 1200, focused 1500, full 2400; the session 3000 s
  with a 2400 s budget, incomplete as exit 3; output capped at 32 MiB a step.
- **Verdicts:** the runbook's eight words and rules (a timeout or runner error is never a verdict
  and never reused).
- **Journal and resume.** Identity `{schema "nazm.mutation-campaign/2", the tree's digest, the
  catalogue's BLAKE3, the harness digest (the `toolchain/harness/` tree), the toolchain digest
  (BLAKE3 of the `nazm` that built the session's programs), strategy, selected names, deadlines, the
  reset rule, parallelism, the cgroup's cpu.max}`; the key the first 16 hex characters of its
  JSON's BLAKE3. Lines as `campaign.rs`'s (`kind` `campaign` and `mutant`, the same fields; `secs`
  recorded, never compared), each fsynced and printed as `nazm-journal KEY JSON`; `nzx` appends them
  to the host's `target/mutation-campaigns-nz/KEY/journal.jsonl` — never the Rust runner's
  directory, so the two campaigns' journals cannot be confused. `--resume` reuses only an identical
  identity and only the five semantic verdicts. Lock `target/.nazm-mutation-lock.nz`
  (`os_try_lock`); a stranded backup refuses the session; `nazm-mutate recover --confirm-no-writers`
  repairs, as `mutate-recover` does.
- **`--verify-killer NAME --killer FILE::fn`** prints the pristine, mutant and restored observations
  and the catalogue's `killers = [...]` line in the Rust shape; `--plan` is `nazm-mutate plan`
  (already byte for byte with Rust's over the whole catalogue).
- **Compared** (contained, once per change to the runner): the Nazm campaign and the Rust campaign
  over the same 20 `compiler/`/`library/` entries whose killers all map (`--only`): the same verdict
  per mutant, tier for tier — the Rust killers against the Rust tests, the mapped ones against the
  ports.

**S13.4 as built (2026-11-03, part), the differences from the text above, logged in `docs/internal/decisions-log.md`:**
(1) `nazm-mutate session` and `recover` are in `mutate/main.nz`; the campaign is `mutate/{session,campaign,killers,closure}.nz` over `lib/procs.nz` (the subprocess runner: deadline, group sweep, output cap, process table); (2) a `use`-closure follows the `use` lines through `library/` as well (the first wording put every `library/` file in every closure); (3) `--rebuild-cmd` makes the session rebuild the checkout's `nazm` with Cargo after each injection, because the ported tests still carry a Cranelift leg the Nazm-built `nazm` lacks (until slice 19); without it the released programs are built from the copy; (4) `nzx contained mutate` runs the Nazm session (journals under `target/mutation-campaigns-nz/`) and `mutate-seed` is the reference's own script restricted to the seed's entries (journals under `target/mutation-campaigns/`), `mutate --plan` prints `nazm-mutate plan`; (5) run (2026-11-03): `contained_argv.sh` 63 cases agree (2365 elements); the Nazm and the Rust campaigns over the only 5 entries whose killers all map agree 5 of 5 (caught at tier 1 by the same tests; 20 were asked for, 89 of the 94 non-seed killers are whole-test names: widening the catalogue is a 13.7 follow-up); the Rust campaign must run at `--profile p4t4` or less: at `p8t8` the 4096 MiB container kills the linker (`ld` signal 9) and every mutant is UNUSABLE; `--verify-killer` on one killer VERIFIED.

### S13.5 Fuzzing — coverage-guided (SanitizerCoverage and libFuzzer, the platform's) and differential

Fuzzing stays contained only (runbook), so "the platform's `clang`" is the contained image's
(Debian trixie, clang 19). Nothing is bundled. This needs slice 5: SanitizerCoverage is an LLVM pass,
so only programs whose units are LLVM IR can be instrumented.

- **Targets** are small Nazm programs, one per Rust target, each reading the file its one argument
  names: `front` (`toolchain/harness/fuzz/targets/front.nz`: parse and check, `compiler/`); `lower`
  (check, Core IR, MIR and the MIR validator: `compiler/` and `toolchain/pipeline/`); `lir` (on to
  LIR and its validator — the Rust target's LIR interpreter has no Nazm counterpart and is not
  carried); `run` (check, Core IR, the interpreter with a 2 s budget, through S7.1's seam);
  `manifest` (`toolchain/commands/toml.nz`'s manifest reader). Built with `--heap-limit 2G`, so a
  runaway allocation is `N0406`, not an out-of-memory kill.
- **The build.** `nazm build --backend llvm --emit-units DIR` (new, **hidden**, harness-only; an
  intended difference like the Linux triples): every program and runtime unit's LLVM IR text as
  `NN-NAME.ll`, `link.txt` as `--objects` writes it, and `units.txt` naming the program's units.
  `nazm-fuzz build TARGET` compiles the program's units with `clang -O1 -c
  -fsanitize-coverage=inline-8bit-counters,pc-table`, the runtime's without; renames the runtime
  entry object's `main` to `nz_program_main` (the image's `llvm-objcopy --redefine-sym`); and links
  them with `shim.c` and `-fsanitize=fuzzer` (libFuzzer's `main`).
- **The shim** (`toolchain/harness/fuzz/shim.c`, about 150 lines, the harness's, never shipped, as
  `fuzz/cov.c` is today — **question 6**): `LLVMFuzzerTestOneInput(data, size)` writes the input to
  a `memfd`, then **forks**. The child points standard input and output at `/dev/null` and its
  errors at a second `memfd`, registers an `atexit` handler that copies the counters
  (`__start___sancov_cntrs` … `__stop___sancov_cntrs`) into a `MAP_SHARED` region the parent mapped
  before forking, and calls `nz_program_main(2, {TARGET, "/proc/self/fd/N"})`. The parent waits
  under a deadline (2 s for `run`, 10 s otherwise; past it the child is killed and the input written
  to `OUT/hangs/` — a hang, not a crash, as the Rust fuzzer keeps them), copies the shared counters
  into its own, and classifies: status 0 or 1 (and for `run`, status 2 when the failure is the
  interpreted program's) — an ordinary input; `N0406` in the errors — counted as `oom`, the input
  kept under `OUT/oom/`; a signal, status 70, or a status-2 failure whose location is a source file of
  the target program itself (a defect of the toolchain) — `abort()`, so libFuzzer records a crash.
  A fork per input keeps every run a fresh program: no state, heap or exit path of the toolchain
  has to be made re-entrant.
- **The run** (`nazm-fuzz run SECONDS [TARGET…]`, from `nzx contained fuzz`): per target, libFuzzer
  with `-max_total_time=SECONDS -seed=24301 -max_len=65536 -rss_limit_mb=3072 -timeout=30
  -dict=toolchain/harness/fuzz/nazm.dict` (the language's tokens: the Rust mutator's list)
  `-artifact_prefix=OUT/T/crashes/`, over the corpora the Rust run uses (`fuzz/corpus/T`, read-only,
  as seeds; `examples/`, `library/`, `bench/programs/`, `crates/nazm-cli/tests/fuzz-corpus`;
  `examples/` only for `manifest`), then `-merge=1` into `OUT/T/min/`. The report: one line per
  target in `fuzz/src/main.rs`'s `nazm.fuzz/1` shape (`target`, `seconds`, `seed`, `execs`,
  `guards` — the counters' length —, `covered`, `seeded`, `kept`, `hangs`, `crashes`, from
  libFuzzer's final statistics and the shim's counts) and each crash's input; `fuzz-min.tar` and
  `report.txt` exported as the Rust workload does; exit 1 on any crash. The minimised corpora become
  `toolchain/harness/fuzz/corpus/T/` only by a person's commit.
- **Differential** (`nazm-fuzz diff COUNT SEED`): R7's generator (`toolchain/harness/cli/
  fuzz_diff.nz`'s xorshift and draws) moved to `toolchain/harness/lib/gen.nz` and shared; each
  generated program run by `nazm run --interpret`, `nazm build` at `--opt-level 0` and `2`, and
  `--backend nazm` — four legs (the Rust test's Cranelift and LIR-interpreter legs go with the seed)
  — standard output, errors and status compared; a disagreement written as `OUT/diff/N.nz` with the
  four outcomes, exit 1. `nzx contained fuzz` runs it after the coverage targets, over `SECONDS × 2`
  programs.
- **First, a probe** (the fuzz part's first task): in the image, `clang -fsanitize=fuzzer` links a C
  file, and `clang -c -fsanitize-coverage=inline-8bit-counters,pc-table` of a `.ll` emits
  `__sancov_cntrs`. If libFuzzer's archive is missing, `docker/contained.Dockerfile` adds Debian's
  `libclang-rt-19-dev` (the platform's package) — a harness change, so the lifecycle suite
  `gate-plan` names for `docker/` runs.

**S13.5 as built (2026-11-03), the differences from the text above, logged in `docs/internal/decisions-log.md`:**
(1) no new `--emit-units` flag: the seed's `build --backend llvm --no-cache --emit-ir --objects DIR` already writes every unit's `.ll` (`p.NAME.ll`), its object and `link.txt`, so the seed is untouched; (2) the targets are built from a copy of `compiler/` and `toolchain/` beside an empty `nazm.root` (a module outside the entry's directory does not see the impls its importer sees: `N0364` on `Hash`), and are written in the toolchain's style (`targets/{common,front,lower,lir,run,manifest}.nz`; `common.nz` is `ip_check_source` without its `exit_with(6)`); (3) `lir` stops at LIR text and its validator (the Rust target's LIR interpreter has no Nazm counterpart), `run` is `interp_exec` with 20 000 iterations and depth 64; status 0, 1, 2 are ordinary, 70 and signals are defects; (4) the shim publishes the counters through a `MAP_SHARED` region and interposes `exit` in the forked child, because libFuzzer's `atexit` handler ends the process with 77 whenever the target calls `exit`, and a Nazm program ends with `exit`; (5) the report is the Rust fuzzer's `nazm.fuzz/1` keys in its order with `oom` added; (6) `diff` has three legs in the container (run, LLVM `-O0`, `-O2`): Nazm's own code generator is macOS-only (`--with-nazm-backend` exists, never run), and Cranelift and the LIR interpreter went with the seed; (7) `fuzz` is the Nazm fuzzer (cache namespace `src`), `fuzz-seed` the reference's script; (8) `docker/contained.Dockerfile` gains `libclang-rt-19-dev` (libFuzzer's archive); the shared image tag was not rebuilt, so the live runs used a thin derived image.

### S13.6 `bench`

`nazm-bench` ports `xtask/src/bench.rs`: the refusal before anything is read unless contained
(`NAZM_CONTAINED=1` and a numeric `memory.max`); `bench/programs/*.nz` checked against their
`.expected` first; the stages (check, build `-O0`, build `-O2`, `run --interpret`, the native `-O2`
executable) and the self-compile, against the `nazm` the workload names (the Nazm-built one after
slice 18); the references where present (`bench/reference/`) and recorded absent otherwise; min,
median, p90, max and MAD over `--runs N` (5), native sizes, peak resident memory once per program
(`os_child_rusage`); `record.json` in `nazm.bench/2`, field for field; `--save` to `baseline.json`
or `baseline-SLUG.json`; `--check` on the same host only, a regression past both 25 % and 5 ms.
Time is read with the language's monotonic clock at the finest unit it offers; the slice adds
nothing to the language for it. **Verified without timing** (the agent rule; the quiet window
measures): a record's schema validated, the expected-output check, and `--check`'s verdicts over
fixed pairs of records equal to the Rust function's on the same pairs.

**S13.6 as built (2026-11-03), the differences from the text above, logged in `docs/internal/decisions-log.md`:**
(1) `nazm-bench` is `toolchain/harness/bench/{main,driver,stats,check,record,pairs,spawn}.nz`, built by `build.sh` (heap limit 2G) and run by `nzx contained bench`; `bench-seed` is the reference's own script (`xtask bench`), compared by `contained_argv.sh` as `fuzz-seed` is; (2) every figure is whole nanoseconds from the monotonic clock, printed to the microsecond, so `--check`'s ratio tests are exact integer tests (`4*now > 5*was`), a baseline's median is read as decimal digits, and a tie in the one-decimal table rounds half up where Rust rounds an exact binary tie to even; (3) the clock is a value: `--fake-clock` (hidden, with `--only NAME`) makes each reading one millisecond after the last, writes `record-fake-clock.json` and refuses `--save`/`--check`, so the whole path runs and is validated with nothing measured; (4) `nazm-bench validate FILE...`, `judge BASELINE RECORD` and `pairs FILE` are pure, run anywhere and need no ceiling; measuring and `verify` refuse before reading anything unless `NAZM_CONTAINED=1` and `memory.max` is a number; (5) `--check`'s judgement is held to the Rust function: `xtask/src/bench.rs`'s `compare` was split so its pure part, `judge`, returns the lines it prints, a Rust test writes (with `NAZM_BLESS_BENCH_FIXTURES=1`) or checks `toolchain/harness/bench/fixtures/pairs.verdict` over the 22 cases of `pairs.txt`, and `bench_self.nz` requires the port to produce the same text; (6) the peak is `process_peak_memory` (`getrusage` of the waited child), recorded `null` under the interpreter, and `peak_memory_source` says so; `cpus` is `nproc` capped by `cpu.max`'s quota (Rust's `available_parallelism`); (7) a JSON string escapes every control character (the reference writes a tab raw, an invalid record); (8) `bench/programs/floor.expected` was `0`, the old result report, and the reference, which removes the report variable, could not pass its own check: it is now empty.

### S13.7 What `xtask` keeps

After slice 13, `xtask` is the seed's: `check`'s eight Rust-architecture gates (one resolver, Core IR
boundary, span identity, sema purity, cache soundness, native identity, object cache, runtime
parity — the other 16 are `nazm-check`'s), `workspace-tests`, `notices`, `evidence`, `gate-plan`,
`guide`, `check-mutations`, the in-container `mutate` session and `mutate-recover` for the seed's
entries, and the `lint` alias. `contained` and `host-run` stay in `xtask`, unchanged but for
`--print-argv`, until slice 19, so the runbook's commands keep working during the overlap; slice 19
removes them and slice 20 names `nzx` in the runbook (the drafts of those runbook changes are this
slice's last task).

**S13.7 as built (2026-11-03):** the drafts are one document, `openspec/changes/r8-cut-over/runbook-draft-slices-19-20.md`: Part A (slice 19: command names, the host and contained sections, `mutate`/`fuzz`/`bench` as the Nazm tools with `*-seed` removed, Cargo in the image at `--profile p4t4` or less, what `xtask` keeps), Part B (slice 20: the runners as Nazm programs, question 5's accepted answer and question 6's, the stated shortfalls). Nothing is applied to `docs/internal/runbook.md`, which still names `cargo xtask contained`/`host-run`. The 13.4 follow-up (widen the catalogue's killer names, 89 of 94 whole-test) is task 13.8, not done.

### S13.8 Order inside the slice

1. `nzx host-run` (the smallest; every later host step uses it) and its ported tests.
2. `nzx contained`: argv, keys, supervision, export, reaping; compared by `--print-argv` and the key;
   then `nzx contained probe` passes (0 mismatches, 0 survivors) and `nzx contained selfbuild`
   passes, which exercises a long workload end to end.
3. The campaign runner (`nazm-mutate session`), compared as S13.4 says.
4. The fuzz probe, the targets, `--emit-units`, the shim, the run; then the differential mode.
5. `bench` (last: it is verified without measuring).
6. The runbook drafts for slices 19 and 20.

## Slice 16 — the fixpoint on macOS (design, 2026-10-20)

Question 2, accepted: a **serial host self-build** — every step one `host-run` (2 GiB, one at a
time, the withdrawal conditions as now), the stage loop outside the runner; aarch64 natively, then
x86_64 under Rosetta. Depends on slice 5 (the default backend), slice 15 (the chain on Linux) and,
for the release configuration, slice 18's build flags.

### S16.1 The stage loop: `toolchain/selfbuild/host-selfbuild.sh ARCH OUT`

A new script beside `selfbuild.sh` (which stays the contained Linux one; the two share only the
program list, moved to `toolchain/selfbuild/programs.txt`). It sources `stage.sh` in host mode and
refuses unless: `uname -s` is Darwin; neither containment variable is set; no container carries the
runner's label; there is no withdrawal marker; `ARCH` is `aarch64` or `x86_64`; and for `x86_64`
Rosetta answers (`arch -x86_64 /usr/bin/true`, else `no-rosetta`). **It runs no Nazm-built program
itself:** every such step is one `host-run` (`stage-run.sh`, its report appended to
`OUT/peaks.txt`), strictly one after another, with a deadline of 1800 s for a build and 900 s
otherwise. A refusal, or status 70, from any step stops the loop: the run has **failed**, never
skipped, and any withdrawal marker is left for a person.

| stage | built by | builds, into `OUT/stageS/` |
| --- | --- | --- |
| 0 | the seed, the Rust `nazm build` (not a Nazm program: run directly) | `nazm`, `pl`, `cg` for the target |
| 1, 2, 3 | `OUT/stage(S−1)/nazm build`, one `host-run` per program | the nine programs of `programs.txt` |

Every build is `NAZM_LIBRARY=$root/library NAZM_PIPELINE=$B/pl NAZM_NZCG=$B/cg $B/nazm build
--no-cache --heap-limit 2G --target T SRC -o OUT/stageS/NAME`, in the **release configuration**
slice 18 builds the released binaries with (the default LLVM backend and `--release`: canaries, PIE,
strip, the ad hoc signature): the fixpoint is of what ships. `SELFBUILD_BACKEND=nazm` runs the same
loop with `--backend nazm` (the Linux self-build's configuration) as a second, optional run. That is
27 builds per architecture, each a driver and one stage at a time (S4.2), the largest 1.5 GB on
Linux.

### S16.2 What is compared, byte for byte

1. **The fixpoint:** stage 1 against 2 and 2 against 3, every executable whole (`cmp`), signature and
   load commands included. Nothing is normalised before comparing: a difference is a failure. On a
   difference the script localises it for the report only — `otool -l` of both, `codesign -d
   -vvv`, `dwarfdump --uuid`, and `cmp` again of copies with the signature removed (`codesign
   --remove-signature`) — and the run still fails.
2. **Core IR against the seed:** the last stage's `fe --coredoc-sources` (one `host-run` each)
   against the seed's `nazm core-ir --with-sources`, nine documents.
3. **Behaviour against the seed:** the 66 corpus programs built by the last stage's `nazm build` and
   by the seed's, **both with `--heap-limit 256M`** (on the host every Nazm-built program needs a
   counted heap to be run); each executable run through `host-run` (deadline 60 s); output, errors
   and status equal. A program that never allocates links no counted heap and `host-run` refuses
   it: it is counted as `not run on the host (no counted heap)`, by name, never as agreeing — the
   contained Linux self-build is its evidence.
4. **The interpreter** (`interp`, one `host-run` each) against the seed's `run --interpret` (the Rust
   `nazm`, run directly) over the same corpus, with slice 1's `N0403` rule; **`nazm-check`** once.
5. **The bound on macOS:** the last stage's `fe` rebuilt with `--heap-limit 256M` and run on
   `toolchain/commands/nazm.nz`: `N0406` and status 2, its peak recorded — the first measurement of
   the counted heap under the macOS allocator, which the R6 caveat asked for.
6. **Memory:** `peaks.txt`, `host-run`'s lines (bytes on macOS, not `selfbuild.sh`'s KiB), summed
   per program and stage in MiB. No time is taken or reported.

### S16.3 Mach-O determinism

What could make two stages differ although their inputs agree, and what holds each still:

- **`LC_UUID`.** ld64 derives it from the output's content; with `ZERO_AR_DATE=1` (both drivers set
  it) no time enters it (N46; `bootstrap.md` records the runnable binaries identical). Kept: the
  link's environment is `PASSED` plus `ZERO_AR_DATE=1`. No `-no_uuid`: a binary without `LC_UUID`
  does not load, so it cannot be what ships.
- **The ad hoc signature.** The linker's on arm64, and `codesign --sign -` under `--release`: a code
  directory of page hashes and the identifier — the file's basename — with no time (an ad hoc
  signature carries no CMS blob and no timestamp). Kept: the same basename in every stage directory
  (`OUT/stageS/NAME`), and the link done in the work directory under that basename (S4.4).
- **Timestamps.** Neither the generator's objects (`macho.nz`: none) nor ld64's executables carry
  one; archives would (`ZERO_AR_DATE`), and none is made.
- **Paths.** The driver's work directory holds the process id. A debug map (`N_OSO`) would carry it;
  the release configuration builds without `--debug`, so the objects carry no DWARF and the
  executable no debug map. A `--debug` fixpoint is not attempted. A ThinLTO cache, if slice 5
  carries `-Wl,-cache_path_lto`, is off under `--no-cache`.
- **Linker and SDK.** `LC_BUILD_VERSION`'s `minos` and `sdk` follow `SDKROOT` and
  `MACOSX_DEPLOYMENT_TARGET` (measured: the SDK moved `minos`), and ld64 may record its own version.
  The script pins both once (`SDKROOT=$(xcrun --show-sdk-path)`; `MACOSX_DEPLOYMENT_TARGET` the value
  slice 18's release path pins, until then `11.0`, the generator's own `minos`) for every step, and
  writes `OUT/environment.txt`: `sw_vers`, `xcrun --show-sdk-version`, `clang --version`, `ld -v`,
  `uname -m`, the Rosetta answer. **The fixpoint claims one machine and one toolchain**; nothing is
  claimed across hosts, as `release-candidate.sh`'s provenance already says.

### S16.4 x86_64 under Rosetta

- **What runs as x86_64.** Stage 0: the (arm64) seed builds `nazm`, `pl`, `cg` with `--target
  x86_64-apple-darwin`. Stages 1–3: those x86_64 executables run under Rosetta — `host-run` (arm64)
  starts `/usr/bin/time`, which executes the x86_64 image, which the kernel hands to Rosetta — and
  each builds the next stage with `--target x86_64-apple-darwin` named explicitly (S16.1's command
  line), so the triple never depends on which architecture a child process runs as.
- **The `xcrun` hazard** (`scripts/clean-install-test.sh`): a translated process that starts the
  `/usr/bin/clang` shim makes it an x86_64 process, and the Command Line Tools' `libxcrun` on Apple
  silicon is arm64 only. The script puts the real compiler first —
  `PATH=$(dirname "$(xcrun --find clang)"):/usr/bin:/bin` — and exports `SDKROOT` before any step,
  and probes once, from an x86_64 process, that `clang -target x86_64-apple-darwin
  -print-target-triple` answers (`arch -x86_64 sh -c …`), else refuses with `rosetta-clang`.
- **Memory under Rosetta.** `/usr/bin/time -l` reports the translated process's resident set, which
  includes Rosetta's own; the withdrawal margin (256 MiB over the limit) is unchanged. A run that
  crosses it is a withdrawal to investigate, never a reason to raise the margin.
- **Order.** aarch64 first; x86_64 only after it has passed; never both at once (the host-run lock
  makes that so). The two fixpoints are separate claims; aarch64 and x86_64 executables are never
  compared with each other.

### S16.5 The runbook amendment (draft; applied when slice 16 lands, not before)

> ### The macOS self-build: serial host steps — R8 slice 16 (decided 2026-10-20)
>
> *Decided by the copyright holder on 2026-10-20 (`openspec/changes/r8-cut-over/`, question 2), as an
> extension of the rule above.*
>
> The self-build on macOS (`toolchain/selfbuild/host-selfbuild.sh aarch64|x86_64 OUT`) runs on the
> host as a **series of single steps**: every program written in Nazm that it builds or runs is
> started by one `host-run`, under the conditions of *What may run on the host*, one after another.
> The script itself is a shell loop: it starts no Nazm-built program except through `host-run`, runs
> nothing in parallel, and stops at the first refusal or withdrawal. A step is a `nazm build` (the
> waiting driver and one checked stage at a time, as accepted for slice 4), a front end, an
> interpreter, `nazm-check`, or a corpus program built with `--heap-limit`. A program that links no
> counted heap is not run on the host; the contained self-build is its evidence.
>
> x86_64 runs under Rosetta, only after aarch64 has passed and never beside it; its peaks are read as
> `host-run` reads every peak, with the same 256 MiB margin.
>
> The withdrawal conditions are unchanged. A withdrawal during the self-build stops it, leaves the
> marker, and puts the macOS self-build back to *not run* until a person has investigated; the Linux
> self-build stays `cargo xtask contained selfbuild`.
>
> **Still contained only:** the Linux self-build, and everything listed above. The macOS self-build is
> not a workload of the contained runner and never runs beside one.

## Slice 16 — S16.1/S16.2 as built (2026-11-04)

`toolchain/selfbuild/host-selfbuild.sh ARCH OUT` and `toolchain/selfbuild/programs.txt` (`ROLE NAME SOURCE`, read by both scripts) exist; nothing has run for real. Choices made while writing it, within the design:

- **Stage 0 is always the seed's LLVM backend** with `--release`, even under `SELFBUILD_BACKEND=nazm` (which applies to stages 1–3 and the corpus builds): the seed is not asked to run `--backend nazm`.
- **Labels in `peaks.txt`.** `host-run`'s report line names no program, so the script writes a `# LABEL` line before every step; the summary sums peaks per `stageS program`.
- **A refusal or status 70 from `host-run`** kills the whole script (a signal to itself, so it works from inside the loop's subshells); the one refusal that is not fatal is `no-counted-heap` on a corpus program, which is counted by name.
- **Core IR.** The front end is given the seed machine's own `macos aarch64` (the Rust `core-ir` has no `--target`), also for the x86_64 run.
- **Refusals added** beyond S16.1's list: `backend`, `out-exists` (OUT must be new or empty; the script never deletes), `no-sdk`.
- `SELFBUILD_DRY_RUN=1` prints every step as `would host-run` and runs nothing; it is how the script was verified.
- This Mac's `xcrun --show-sdk-version` fails (the Command Line Tools SDK symlink is not a lookup target); `environment.txt` records that and the SDK's `SDKSettings.json` version (27.2) instead.

## Open questions — slices 7, 13 and 16 (for the copyright holder)

Direction-level only; every other choice in the three designs above is made on the recommendation of
2026-10-20 (detail-level choices are delegated).

**Questions 5 and 6 were settled by the copyright holder on 2026-10-20: both recommendations accepted.**
Each Nazm runner is built with a counted heap of at most 256 MiB, checks its own image at start and holds
the host-run lock for its whole life (slice 4's acceptance extended one level); the harness-only C shim
for in-process libFuzzer is accepted, never shipped, as `fuzz/cov.c` is today.

5. **The Nazm runners on the host (slice 13).** `nzx host-run` and `nzx contained` are themselves
   programs written in Nazm. While `nzx host-run` waits on a stage, two Nazm-built processes exist;
   on a `nazm build`, three (the runner, the waiting driver, the stage); and `nzx contained` waits on
   the Docker client for up to an hour. No runner can be admitted by another. **Recommended:** accept
   them as slice 4's waiting-driver reading extended one level — each runner built with a counted
   heap of at most 256 MiB, checking its own image at start (refused otherwise), holding the
   host-run lock for its whole run, holding no work but bounded drains — and record it in the
   runbook with S13.7's change. Their own peak is not measured from outside (nothing else on the
   host is there to do it); the counted heap is their bound. **The alternative** keeps `host-run` and
   the contained launcher in Rust (`xtask`) after the cut-over, frozen with the seed: the harness is
   then in Nazm except its two outermost runners.
6. **One C file in the harness (slice 13).** In-process libFuzzer needs `LLVMFuzzerTestOneInput`, a C
   function of a pointer and a length; Nazm exports only effect-free functions of numbers (`pub
   extern "C"`), so a harness-only `shim.c` (about 150 lines, compiled by the platform's `clang`,
   never shipped — as `fuzz/cov.c` is today) forks and runs the target per input. **Recommended:**
   accept it as within `rewrite-in-nazm` decision 1's "harness in Nazm", as the runtime's units are
   LLVM IR text compiled by the platform's `clang`. **The alternative** is a language extension (an
   exported function taking `Bytes`): a constitution change made for a test tool.

## Slice 14 — S14 as built (2026-11-04)

**What was built.** `toolchain/harness/tests/contract.sh`, run as `cargo xtask contained --profile p4t4 run 'bash toolchain/harness/tests/contract.sh [FILE ...]'`. The seed builds the Nazm `nazm` and its `nazm-pipeline` (heap limit 2G); the 175 ported CLI test files (`toolchain/harness/cli/*.nz`, 1471 `@test`s, the Rust suite's black-box tests) are then run by the seed's `nazm test` with `NAZM` = the Nazm-built `nazm`. A test that fails is run again with `NAZM` = the seed: `PORT-FAIL` (seed passes, port fails), `both-fail`, `unrun`. The Rust CLI tests have no `NAZM_BIN` hook (the ported `.nz` suite reads `NAZM`; r7-harness decision 3), so the ported suite is the contract. Because the Nazm `nazm` does not carry Cranelift (`rewrite-in-nazm` decision 3), the harness library's cross-backend legs (`agree`, `differential`, `native`, `platform`, `tiers`) leave Cranelift out when `NAZM_HARNESS_NO_CRANELIFT=1` (default unchanged: the seed's runs are untouched). The contained run limit is 3600 s, so the suite ran in 5 chunks of at most 36 files (1100 to 2200 s each).

**Result (Linux aarch64 container, `p4t4`, no `nzcg` built, so `nazm build`'s default path that runs `nzcg` could not work).** 1471 tests: 896 pass on the Nazm `nazm`; 536 `PORT-FAIL`; 32 fail on the seed too (not the port's fault); 7 not run (`user_tests`, 7 of 14 reported). Chunk counts (pass/PORT-FAIL/both/unrun): aa 265/78/2/0, ab 117/114/2/0, ac 233/149/11/0, ad 130/100/17/0, ae 151/95/0/7. Chunks ac to ae ran with the Cranelift switch from the start; aa and ab were rerun with it after a first pass without it (their first results are discarded).

**Classification of the 536 `PORT-FAIL` by the first line of the message** (a count of tests, by what the test printed): documented refusals of the Nazm `nazm` (exit 6 "not carried"): `--cache-report` with the check cache 44; `nazm.root` loader marker 90; `lir --run` 38; targets other than the three cut-over triples 36 plus 4 Linux/wasm/runtime-target variants; MIR/Core IR the pipeline does not parse 10 (+1); manifests, packages, `heap-limit`, `@cfg` profile, features 9; `contract --evm/--wasm` 3; the tests' own `test` runner 4. Tests that name Cranelift outright (not through the library legs) 159. Not refusals, so defects or gaps to fix: JSON documents with "text after the value" (`--json` output of `doc`, `interface`, `lir`, `mir`, `explain`, `reexports`, a Nazm output that is not one line or has a trailing line) 43; the `authority:` line appearing where the seed prints nothing (build run as a program) 9; `N0407 this file could not be read at build.nz:1516:16` 5; `cli::a_missing_file_exits_three` (the Nazm `nazm` exits 1 with a rendered diagnostic, the seed 3); `runtime.o`/`m0.o` "not an object file nazm can index here" (Linux ELF; the archiver reads Mach-O/COFF only) 8; `nzcg` not installed 6; and about 40 more that the first line does not name (lsp end-to-end, patch/rename `not_in_compilation`, registry, schemas, summary, user_tests). These counts are from the first message line only and were not each reproduced on the host; an exact per-test table is in the run logs, not committed.

**What this means.** `rewrite-in-nazm` 3.1, 3.2 and 3.4 are NOT closed and 14.1 stays open. About 90 of the failures are ELF/Linux limits that the cut-over's macOS and Windows scope already excludes (the contained Linux run cannot show them; a macOS host run through `nzx host-run` per test is what the Nazm-built `nazm` is designed for, and was not done here: the suite spawns the `nazm` directly and the host rule allows two Nazm-built processes at once). The remaining defects are the work of a follow-up slice. Not run: the suite on macOS or on the Dell; `nzcg` in `libexec/` (add to `contract.sh`); the 32 both-fail tests were not investigated.

**14.1 follow-up (2026-11-04), defects found and fixed.** Two root causes, three commits-worth of symptoms. (1) `main` of `nazm` and of `nazm-pipeline` returned an `Int`, and the runtime prints `main`'s result when `NAZM_RESULT_REPORT` is set, which the test driver sets and the children inherit: `check` printed `ok` then `0`, and the pipeline's MIR/interface/LIR JSON documents ended in a stray `0` (the seed's CLI never prints it). Both now end through `exit_with` (commit 608cd616). This is the "text after the value" cause of the ~43 `--json` failures, and the `check_does_not_evaluate` failure. (2) `run --interpret` and `build` loaded the program with `fx_check_over`, the language server's partial load, so an unreadable file also drew `N0204` and exit 1; they now use `fx_check_over_whole` (the loader's diagnostic alone, exit 3; commit 22bc4eb9). Re-run contained (`p4t4`): `cli` 14/14; `authority` 9/12, `closures` 18/20, `const_tables` 3/5, `mir` 10/10, `documentation` 6/6, `docs` 8/8, `reexports` 5/8, `schemas` 18/25, `core_ir` 3/8, `lir` 4/8. The `authority:` line was a misclassification: the four named `authority` tests fail on explicit Cranelift builds (three; refusals) and on the MIR trailing text (one; fixed), and the build's `authority:` line goes to stderr as the seed's. Every remaining failure in these 11 files that I could read is a documented refusal (Cranelift, `lir --run`, `--cache-report`, `nazm.root` marker, non-cut-over `lir --target`, the tests' own `test` runner, `repo --map` of the built-from repository) or the Linux ELF archiver limit (`runtime.o`). One was not explained: a `patch` answering `not_in_compilation` (a `reexports` test). NOT re-run: the other chunk files (the ~536 total was not recounted), so the N0407 `build.nz:1516` failures, `nzcg`, and the roughly 40 unclassified failures (lsp, registry, summary, user_tests) are unconfirmed; the `fx_check_over_whole` change in `build` may affect N0407.

**14.2.** All 64 entries of `stays-rust.txt` stay the seed's own tests: 43 `stage R2-R3 replace` (the Rust compiler's MIR/interface stages, which the seed keeps; the Nazm compiler has its own `*_self` tests), 10 `library entry`, 6 `LLVM text not written`, 5 `table not printed` (each reaches a Rust API the Nazm `nazm` does not offer). The seed is frozen with its tests at slice 19. A CLI route may exist for a few (`cross::inspect_names_every_target…`, `repository::the_map…`, `summary::the_check_summary…`); none was tried: stated shortfall.

### S14.1 triage, 2026-11-05: the accepted-differences table

**Method.** The 83 non-pattern `PORT-FAIL`s of the 2026-11-04 notes were re-run contained (`contract.sh`, `p4t4`, aarch64 Linux, on `origin/main` 22f5aa39: 55 files, 188 tests failing on the port, the rest of the 457 being the documented patterns), each failing test read against its output. Between the notes and this run `2265d177` and `bcdc8d17` had already fixed: `nazm patch` not_in_compilation (workspace_edit 4 of 4, reexports rename), `summary` 2, `source_root`, `lsp` InvalidParams, the realtime 128-bit bound, `build` of a non-`Int` `main` (N0101). Nothing below was timed.

**Fixed in this triage** (each re-run contained and passing, except where stated; the tests are named):

| defect | fix |
| --- | --- |
| `@derive(json)` accepted two members of one object with the same key (`rename` equal to another field, a field equal to the enum's `tag`) and two variants spelling one key (`rename_all` collisions) | `compiler/configure.nz`: the three `N0619` checks of `check/attributes.rs` (`names two members of one object`, `two variants of ... are both named`), `compiler/derive.nz` exports `dv_codec_pair`, `dv_val`, `dv_variant_key`. `derive_json::every_misuse_of_codec_is_refused_alone` |
| `g::area`, an exported function named as a value through an import alias, was `N0200` | `compiler/sema.nz` `check_var_named` looks the alias up as a call does (`qualified_callee`) and gives the function value (N50, L8). `usability::a_qualified_name_that_names_nothing_is_refused_by_what_is_missing` |
| `nazm contract` skipped the web3 profile when `NAZM_LIBRARY` was unset (so `N0395` hid `N0510`) | `toolchain/commands/contract.nz` `ct_enforce` no longer returns on an empty library (the embedded one is used, as `check` does). `contract::the_web3_profile_refuses_nondeterminism_and_outside_authority` |
| a missing `clang` did not say what still works, nor where to get it | `build.nz` prints the seed's second line (`advice` of `doctor.nz`, now `pub`). `build::a_missing_clang_...` |
| a comma in a shared library's name was refused only after the program parsed | `build.nz` refuses it right after the clobber check, as `preflight.rs` does. `build::a_shared_library_name_with_a_comma_is_refused` |
| a C symbol exported twice, or declared two ways, reached `clang` (`bug in nazm build`) | `nazm-pipeline` `build` mode runs `foreign_conflicts` as `lir` does; `build.nz` reports it as `N0383` (JSON and text, status 1). `ffi_v2::an_export_symbol_is_defined_once_in_a_program`, `ffi::two_modules_that_disagree_about_a_symbol_are_refused_before_linking` |
| generic instances nested past `MAX_INSTANCE_NESTING` (64) were generated | `program.nz` `keys_nest_past`: refused as `N0358`. `generics::an_instance_nested_past_the_stated_bound_is_refused_rather_than_generated` |
| a hosted build of a program reaching a device register (`mmio_*`, `watchdog_feed`) succeeded | `build.nz` `bd_machine_only` scans the Core IR for the built-in and refuses `N0392` (no source position: the seed's carries one). `freestanding::a_device_register_is_refused_where_there_is_none`, the hosted half of `boards`/`sections` |

**Accepted differences** (each with its reason; a test that fails only for the reason in its row is not a defect of the port). Counts are the tests of the 188 that fail on the port for that reason after the fixes above (a test failing for two reasons is counted under the first):

| id | difference | n | reason |
| --- | --- | --- | --- |
| A1 | `--backend cranelift` named by the test (`usability` 9, `ffi` 7, `contracts` 5, `ffi_v3` 5, `statics` 4, `ffi_v2` 3, `failure_convention` 3, `derive_json` 2, and 9 more in 6 files) | 47 | Cranelift is not ported (`rewrite-in-nazm` decision 3); the test's other legs pass. |
| A2 | `--cache-report` and the check cache (`incremental` 42, `prelude` 5, `resolved_units` 5 that read `reused`, `lsp`, `reexports`, `cost_and_flow`, `native_units`, `packages` 1 each) | 58 | The Nazm `nazm` has no check cache: it checks every time and refuses `--cache-report` (exit 6). A property of the cut-over scope, not a difference in any result. |
| A3 | a target outside the three cut-over triples: the boards, wasm32, the Linux triples for `lir`/`build`, `runtime build` (`freestanding` 4, `lir` 3, `realtime` 2, `ffi_v3` 2, `boards` 2, `failure_convention`, `runtime_artifact`, `schemas` 1 each) | 18 | Documented refusal (exit 6): Linux, WebAssembly, WASI, Android, iOS and the boards return with their tracks before 1.0. |
| A4 | `lir --run`, the tests' own `test` driver (`NAZM_TEST_DRIVER`), `contract --wasm`, `profile`, `--profile` where a module asks `@cfg`, a non-UTF-8 root, `--cache-report` through `heap_limit` | 12 | Documented refusals of the Nazm `nazm` (R8 S13.5, slice 7). |
| A5 | manifests: `[registry]`, a package that does not resolve, a dependency's features, `heap-limit` in a manifest, a value the front end does not read (`registry` 5, `features` 3, `profiles_v2` 2, `boards`, `ecosystem`, `heap_limit`, `packages` 1 each) | 14 | Documented refusals; the package resolver is what the cut-over left out first. |
| A6 | `repo` without `--root` (`repository` 1, `schemas` 1) | 2 | The Nazm `nazm` is not built from a repository, so "the repository this binary was built from" does not exist; `--root` names one. |
| A7 | `--timings` phases `load front_end pipeline codegen native_compile link` where the seed has `mir` and `lir` (`debugging::timings_account_for_every_phase`) | 1 | MIR and LIR are one process, the pipeline; the time cannot be split. |
| A8 | `run_compiled::a_program_only_a_native_build_refuses_...`: the help says "compiles, with Cranelift, and falls back to nothing" | 1 | The Nazm `nazm` has no Cranelift; its help names the LLVM backend. |
| A9 | `nazm_backend` with `--target aarch64-unknown-linux-gnu` | 1 | Inside the contained runner the two Linux triples are carried by `--backend nazm` for the self-build (the one stated difference from the Rust build, `build.nz`); on macOS the refusal is the seed's. **Run on the macOS host 2026-12-10 (`nazm_backend::a_missing_generator_or_a_target_it_does_not_carry_is_refused_before_compiling`, the seed passes, the Nazm-built `nazm` does not): NOT as this row states.** With `NAZM_NZCG` naming a missing file, the seed refuses the Linux target first (exit 5, "`--backend nazm` builds for aarch64-apple-darwin"); the Nazm-built `nazm` reports the missing generator first (exit 4, "`NAZM_NZCG` names ..., which is not a file"). The first leg (the missing generator on the default target, exit 4) passes on both. An order of two refusals in `build.nz`, not looked into further. |
| A10 | `N0358`/`N0357` instances the seed builds and the pipeline refuses with exit 6; a program whose Core IR the front end does not carry (`generics`, `native_units`, `statics`, 1 each) | 3 | Stated as "not carried: a program the pipeline does not lower". |
| A11 | `fuzz_diff::every_tier_gives_a_generated_program_the_same_answer` | 1 | The legs that differ are `cranelift` and the `lir` oracle (A1, A4); the interpreter and both LLVM tiers agree (`-307`). |
| B | Linux ELF archiver: `static archive was not written ... Mach-O or COFF` (`runtime_artifact` 4, `ffi_v2` 2, `c_foundation` 2, `ffi_v3`, `failure_convention`, `schemas`, `single_thread` 1 each) | 12 | The Nazm archiver indexes Mach-O and COFF only, the two cut-over object formats; a build in the Linux container produces ELF. Container-only. **Run on the macOS host 2026-12-10** (every test of the seven files, 65, one at a time through `host-run`, the Nazm-built `nazm` and each fixture it builds started by a wrapper that execs `host-run`; the seed alongside): the archiver is not the cause of any failure there, the Nazm archiver writes Mach-O archives (`runtime_artifact::an_artifact_is_built_described_and_the_same_bytes_twice`, `every_artifact_that_does_not_fit_is_refused_by_name_and_nothing_is_written`, `the_provenance_record_names_the_archive_linked`, `ffi_v2::a_library_is_the_same_bytes_on_every_build_and_needs_no_main`, `c_foundation::the_header_names_every_numbers_c_type` and `an_export_still_takes_nothing_c_cannot_hold_by_value`, `failure_convention::a_nazm_call_takes_the_bit_and_the_platform_calls_a_plain_entry`, `single_thread::main_s_authority_decides_whether_the_state_is_thread_local` and others pass on port and seed). The list of the 12 was not kept, so the group is not pinned test by test. Not runnable under the host rule, so unverified: `runtime_artifact::a_program_reaching_every_service_behaves_the_same_with_the_artifact_on_both_backends` (its runtime artifact links no counted heap, `host-run` refuses the program; the seed fails it the same way in this setup) and the `--backend nazm` tests (`nzcg` allocates nothing and is not admitted as a stage). Failures that remain on the port are A1 (Cranelift legs), A3, A2, A6 or those two limits. |

**Not accepted: defects left for a follow-up slice** (cause known, no fix in this triage; 8 tests):

1. **FIXED 2026-12-08 (`10d60c49`): JSON nesting limit 256** in `@std/json` (`library/std/json.nz`: `nesting deeper than 256`) made `nazm build` of a 511-term chain and of 255 nested blocks refuse (`build` 2). Both documents are 515 JSON levels deep (a chain term and a block are one level each, a call or an `if` two); the Rust parser's limit is 512 source levels, and its deepest Core IR is about 1030 JSON levels (a 510-deep call; `core-ir` of a 500-deep call overflows the seed's own stack). The reader now allows 2048, twice that. It stays recursive: a document of 3000 levels was read on the default 8 MiB stack, one of 4096 was not (`N0408`), checked with a seed-built program. `compiler/stdlib_data.nz` regenerated. Verified: contained `contract.sh build sections` (p4t4), `build` 139 of 139 pass on the Nazm-built `nazm`, among them `deep_syntax_produces_exactly_the_expected_outcome` (the 511-term chain) and `deeply_nested_blocks_check_and_compile` (255 blocks).
2. **FIXED 2026-12-08 (`d042c806`): board-only attributes in a hosted build**: `@section`, `@interrupt`, `@on_failure`, `@task` were not refused in a hosted build (`N0392`). `toolchain/commands/boardonly.nz` finds the first one in the Core IR document, in the Rust build's order (a function's `@section`, `@interrupt`, `@on_failure`, `@task`, then a static's `@section`; `nazm_core::board_only`), after a device register and before the narrow-pointer check, as `lower.rs` asks them; `build.nz` refuses with the seed's words (`a build for \`TARGET\` cannot honour \`@section\` on \`bump\`: only a board's image has sections and interrupts`, label `a board's alone`, the seed's help) and, unlike the device-register refusal, **with a source position** at the function's or static's name. Verified: contained `contract.sh sections` (p4t4): the hosted `nazm build` (exit 1, `N0392`, `` `@section` on `bump` ``) and `nazm run --interpret` legs of `a_section_and_a_64_bit_register_are_a_boards_alone` pass; the test then stops at its `wasm32-unknown-unknown` leg, which is A3 (target not carried), as is the board leg of `a_placed_definition_reaches_its_section_and_the_linker_script_keeps_it`. The hosted register refusal (`N0392`, no position) is unchanged. Open: the position of the device-register refusal (`bd_synthetic`).
3. **FIXED 2026-12-08 (`8371237f`): `ffi_v3::bindgen`** (`compiler/sema.nz`, `resolve_written_inner`): the cause was not `extern "C" struct` (`foreign_struct` carries N85) but a case rule the reference does not have: the checker stopped at any written type whose name did not start with a capital, and `bindgen` writes the C header's names (`point`, `db`). A lowercase name is now carried when a type is declared under it or it is a type parameter; any other lowercase name still stops. `check/foreign-lowercase.nz` holds it in the front end comparison. Verified: contained `contract.sh ffi_v3 native_units heap_limit prelude` (p4t4) on this branch against the same run on main `f137f6bf`: `ffi_v3::bindgen_reads_handles_structs_and_returned_strings_and_names_what_it_refuses` is a `PORT-FAIL` on main and passes on the branch, and no other line changes (port-pass 21 to 22, `PORT-FAIL` 20 to 19, both-fail 3 and 3). Host front end comparison: `check` and `render` differ on the same 20 inputs as main (the `args_parse` import help), and `foreign-lowercase.nz` agrees.
4. **FIXED 2026-12-10: `cost_and_flow::a_long_call_chain_is_solved_deterministically_and_in_bounded_time`**: `explain-flow` over a 2000-function chain did not finish in the test's 60 s child limit in the container (the seed does). The cost was counted, not timed: instructions retired, from `host-run`'s report, of the Nazm-built `nazm explain-flow --json` over the test's chain at 125, 250, 500, 1000 functions grew 4.4, 6.6 and 7.5 times per doubling (0.76, 3.3, 21.9, 163.8 billion), cubic; a sample of a build with symbols put nearly all of it in `analyse_effects`. Its rounds (the reference's `effects::analyse`) read every callee's set as the previous round left it, so along a chain a set moves one call a round: n rounds, each visiting every function, each visit scanning every call site of the compilation (`c.sfn`) and finding the callee with `index_of`, n³. Second, quadratic: `ps_settle_reach` swept every fact in source order until nothing grew, which along a chain declared caller first is one fact a sweep. The fix (`compiler/sema.nz`), with the order of everything observable kept: each node's call sites are indexed once (a run per node, in recorded order) and each function's place among the nodes is a table; a round visits only the nodes that call one whose set grew in the round before, in node order, reading the sets as that round left them (the growth applied at its end), so every set grows in the same round, from the same call site, and every reason is recorded in the same order per function; `check_authority`, the `ForeignCap` scan and the function-value check read the same index. `ps_settle` and `ps_settle_reach` are worklists over who depends on whom (direct calls, indirect calls' candidates, closures made; the reference's `callers`), starting from every fact, last first, as the reference does: the same least fixed point. Counted after (a release build): 0.37, 0.55, 1.0, 2.2, 5.4 billion instructions at 125 to 2000. What is left grows about 2.3 times a doubling: name lookups by linear search (`defined_fn`, `trace_row`), not touched here. Verified: the output of `explain-flow --json` byte for byte the same before and after at 125 to 1000, and the same as the seed's at 2000; text `explain-flow` and `check --json` the same at 250; contained (p4t4), the Nazm-built `nazm` before (HEAD's `sema.nz`) and after, on the 3605 inputs `frontend-tests/run.sh` reads: `check --json`, `explain-flow --json`, `capabilities --json` and `doc --json` the same bytes and status on all 3605, `obligations --json` the same on 3603 (3553 within 60 s; 50 run again with a deadline of 600 or 900 s, the same on all 50: 10 had passed the 60 s only after the fix, 40 on neither side); 2 more ran out the 60 s on both sides and are unexecuted (their names were cut from the log); `cargo xtask contained selfhost` 44 of 44; contained `contract.sh cost_and_flow` (p4t4): 7 of 8 pass on the port, among them this test, the one `PORT-FAIL` `a_cached_module_keeps_its_sink_classes`, A2. The front end comparison with the reference (`frontend-tests/run.sh`) was not run: its reference dumper does not build in the container (no network for its crates).
5. **SETTLED 2026-12-08: not a defect of the port. A `small` unit in `--emit-ir`** (`native_units::a_diamond_generates_the_shared_module_once` 7 artefacts against 6, `heap_limit::without_a_limit_nothing_in_the_program_changes`, `prelude::the_prelude_has_no_native_unit_of_its_own`). In the container the seed fails all three as well (both-fail on this branch and on main `f137f6bf`), so the container's result says nothing about the port. On the macOS host the seed passes all three (`cargo nextest`), and the diamond built with `--emit-ir` by the seed and by the Nazm-built `nazm` (run under `host-run`) writes the same seven units: `entry`, `m0` to `m3`, `runtime`, `small`. The pipeline adds `small` as `lower.rs` does. Why the seed leaves `small` out in the Linux container (`lower.rs`: no heap limit, no prebuilt runtime, no C call) was not looked into; it is a seed and container question, not a port defect.

**Result (2026-12-10: items 1 to 4 are fixed, 5 is settled as not a defect of the port).** The 188 failing tests: 10 now pass, or (`boards`, whose board half is A3) no longer fail for their original reason (first table), 170 are accepted differences (A1 to A11, B), and the 8 above were open defects (3 of them the same `small`-unit question). **14.1 is NOT ticked**: the Linux-ELF group (B) and A9 were run on a macOS host on 2026-12-10 (rows A9 and B); B is not pinned test by test and A9 fails for a different reason than its row states.

## Slice 15 — S15 as built (2026-11-04)

**What was built.** Nothing new: `toolchain/selfbuild/selfbuild.sh` already was the chain (seed, then three stages, each program built by the previous stage's `nazm build`; slices 4 and 5 passed it on both backends). Slice 15 is its run in the final form on the tree after slice 14's fixes (`fx_check_over_whole` in `build`, `exit_with` in `nazm` and `nazm-pipeline`), on the released (default LLVM) backend.

**Run.** `cargo xtask contained --profile p4t4 selfbuild backend=llvm`, aarch64 Linux container, 4 CPU, 4096 MiB, heap limit 2G per built program: passed, 1140.6 s wall clock (not a measurement), `oom_killed=false`. Stages 1, 2, 3 each built the 9 programs; stage 0 equals stage 1 for `nazm`, `pl`, `cg`; stage 1 vs 2 and 2 vs 3: 9 of 9 identical, 0 differ; Core IR 9 documents identical to the reference's; 66 corpus programs built by stage 3 agree with the seed's builds, 0 not built; 68 programs run by stage 3's interpreter as by the seed's; `nazm-check` byte for byte (16 gates ok); the front end built with a 256 MiB heap stopped with N0406. Largest step per stage: stage 1 to 3 `nazm build` 1506 to 1507 MiB peak resident; seed's `nazm` build 1217 MiB.

**Shortfalls.** (1) The released set is the nine programs of `selfbuild.sh`; it contains `nazm`, `pl` (`nazm-pipeline`), `cg` (`nzcg`) and `mcp` (`nazm-mcp`). The chain was not run with the slice 12 archive layout (no `NAZM_LIBRARY`, `libexec/` beside `nazm`): the script still sets `NAZM_LIBRARY`, `NAZM_PIPELINE`, `NAZM_NZCG` explicitly. (2) Only the `llvm` backend was run this time; the `nazm` backend passed in slice 4 and was not repeated after slice 14's fixes. (3) The runner printed `survivors=1` on this run (earlier ones printed 0); `docker ps -a` afterwards showed no `nazm-selfbuild` container left, so it was gone by the time it was checked, but the count is unexplained. (4) The 14.1 residue (about 10 unexplained suite failures) was not touched; it did not block the chain. (5) Target is Linux aarch64 only; x86_64 and macOS are slices 16 and 17.

### S16.3 first run, 2026-11-04: what it showed (not yet passed)

The first real `host-selfbuild.sh aarch64` build passed the fixpoint (stages 1 = 2 = 3, 9 of 9 identical) and
then `host-run` refused stage 3's `fe`: `refused [no-counted-heap]`. Found by static inspection only
(`strings`, `nm`, a seed build of three small programs; no Nazm-built program was run):

- **Root cause: the check, not the compiler.** `--release` strips the symbol table (`release.rs`: `strip`),
  and `nz.heap_malloc` is a hidden function, so a release image has no such name; `host-run` looked for
  exactly that name. `nazm` and `pl` passed only because their own text quotes the runtime's IR source.
  All 9 stage-3 executables, and the seed-built `cg`, `nazm` and `pl`, carry the heap unit's message
  `nazm: error[N0406]: out of memory: the heap limit of 2147483648 bytes is reached`, and `fe` and `jtool`
  import `malloc`, `realloc` and `free` (the counted heap's callers). A seed-built release program that
  allocates has the message and no symbol; with `--heap-limit` and no allocation it has neither (the heap
  unit is linked only when reached), which is the case the rule exists to refuse.
- **Fix:** an image is counted-heap-linked if the symbol is in it **or** the heap unit's whole message
  (`nazm: error[N0406]: out of memory: the heap limit of N bytes is reached`) is, which nothing but the unit
  carries; a line that only mentions a limit, or an image with neither, is still `no-counted-heap`. The
  same change in the three copies (`xtask/src/host_run.rs`, `toolchain/commands/stagerun.nz`,
  `toolchain/harness/nzx/image.nz`) and their tests. The rule is not relaxed for programs without the unit.
- **Residual weakness, stated:** the message proves the unit is linked, not that every `malloc` reaches
  the counted one; that is the compiler's renaming (`count_heap`), checked by the LIR tests.
- **The refusal was invisible:** `host-selfbuild.sh` sent the core step's standard error to `/dev/null`,
  and `step`'s `cat` of the refusal went there with it. The script now keeps descriptor 3 as its own
  standard error for refusals and `FAILED` lines (`toolchain/selfbuild/tests/host-selfbuild-refusal.sh`).
- 16.3 stays open: it needs the re-run below, by the user.


### S16.4 first run, 2026-11-04: stage 0 refused `--release` for x86_64 (fixed; not yet re-run)

`host-selfbuild.sh x86_64` failed at stage 0: the seed's `nazm build --release --target
x86_64-apple-darwin` was refused by preflight ("`--release` hardens this host's macOS executable's: another
target is not hardened yet"), because the rule required target == host. **Decided by the copyright holder,
2026-11-04:** teach the compiler to harden the other macOS architecture, so 16.4 runs in the release
configuration (no fallback to a non-release x86_64 build).

- **Rule now:** `--release` needs the LLVM backend, a macOS target (either architecture) and a macOS host.
  Refused as before: another backend (Cranelift, `--backend nazm`), a non-macOS target (e.g.
  `x86_64-pc-windows-gnu`), a non-macOS host, and `--debug`/`--lib`/`--objects`/`--runtime`. Same change in
  the seed (`preflight.rs`) and in Nazm's `toolchain/commands/build.nz`; the message is now "a macOS
  executable, built on macOS: another target is not hardened yet".
- **Hardening of the foreign-architecture image, unchanged code, checked by reading:** canaries are written
  into the LLVM text (architecture independent; `___stack_chk_fail`/`_guard` come from libSystem); `-pie` is
  the linker's; `strip` and `codesign` are `/usr/bin` universal binaries (x86_64, arm64e), so they act on a thin
  x86_64 file from either architecture and, under Rosetta, run as x86_64 without `xcrun` (neither is a shim).
  No check was weakened or removed (the compiler has none of its own: the properties are read back by the tests).
- **Evidence (seed, arm64 host, nothing Nazm-built run):** a `--release --target x86_64-apple-darwin` hello
  builds; `file`: Mach-O 64-bit executable x86_64; `otool -hv`: X86_64, PIE; `nm -u`: `___stack_chk_fail`,
  `___stack_chk_guard`; `nm -U`: only `__mh_execute_header`; `codesign -dv`: flags `adhoc,runtime`;
  `codesign --verify --strict` passes; the plain seed-built hello printed `hi` under Rosetta.
  Rust test `release_build::the_other_macos_architecture_is_hardened_like_the_host_s` (same checks, plus the
  default build of that target has none of them, so each check fails on an unhardened image) and the refusal
  test now uses a Windows target; `cli_m_r release_build` 8 of 8 pass; clippy and fmt clean.
- **Nazm side:** `toolchain/harness/cli/release_build.nz` has the same new test and refusal change;
  `toolchain/commands/tests/build.sh` has mode `llvm-release-x86` (byte comparison, seed against Nazm
  `nazm`); `tests/args/build.txt` line 67 now compares a build, not a refusal, on macOS. Run contained
  (Linux) only: the harness `release_build` refusal test agrees (the macOS tests do not exist in a Linux
  Rust run, so they are `no Rust test of this name` there, as before); the macOS-only Nazm paths (the new
  test, `llvm-release-x86`) were **not run**: they need a Nazm-built program on the macOS host.
- **Not verified:** that the Nazm-built `nazm` hardens x86_64 identically to the seed (that is what stages 1-3
  and `llvm-release-x86` show); that `strip`/`codesign` run correctly as translated x86_64 processes from the
  Nazm-built driver (first seen in the 16.4 run). 16.4 stays open.

### S16.4 second run, 2026-11-04: stage 1 clang assembled x86_64 module asm as ARM64 (fixed in `build.nz`; not yet re-run)

`host-selfbuild.sh x86_64` passed stage 0 and failed at stage 1: the x86_64 Nazm-built `nazm build --release
--target x86_64-apple-darwin` got `clang` status 4 on `switch.ll` ("unknown token in expression", "unrecognized
instruction mnemonic, did you mean: ld2, udf?" on `movq %rbx, %rdi`).

- **Root cause.** Neither the seed nor Nazm puts a `target triple` in any generated unit (`Backend::compile`: "no target
  triple in the unit"); the architecture of every unit, `switch.ll` (module asm in the target's own syntax) above all,
  is decided by `-target` on the clang command line. The seed and `build.nz` both pass `-target T` only "for a target
  that is not the host's" (`target_args`/`bd_target_args`; `cross = if target == host { "" } else { target }`). Stage 0
  ran in the arm64 seed, where x86_64 is cross, so `-target x86_64-apple-darwin` was named. Stages 1-3 run x86_64
  under Rosetta, where `fe_host_arch()` answers x86_64, so target == host, nothing was named, and the arm64-only Command
  Line Tools `clang` it spawned natively defaulted to arm64. The x86 module asm is the first thing that cannot be
  assembled that way (the other units are portable IR, which clang would also have compiled for arm64: the final link
  would have failed or produced the wrong image next). The same `cross` also feeds the link (`bd_link`,
  `bd_link_shared`), so the defect covered the whole pipeline, not one file.
- **Fix (`toolchain/commands/build.nz`).** New `bd_cross(target, host)`: the target when it is not the host's, and also
  when it is `x86_64-apple-darwin` itself, so every clang call that compiles or links (all units: `entry`, `errno`,
  `switch`, the `g*` units, the runtime, objects from the store, whole-program bitcode, the executable and the shared
  library link) carries `-target x86_64-apple-darwin`. On a native Intel Mac this names what the default already is. The
  object-cache key includes the compile flags, so only x86_64-macOS builds on an x86_64 host get a new key.
  aarch64-apple-darwin and every other target's command lines are unchanged. The IR is not changed (no triple added:
  that would change every unit's bytes and the seed/Nazm byte comparison), so the "verified on" header is untouched.
  The Rust seed is not changed: it is only ever run natively, where its default is the host's.
- **Test.** `toolchain/harness/cli/build.nz`: `every_clang_call_of_a_cross_build_names_the_target` puts a clang that
  logs its arguments first on `PATH`, builds with `--no-cache --target x86_64-apple-darwin --objects`, and requires
  `-target x86_64-apple-darwin` on every compile call. It passes on the seed (run natively with `NAZM` set to the seed)
  and, contained, on the Nazm-built `nazm` (see tasks.md 16.4). **It cannot fail before the fix**: the case the fix
  changes (target == host == x86_64-apple-darwin, a translated process) exists only under Rosetta, which no contained
  test has; the test pins the property for the cross case. The defect itself was shown by reading the kept IR and the
  `bd_cross` rule, not reproduced.
- **Also recorded.** `host-selfbuild.sh` built only xtask, not the seed `target/debug/nazm`, so stage 0 could use a stale
  seed; it now runs `cargo build --locked -q -p nazm-cli` before stage 0 (skipped under `NAZM=` and `SELFBUILD_DRY_RUN=1`).
- **Not verified.** That stage 1 now passes under Rosetta (needs the host run, by the user); that nothing else in the
  Nazm pipeline asks the machine's architecture instead of the target's (`fe_host_arch` is used by `bd_host` and the
  core-IR step, which the script gives `macos aarch64` explicitly). Re-run: `cd ~/nazm-r8-s15 &&
  toolchain/selfbuild/host-selfbuild.sh x86_64 ~/nazm-hostsb-x86_64-3`.

## Slice 17 — Windows x86_64 (design, 2026-11-05)

Task 17.1: the released set — the nine programs of `toolchain/selfbuild/programs.txt` — built by
Nazm for `x86_64-pc-windows-gnu`, and the Nazm-built toolchain's host-safe suite run on the Windows
host (`windows-toolchain` W3 3.1, 3.2). The builder is a macOS stage a passed host self-build left
(16.3: `~/nazm-hostsb-aarch64-2/stage3`); the Windows host is the Dell (`ssh win-dell`, Windows 10
1903, 8 GB, 4 CPUs, a standard account; no Rust, git or Python; llvm-mingw 20261006 unpacked under
`C:\Users\nazmci\nazm-tools`, W2). One script, `toolchain/selfbuild/windows-selfbuild.sh HOST OUT`,
does all of it from the Mac; one runner, `toolchain/selfbuild/win-run.ps1`, is the only way a
Nazm-built program is started on the Dell.

### S17.1 How the Windows binaries are built: on the Mac, cross, as `--objects`

The Nazm `nazm build` already carries `x86_64-pc-windows-gnu` (`bd_carried`; the runtime's Windows
layer is in the pipeline's texts), but a macOS host has no Windows linker of its own: it refuses
a link for a target it cannot link and builds `--objects DIR` instead — every object in link order
and `DIR/link.txt` (`target`, `objects`, `libraries`). That is what `scripts/windows-host.sh` has
done since 2026-10-15, linked here by Homebrew's MinGW-w64 `x86_64-w64-mingw32-gcc` (16.2.0) with
the libraries `link.txt` names (`-static -pthread -lws2_32 -lbcrypt -Wl,--stack,8388608
-Wl,--no-insert-timestamp`). The seed cross-builds the same way (`crates/nazm-cli/src/build/`,
`windows_libraries`); W1's Rust `nazm.exe` was cargo's cross-build with the same MinGW-w64.

- **Builder and configuration.** `STAGE/nazm build --backend llvm --no-cache --target
  x86_64-pc-windows-gnu --heap-limit 2G SRC --objects DIR -o NAME`, one `host-run` per program, with
  `NAZM_LIBRARY`, `NAZM_PIPELINE=STAGE/pl`, `NAZM_NZCG=STAGE/cg` (as `host-selfbuild.sh`). Not
  `--release`: it is refused with `--objects` and for any target but macOS ("another target is not
  hardened yet", `build.nz`); hardening Windows images is W4's. The optimisation level is the
  default, as the macOS release set's is, so the two sets differ only in target.
- **Checked before anything is copied.** Each `.exe` is a PE32+ x86-64 console program (`file`),
  carries the counted heap and exactly the limit it was built with (the N0406 message's number,
  read as `host-run` reads it), and the nine are built **twice** and compared byte for byte —
  objects and executables (`--no-insert-timestamp` keeps the PE header's date out).
- **Why not build on the Dell.** A Windows-native `nazm build` of the nine needs the Nazm-built
  `nazm.exe` itself first; building with it on Windows is part of the suite (S17.4, the corpus), but
  the released set's evidence is the cross-build from the qualified macOS stage, which keeps the
  heavy builds (1.5 GiB for `nazm`) on the 32 GB Mac under `host-run` and off the 8 GB laptop.

### S17.2 Copying to the Dell

`scp` of the `.exe`s, `win-run.ps1`, a tar of the tree (`git ls-files` of the checkout, working
copies: what the programs were built from), the Core IR documents and the fixtures, into
`C:\Users\nazmci\nazm-w17` (the script refuses if it exists: it is a run's own scratch); the tree is
unpacked there by Windows' own `tar.exe`. Results come back as one tar. The directory is removed at
the end of the run, and on any failure after it was made.

### S17.3 Containment on the Dell: `win-run.ps1`

The Dell is a dedicated test machine, but the R6 rule is kept as on the Mac, and made stronger
where Windows allows it. `win-run.ps1 -Steps FILE -Report FILE` runs a file of steps one after
another and, for each, does what `host-run` does:

- **Admission:** the image links the counted heap (`nz.heap_malloc`, or a stripped image's whole
  N0406 message) and names exactly one heap limit, at most 2 GiB (refusals by name, as
  `host-run`'s: `no-executable`, `no-counted-heap`, `no-heap-limit`, `ambiguous-heap-limit`,
  `heap-limit-too-large`, `withdrawn`, `another-stage-running`).
- **One at a time:** an exclusive lock file for the whole run; steps are sequential.
- **A real ceiling:** each program runs inside a fresh **job object** (`cmd /d /s /c` created
  suspended, assigned, resumed, so nothing escapes it): each process at most limit + 512 MiB of
  committed memory, the job at most 2 × limit + 512 MiB (at most 4.5 GiB of the laptop's 8),
  at most 64 live processes, every descendant killed when the job closes, no error dialog. macOS
  cannot cap a child; Windows can, so the Dell's runs are bounded from outside as well as by the
  counted heap.
- **A deadline** per step (at most 3600 s): past it the job is ended (status 124). **Output
  bounded:** the redirected files are polled; past the cap (192 MiB) the job is ended (126).
- **Peak memory recorded:** the job's peak commit of one process and of the job (Windows counts
  commit, stricter than resident memory), in the report.
- **Withdrawal conditions,** as `host-run`'s: a peak past the limit by more than 256 MiB, or an N0406
  that did not end the program with status 2, writes the marker and every later run refuses.
- **Stop at the first anomaly:** a refusal, a withdrawal, the deadline, the output cap, the ceiling
  reached, or a process still alive when the program ended (after the console host's moment).

Before the suite, the runner is **probed on the Dell** (as `contained probe` is): a program that
spins (stopped at a 5 s deadline), one that floods its output (stopped at 8 MiB), one that fills
1.5 GiB of counted heap under a lowered 300 MiB ceiling (stopped at the ceiling), and one built with
a 3 GiB limit (refused). A probe that does not stop for its own reason ends the run before anything
else runs there.

### S17.4 The host-safe suite on Windows, for the Nazm-built toolchain

In this repository *host-safe* is `cargo xtask workspace-tests --host-safe` (CI's `platforms` job,
`windows-latest` included): the Rust workspace's test binaries less those that call the containment
guard. Those binaries test **the seed**: every one finds `nazm` by `env!("CARGO_BIN_EXE_nazm")`,
fixed at compile time, and no test reads a `NAZM` override (S14). W1 1.2 already ran them on the
Dell. The Nazm-built toolchain's own black-box suite is `toolchain/harness/tests/contract.sh`
(S14), which is contained-only: `nazm test` builds its programs without a heap limit and runs them
in parallel. Neither is the suite for 17.1. The host-safe suite here is what may run on a host under
the R6 rule, for each released program, compared with **the same program built from the same tree
for this Mac** (in the release configuration, by the same stage, through `host-run`):

| program | what runs on the Dell (and the same on the Mac) |
| --- | --- |
| `nazm` | `run --interpret`, `check`, `fmt --check` and `build --heap-limit 256M` of every file `scripts/windows-toolchain.sh` takes (`bench/compare/nazm`, `examples`) and of the corpus (`compiler/conformance`, `tests/compat/v1/run`, `toolchain/codegen/tests/programs`): the build on Windows by llvm-mingw's clang and LLD (TOOLS), with `pl.exe` as its stage (not for the two programs with C beside them, `ffi` and `fail_callback`, as `scripts/windows-host.sh` skips them); then every built program that carries the counted heap is run |
| `pl`, `cg` | as `nazm build`'s stages on Windows (the default LLVM backend runs `pl` only; `cg` is copied, `--backend nazm` is not part of this suite) |
| `interp` | the corpus's Core IR (made by the seed on the Mac, as `host-selfbuild.sh` makes it) run by `interp.exe` |
| `fe` | `--coredoc-sources` of the nine sources, the same arguments (`macos aarch64`) on both hosts, so the documents must be identical |
| `check` | `nazm-check` over the tree |
| `jtool` | `same` (equal, unequal, not JSON), `lines`, `get` on small documents |
| `mutate` | `list`, `check` and `plan` over the tree (nothing applied) |
| `mcp` | `initialize`, `ping`, `tools/list` and a `nazm.diagnostics` call, which runs `nazm.exe`; held to the **Rust** server (`crates/nazm-mcp`, the reference the port answers as) run directly on the Mac with the seed as its `nazm`, because `host-run` gives a Nazm-built program no standard input |
| the bound | the front end built with a 256 MiB heap stops with N0406, status 2, on Windows |

Not run on the Dell: `nazm test` (unbounded builds, parallel: contained-only), `--backend nazm`,
the mutation campaign, anything TLS (`N0830` until the copyright holder lifts it for Windows).

### S17.5 Windows paths in the Nazm front end (found by the first run, fixed)

The first `nazm.exe` refused every file: `not carried: the loader stops at a relative path`.
The Nazm front end's paths are POSIX text: `fx_check` requires a leading `/` (`compiler/facts.nz`),
`pk_normalise`, `pk_parent`, `pk_join`, `pk_under` and `pk_given` (`compiler/package.nz`) and the
driver's `fe_prefix` (`toolchain/commands/front.nz`) treat only `/` as the root, and Windows'
`os_realpath` answers `C:\Users\...`. The seed's Rust `Path` reads both forms.

**Fix (detail-level, decided here).** A path is absolute on a Windows host also when it begins with
a drive's root, `X:/` (or `X:\`): `pk_drive` answers the length of that prefix by the path's shape alone
(amended 2026-11-05: the Nazm checker has no `os_family`, so the contained selfhost gate refused the first form; see the decisions log), `pk_absolute` is `/` or a drive, and the functions above use
them (the drive's root is the root: `pk_parent("C:/x")` is `C:/`, `pk_parent("C:/")` is empty, and
`..` never climbs above it). `fe_canonical`'s answer has every `\` made `/` on Windows
(`fe_host_path`), so a canonical path is `C:/Users/...`, which Windows opens as it is. On macOS and
Linux every function answers exactly as before (`os_family()` is 0 or 1 there), so no macOS result
changes. The driver's own path helpers (`toolchain/commands/util.nz`: `ut_file_name`,
`ut_parent`, `ut_with_extension`) read `\` as a separator on Windows too (`ut_is_sep`), as Rust's
`Path` does there: the first corpus build with `-o C:\...\x.exe` linked into
`x.exe.nazm-N/C:\...\x.exe`. Not done: the front end's loader still reads only `/` inside a path, so
a source path given with `\` on the command line (`p\x.nz`) is not one it splits; the suite gives
`/` forms, and that remains to fix before Windows users are told to type paths natively.

### S17.6 What is compared, and how

Each Windows answer — standard output, standard error, exit status — is held to the Mac build's,
**byte for byte first**. Where it differs only in the line ending (`\r\n`), the tree's absolute path
(Mac `OUT/tree`, Windows `C:/Users/nazmci/nazm-w17/tree`), the path separator, or the `.exe` of a
built program's name, it is counted **apart**, as "equal after normalising", and listed — never as
identical. Anything else is a difference and fails the run. How many agreeing answers have status 0
is reported too, so that two identical refusals are not read as two working commands.

### S17.7 TLS on Windows: the Nazm `build` refuses it by name (found by the first full run, fixed)

TLS on Windows is refused by decision until the SChannel engine has run on a Windows host
(`N0830`, `docs/user/support.md`). The seed refuses in lowering (`tls::no_binding`). The Nazm
pipeline leaves the `tls` unit out where `emit_tls` has no engine for the target, but `build.nz`
did not refuse: `httpd.nz` reached the link on Windows and failed there (`undefined symbol:
nz_tls_config`, status 4). `bd_build` now refuses, after the plan is read and before anything is
linked, when the plan says `tls` and the runtime has no `tls` unit: the seed's diagnostic, byte for
byte (checked on the Mac with `--target x86_64-pc-windows-gnu --objects`, status 1), so the
comparison counts it apart as "refused on Windows by decision", never as agreeing.

### Slice 17 — as built (2026-11-05)

`toolchain/selfbuild/windows-selfbuild.sh win-dell ~/nazm-winsb-2` (log `~/nazm-winsb-2.log`, exit 0),
the builder `~/nazm-hostsb-aarch64-2/stage3/nazm` (sha256 `1e7841f0…`), the tree `9af7870d` with this
slice's changes (S17.5, S17.7) in the working copy, Homebrew MinGW-w64 gcc 16.2.0, the Dell's Windows
10.0.18362.1256 with llvm-mingw 20261006:

- **S17.1:** the nine built for `x86_64-pc-windows-gnu` twice: 9 of 9 identical, objects and
  executables; each a PE32+ x86-64 console program carrying the counted heap at 2 GiB. The same nine
  built for this Mac from the same tree (`--release`) as the reference.
- **S17.3:** the runner's probes on the Dell, 4 of 4 stopped for their own reason: the spinning
  program at its 5 s deadline, the flood at 8 MiB, the 1.5 GiB fill at a lowered 300 MiB ceiling
  (peak commit 303,685,632 bytes: the job object's ceiling holds inside the ssh session's own job),
  the 3 GiB image refused `heap-limit-too-large`.
- **S17.4/S17.6:** 434 steps in phase 1 and 75 built programs in phase 2 on the Dell, one at a time,
  no refusal, no withdrawal, no anomaly; 508 answers held to the Mac's: **414 identical byte for
  byte, 93 equal after normalising** (84 `build`s, whose words name the output path `@R/cb/…` and
  `.exe`; the 9 Core IR documents, which embed the tree's absolute path and are otherwise identical),
  **0 differ**, 1 refused on Windows by decision (`httpd.nz`'s build, N0830). 340 of the agreeing
  answers have status 0. Per program: `nazm` `run --interpret`, `check`, `fmt --check` on 87 files,
  `build` on 85 (and its 75 programs with a counted heap run; 9 corpus programs link none and were run
  on neither host); `interp.exe` on 68 corpus programs; `fe.exe`'s Core IR of the nine sources;
  `nazm-check` (11 gates; the 5 that run `cargo metadata` left out on both); `jtool` 5 cases;
  `mutate` `list`, `check`, `plan`; `mcp` identical to the Rust server's answers. The heap probe on
  Windows: the front end built at 256 MiB stopped with N0406, status 2.
- **Memory:** the largest peak commit on the Dell 920.7 MiB (the front end on `nazm.nz`'s Core IR);
  on the Mac the largest `host-run` peak 1626.2 MiB (the Mac `nazm` build). No withdrawal marker on
  either host; `C:\Users\nazmci\nazm-w17` removed by the run.
- **Defects the runs found, fixed in this slice:** Windows paths in the front end and the driver
  (S17.5); the TLS refusal (S17.7). The first full run (`~/nazm-winsb-1`) also showed the script's
  own faults (the `mcp` reference without standard input, `.exe` stripped inside JSON, the C
  programs), fixed in the script before the second.

- **The host suite after S17.5/S17.7** (`cargo nextest run --workspace`, log `~/nazm-s17-nextest.log`):
  3144 run, 3101 passed, 43 failed: selfhost's 41 refusals (contained-only, expected), the MIR timing
  test (passed alone, 1.2 s: a timing test under a loaded machine), and
  `the_carried_documentation_corpus_is_the_checkouts`, which fails on the base commit too:
  `docsdata.nz` was not regenerated after `9af7870d`'s runbook amendment (S16.5); its 27 missing lines
  are that section's, none this slice's. Doctests pass. `cargo xtask check`: every gate but `mutations
  apply`, which also fails on the base (`r6-host-run-links-no-counted-heap` lost its pattern in
  `0e004c0f`).

**Not verified, and not claimed:** the Windows images are not hardened (`--release` is macOS-only)
and not signed; `--backend nazm` on Windows (`cg.exe` was copied, never run); `nazm test`, the
contract suite (`contract.sh`) and `workspace-tests --host-safe` against the Nazm `nazm.exe` (the first
two are contained-only, the third tests the seed); a Windows-native self-build (`nazm.exe` building the
nine on the Dell, a fixpoint there); a source path given with `\` on the command line (S17.5); TLS
(N0830 by decision); the five `cargo metadata` gates of `nazm-check`; Windows CI (`windows-latest`) for
any of this. `compiler/package.nz` now calls `os_family()`: the bootstrap checker and selfhost that
read it are contained-only and were not run here. The runbook does not yet name `win-run.ps1` as the
way a Nazm-built program runs on the Windows host: that amendment is the copyright holder's to accept.

## Slice 18 — the release path ships the Nazm-built binaries (2026-11-05)

### S18.1 What ships, and the choice of seed or Nazm
The released targets of 0.11.0 are `aarch64-apple-darwin`, `x86_64-apple-darwin`, `x86_64-pc-windows-gnu`.
For these the archive's `bin/nazm`, `bin/nazm-mcp`, `libexec/nazm/nazm-pipeline` and `libexec/nazm/nzcg`
(programs `nazm`, `mcp`, `pl`, `cg` of `toolchain/selfbuild/programs.txt`) are Nazm-built; the other five of the
nine (`fe`, `check`, `interp`, `jtool`, `mutate`) are built and compared by the self-build but are the harness's and
front end's own programs, not shipped. There is no switch between seed and Nazm: `scripts/release-archive.sh` is the
only archiver of a cut-over target, it takes a self-build record and nothing else, and it has no code path that
copies a seed binary. `scripts/host-archive.sh` (the seed's archive) stays for internal, non-release targets only and
is refused for none of them by itself; the release gates (`scripts/release-candidate.sh`) are unchanged and still
run on the seed, which stays frozen as the seed (slice 19) and is never packaged.
### S18.2 The record: `fixpoint.txt`
`host-selfbuild.sh` and `windows-selfbuild.sh` write `OUT/fixpoint.txt` last, only after every check passed
(a smoke or reused Windows run writes none): `schema nazm.selfbuild-record/1`, script, arch, target, backend, heap
limit, stages, `source-commit`, `source-tree-clean`, `build-input-digest` (`scripts/source-digest.sh`, taken at the start
and again at the end: a tree that changed in between fails the run), the seed's SHA-256, `environment.txt`'s SHA-256,
one `sha256 STAGE NAME DIGEST` line per built file and a summary; `result passed` is the last line. The Windows record
also names its builder (a macOS stage 3 of the same commit, with that record's digest).
### S18.3 What ships from which stage
macOS: stage 3 (equal to stage 2, equal to stage 1: the fixpoint of S16). Windows: the first of the two builds made
by the macOS stage 3 (equal to the second). The Windows archive claims reproducibility, not a Windows-native
fixpoint (none was made); this is stated in its `SELFBUILD.txt`. The release configuration is the self-build's:
`--release` (canaries, PIE, stripped, ad hoc signed on macOS), `--heap-limit 2G`, LLVM backend.
### S18.4 Refusals, archive, checksum, verification
`release-archive.sh` refuses (exit 2, naming `[why]`) unless: the record passed, is for this target, script and
backend, 2G, stages 3; names this checkout's commit and build-input digest and a clean tree (`--allow-dirty` only for a
dry run, written into `SELFBUILD.txt`); every digest in it equals the file on disk; stages agree byte for byte; each
shipped image is a Mach-O (or PE32+) of the right architecture, on macOS ad hoc signed with a verifying signature and
without a debug map, and carries the counted heap at exactly 2 GiB. It runs no Nazm-built program. The archive is
`nazm-TRIPLE.tar.gz` made by `scripts/reproducible-tar.py` (shared with the seed's archive: sorted entries, time =
`SOURCE_DATE_EPOCH` or the commit's, owner 0, no gzip name or time), with `SELFBUILD.txt` (the shipped files with
digests, the whole record, the builder's record on Windows, the environment without `PATH`). `SHA256SUMS` lists every
archive; signing is as 0.10.0 (`scripts/sign-release.sh`: Sigstore over `SHA256SUMS`, the copyright holder's step), which now
first runs `scripts/verify-selfbuild.sh` on every `nazm-*.tar.gz`. `verify-selfbuild.sh ARCHIVE [OUT]` unpacks and
reads, running nothing: each shipped file is its line's digest, is the last stage of the embedded record and equals
the stage before it; with a reader's own self-build `OUT` of the same commit and target, the bytes are identical to its stage 3.
Reproducing across machines or toolchains is not claimed (`environment.txt` names the SDK and clang).
### S18.5 Tests
`toolchain/selfbuild/tests/release-archive.sh`: synthetic record of nine copies of a signed C stub; a good archive,
its reproducibility, SHA256SUMS, shipped set, verification, a tampered archive, and ten refusals. Runs no Nazm program.
### S18.6 Windows names
A Windows `nazm.exe` finds `nazm-pipeline.exe`/`nzcg.exe` in `libexec\nazm` beside the `bin\` on `PATH` (`;`-separated):
`ut_exe_name`, `ut_libexec`, and the two stage lookups in `build.nz` and `coreir.nz`.
### For the copyright holder
Signing and publishing (Sigstore, tag, upload, Homebrew bump) are not done. Whether the x86_64 macOS and Windows
archives are produced on this Mac at the release gate (10.3) from fresh self-builds of the release commit is
proposed, not decided here. The Windows archive's lack of a Windows-native fixpoint is a stated shortfall.

## Slices 19 and 20 — the seed frozen, the authorities (2026-11-05)

### S19.1 The seed gate (as built)
`cargo xtask check` gains *seed freeze* (`xtask/src/seed.rs`). **Seed paths** are read, not listed: the closure of
`nazm-cli`'s normal and build dependencies under `crates/` (18 crates: `nazm-cache`, `-cir`, `-cli`, `-codegen-clif`,
`-codegen-nazm`, `-core`, `-diag`, `-docs`, `-iface`, `-lir`, `-mir`, `-package`, `-repo`, `-runtime`, `-sema`, `-service`,
`-span`, `-syntax`) plus `Cargo.toml`, `Cargo.lock`, `rust-toolchain.toml`, `.cargo/config.toml`. Not seed paths:
`xtask/` (the gate lives there; it builds and tests the seed but is not in it), `fuzz/`, and the five crates outside the
closure (`nazm-agent-bench`, `-bench`, `-formal`, `-mcp`, `-tokens`): tools and tests of the seed. A change to a crate
added to the closure later is then caught without editing the gate.
**The mechanism, kept minimal:** `docs/internal/seed-freeze.txt` holds `base DIGEST` (BLAKE3 over every seed file's
path, length and hash, taken at `d7fab19b`) and one `exempt DATE | PATH | REASON | DIGEST` line per accepted change,
each carrying the digest it produced. The gate recomputes the digest and requires the last line's value: a change with no
exemption fails, an exemption with no change fails, a malformed line fails. **Not mechanised:** that only the copyright holder
edits the file, and the refusal of a record edit and a seed edit in one commit; the gate sees a tree, not a commit or an
author, so those stay review rules (stated in the file and in `bootstrap.md` section 0). Tests: the repository passes; the
closure excludes `nazm-bench` and `xtask`; a seed edit is refused with the digest, an edit outside the seed is not, a
recorded exemption accepts it, a malformed one is refused.

### S20.1 The authorities (as built)
Factual additions only: `bootstrap.md` section 0 (the chain, the nine programs, the scripts, the record, the gate),
`architecture.md` (a dated note after the overview), `capability-matrix.md` (a pointer in area 33 to the self-build
records), `docs/user/support.md` and `docs/user/licensing.md` (the Nazm-built toolchain, Linux internal until 1.0; no
terms changed), `runbook.md` (the seed under *Toolchain*; the Windows runner marked proposed, not accepted). The task list
names `support.md` and `licensing.md`; they are the published pages under `docs/user/`, there is no `docs/internal/` copy.
No row's status changed and no new verification is claimed.

### For the copyright holder (slices 19 and 20)
**Decided by the copyright holder, 2026-11-05** (the recommendations of the coordinator were accepted): item 1 accepted
(`runbook.md` amended); item 2 the notices file ships with the Nazm-built archives for 0.11.0 as a precaution, its header
says which build it describes, and counsel's confirmation stays open; item 3 `xtask/` stays unfrozen (it is the gate and
CI machinery and changes with them; freezing `nazm-mcp`, which ships but is outside the seed's build closure, is a
possible follow-up that re-records the digest and so is the holder's edit, not done); and 17.1 is accepted as
satisfying `windows-toolchain` W3 3.2 for 0.11.0 with the shortfalls stated (S17: LLVM, not R9's writer, built the
Windows objects; no Windows-native self-build, no `--backend nazm`, no `nazm test` there; those wait for 1.0).
The items as first stated:
1. The runbook amendment for running Nazm-built programs on Windows through `win-run.ps1` (S17) remains proposed, not accepted.
2. Whether a Nazm-built archive owes `THIRD-PARTY-NOTICES.md` (it links no Rust crate); `licensing.md` says only that the archives
   carry it until you decide.
3. Whether `xtask/` and the five tool crates should also be frozen (the design's wording, "every crate under `crates/`",
   was narrowed to the build closure of the seed). One line in `seed.rs` widens it.
4. `support.md`'s header still says the 0.10.0 preview is released for `aarch64-apple-darwin` only, true until the release gate.

## Slice 13.8 / 11.1 follow-up (b13, 2026-11-05; code done, contained evidence NOT yet gathered)

**11.1.** Fixed in the Nazm toolchain (verified by interpreting the sources with the seed, output byte for byte with the reference; not yet by the contained gates):
`lir`/`ops`/`tables` of `ffi_v2-012` refuse a C symbol defined twice (`N0383`, `toolchain/pipeline/foreign.nz`, status 3 rendered like `N0357`; also export vs import across modules); `explain-flow` of `flow_v3-015` carries the "exported to C, which may call it with anything" step (`compiler/sema.nz`, `tr_param`); `contract --upgrade-check` no longer fails on a contract whose check has only warnings (`toolfront.nz`: the reference prints none and exits 0), which also closes `patterns-001`'s message. Not closed, deliberately: `check --cache-report` without `--no-cache` (the check cache is not carried, R5), `[registry]`/registry dependencies/dependency `features`/`default` (registry solver, N90). Open: `nazm build` of two exports of one symbol goes through the checker/pipeline `build` mode, where the new check is not wired (status 3 text vs `--json`); to verify with the Nazm-built `nazm`.

**13.8.** Of 237 non-seed catalogue entries, 99 mapped before; 104 are `selfhost` whole-test killers of `compiler/*.nz` (stay the seed's: no Nazm port, decided by the full tier), 10 are `http`/`tls` (unported files), 9 macOS-only `nazm_backend` tests (not runnable in the container). Ported `service_ops.rs` whole (5 tests) and `a_for_over_file_lines...`: 15 more entries now map (114). Gaps: the comparison over at least 20 mapped entries and `--verify-killer` of the new mappings need a contained slot; not run.
