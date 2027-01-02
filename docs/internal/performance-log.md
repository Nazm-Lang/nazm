# Performance claims, and how each is measured

**Status (2026-10-15).** The measurements below cover this implementation against itself and,
since R1 (5b.10, below), against fifteen languages on three programs — `hello`, recursive `fib`
and word frequency — re-run for 0.10.0. The standing target, set by the copyright holder on
2026-10-15, is to lead every compared language on every measured parameter
(`openspec/changes/performance-leadership`); it is a research target, and **no section here claims
it**: on 2026-10-15 Nazm's word frequency took 132 ms against C's 74, Rust's 66 and Zig's 48, and `fib` 55 ms
against C's 35. The paragraph below is the history of how the first comparison arrived.

*Before R1 (kept as written):* the first measurements covered this implementation against
itself — interpreter against native, and one optimisation pass against its own baseline — and,
**on one program only**, against `clang` and `python3`.

**Corrected 2026-09-21.** This paragraph said the measurements *"say nothing about C, Rust,
Zig, Go or Python: no cross-language comparison has been run"*. That stopped being true
when `bench/reference/sieve.c` and `bench/reference/sieve.py` were added and `xtask bench`
began timing them — refusing to time a reference whose answer differs from the Nazm
program's. What is accurate now: **one program, one host, one C compiler**, recorded in
`bench/baseline-linux-aarch64.json` as the `reference-c` stage. Nothing has been measured
against Rust, Zig or Go, and one sieve is not a language comparison. The claims in the
second half of this file remain targets.

This file exists so that claims are written down *before* benchmarks are chosen, which
is the only order in which a benchmark can falsify anything.

**Every measured section is filed (N92).** `bench/claims.toml` names each section below whose heading
says *measured* or *frozen* as **reproducible** — and the command that regenerates it — **dated**, a
record of the tree on its date and not a claim about this one, or **unreproduced**, a current claim
no command regenerates yet. `cargo xtask check` refuses a section the register does not file.

---

## The measurements

`cargo xtask bench` times six programs in `bench/programs/` plus the compiler's own
source, through five stages each — six where an external reference exists (`reference-c`,
`reference-python`), and a seventh program, `floor.nz`, exists to measure the process floor
rather than the language. Seven runs after one discarded warm-up; the median is
reported, and one baseline file per host holds the full record.

| | |
| --- | --- |
| Machine | Darwin arm64, 10 CPUs |
| Toolchain | rustc 1.98.1, Apple clang 21.0.0 |
| Baseline commit | `8ec8729`, clean tree |
| Not controlled | thermal state, other processes, CPU frequency scaling, address-space layout |

> **`bench/baseline.json` (Darwin) is stale and has not been re-recorded.** Two things
> changed under it: a failure now leaves a compiled function through an explicit exit, so
> the emitter writes a check after every call; and the compiler benchmark's input changed
> from a four-file concatenation to the real five-file source with its imports resolved.
> Re-recording it means running generated programs on the host, which the resource
> contract forbids, so it stays as it is and is **not** a valid comparison until someone
> re-records it on a Darwin machine. `bench/baseline-linux-aarch64.json` *has* been
> re-recorded, inside the contained runner, and is current.

### What the emitter revision cost

Measured rather than estimated, because the number is large enough to matter:

| | before | after |
| --- | ---: | ---: |
| `strings/build-O0` (unchanged program) | 38.8 ms | 39.1 ms |
| `strings/build-O2` (unchanged program) | 49.1 ms | 49.7 ms |
| `compiler/check` (no emission) | 12.4 ms | 12.5 ms |
| `compiler/build-O0` | 200.1 ms | 468.7 ms |

An unchanged program costs **under 1%**. The compiler's own build is 2.4×, and the two
causes — a different emitter and a different input — are separated by measuring all four
combinations rather than by assuming the split follows the line count. The *before* row is
`crates/nazm-lir/src/emit.rs` and `ir.rs` restored to `cea9158^`, with the rest of the tree
left alone; every cell was measured in one session, on one machine, inside the runner,
three runs each:

| median of 3 | baseline-era input, 3,561 lines | current input, 4,501 lines |
| --- | ---: | ---: |
| emitter before this change | **190 ms** | **247 ms** |
| emitter after it | **380 ms** | **475 ms** |

The emitter revision costs **2.00× on the old input and 1.92× on the new one**; the input
change costs **1.30× with the old emitter and 1.25× with the new one**. The two are
consistent across both rows and both columns, which is what makes *this* decomposition a
measurement rather than an apportionment. The 190 ms cell also corroborates the recorded
baseline's 200.1 ms for the same combination.

**What it does not decompose.** Three commits touched those two files between the rows —
`cea9158` (the failure protocol), `eefac34` (`chan_recv`'s allocation failure) and
`ada3ae2` (branching a failed call straight to the function exit) — 241 insertions against
15 deletions. So the 2.00× is the **emitter revision's overall effect**, not the isolated
cost of the failure check. Splitting it further would need a build with only `cea9158`
reverted, and that has not been measured; claiming the whole figure for the failure
protocol would repeat, one level down, the error corrected below.

An earlier draft of this section attributed 1.22× to the input because the line count had
risen 22%. That was a guess dressed as an attribution — line count is not compile time,
and the measured figure is 1.25–1.30×. It is recorded here because the number happening to
land near the guess is exactly what would have kept the guess from being noticed.

The failure protocol is the largest part of that revision and the part with a cost model:
the check is written once per call site, so the cost tracks how call-dense a program is
rather than how long it is. The compiler has about sixteen hundred call sites; the
benchmark programs have a handful each, which is why they moved under 1%. That explains
why the revision should be expensive here and cheap there — it is not a measurement of the
check on its own.

Of the 503 ms measured before the block reduction below, **457 ms was clang** and about
46 ms was Nazm's own emission — so this is IR volume reaching the assembler, not the
emitter being slow. Branching a failed call straight to the function's exit, rather than
through a block that only forwards to it, removed 1,564 basic blocks of 9,310 and about
28 ms. The remainder is the price of reporting a failure only once every task in scope has
been joined, and it was paid deliberately.

**The comparison unit is two runs on one machine minutes apart.** `cargo xtask bench
--check` refuses to compare across hosts rather than producing a percentage that means
nothing.

### The regression threshold, and the noise floor under it

A change counts as a regression when the median is **both more than 25% and more than
5 ms slower** than the baseline. The absolute bar is not a way of being lenient; it is
there because a ratio is the wrong test near zero, and the first `--check` run proved
it by reporting `arith/check` at 3.3 → 5.8 ms as a regression on a code path nothing
had touched. Timing the same command fifteen times in one burst gives a spread of 1.13×
to 1.34× on anything in the three-to-eight millisecond range; across bursts minutes
apart it is wider, because process start-up and filesystem cache state are most of what
is being timed.

The consequence, stated rather than left to be discovered: **every measurement under
about fifteen milliseconds is below this method's noise floor**. Those numbers are
recorded and not gated. Measuring them properly needs a harness that does not pay
process start-up per sample, and this one does.

### Verifying that the work is real

Two things can make a benchmark number meaningless, and both were checked rather than
assumed.

**The compiled form might have been folded away.** None of these programs reads external
input, so an optimiser is entitled to compute the answer at compile time and leave a
loop that does nothing. Checked by scaling the input and seeing whether the time
scales — `calls` at 1M, 4M and 16M iterations, at `-O2`, with the process floor
subtracted:

| iterations | wall | minus the floor |
| ---: | ---: | ---: |
| 1 000 000 | 3.80 ms | 0.92 ms |
| 4 000 000 | 6.03 ms | 3.15 ms |
| 16 000 000 | 13.41 ms | 10.53 ms |

Four times the work takes about 3.4× and 3.3× the time. That is linear within the
noise, so the loop runs.

**The two implementations might not be doing the same thing.** Every program states its
answer in a `.expected` file beside it, and `cargo xtask bench` runs both forms and
compares before it times anything. A program whose implementations disagree, or which
has no recorded answer, is refused rather than measured.

**Everything below includes process start-up.** `floor.nz` is an empty program and
measures that cost alone: about **2.9 ms**. It is not subtracted from the table — the
numbers are wall time of a whole process, which is the thing a person waits for — but
it is measured every run so it can be.

### Interpreter against native

Median milliseconds, after the optimisation pass below.

| Program | `nazm run` | native `-O2` | ratio |
| --- | ---: | ---: | ---: |
| `arith` — 3M iterations of checked arithmetic | 423.3 | 8.2 | 52× |
| `calls` — 1M iterations through two small functions | 647.3 | 4.8 | 135× |
| `sieve` — primes below 400 000 | 294.2 | 6.0 | 49× |
| `sequences` — 400 000 pushes, then a read/write pass | 228.0 | 4.9 | 47× |
| `strings` — 60 000 parts through one `str_join` | 17.5 | 6.8 | 2.6× |
| `channels` — 50 000 hand-offs over a capacity-1 channel | 254.0 | 223.3 | 1.1× |

Three of these are worth saying out loud because they are the ones that could be
misread:

- **`strings` is 2.6×, not 50×.** Both implementations spend their time in the
  allocator, so compiling the surrounding loop buys little. A speed claim drawn from
  `arith` and applied to string-building work would be wrong by a factor of twenty.
- **`channels` is 1.1×.** 223 ms for 50 000 hand-offs is about **4.5 µs per message**,
  and both implementations are dominated by the cost of waking a thread rather than by
  anything the compiler emits. The structured-concurrency model is usable for
  coarse-grained work and is **not** suitable for fine-grained message passing; nothing
  here claims otherwise, and no scheduler work has been done.
- **`calls` is 135×, and that ratio is the least useful number here.** The interpreter
  builds an environment frame per call and the native code does not, so the gap is
  real — but 4.8 ms of native wall time is about 1.9 ms of work on a 2.9 ms floor, so
  the ratio is as much a statement about process start-up as about the compiler. Every
  native figure in the table has the same shape; `arith`, with roughly 4.8 ms of work,
  is the one where the measurement is mostly the program.

### Compile time

| | check | build `-O0` | build `-O2` |
| --- | ---: | ---: | ---: |
| Any one benchmark program | 2.8 – 4.4 ms | 59 – 62 ms | 65 – 78 ms |
| The compiler's own source (3 500 lines then; **4,647** now, so this row is not comparable to a current run) | 8.2 ms | 198.6 ms | — |

**Nazm's own front end is not what a `nazm build` waits for.** Checking the whole
self-hosting compiler takes 8 ms; building a four-line program takes 60. The difference
is `clang` assembling and linking, which is a fixed cost this compiler pays per
invocation and has done nothing about. That is the honest answer to "is it fast to
compile": the part written here is fast, and it is a small part of the wall clock.

### Incremental semantic checking — measured 2026-09-22, and smaller than it sounds

N4 lets `nazm check` skip checking the bodies of a module whose semantic inputs are
unchanged. Measured on the largest module graph this repository has — the compiler written
in Nazm, five modules and 5,041 lines — with the release binary, medians of seven runs,
Darwin arm64. **These are within-host comparisons taken minutes apart, which is the only
kind this method supports**; they are not comparable to `bench/baseline-linux-aarch64.json`
and no cross-host claim is made.

| | wall clock | modules checked | reused | entries written |
| --- | ---: | ---: | ---: | ---: |
| `--no-cache` | 40.5 ms | 5 | 0 | 0 |
| cold, store empty | **64.8 ms** | 5 | 0 | 5 |
| warm, nothing changed | 38.9 ms | 0 | 5 | 0 |
| a private definition added to `lex.nz` | 39.0 ms | 1 | 4 | 1 |
| an exported definition added to `lex.nz` | 39.3 ms | 4 | 1 | 4 |

**The reuse decisions are exactly right and the time saved is about a millisecond.** That
is the finding, and it is stated first because the opposite is what a reader expects from a
cache.

The reason is arithmetic rather than a defect. A `nazm check` of a one-line program takes
**31.7 ms** on this machine — process start, dynamic linking, and the interpreter-owned
thread `spec.md` requires. So the whole of this graph's *work* is about 8.8 ms, and what
N4 reuses is the body-checking stage of it:

| | |
| --- | ---: |
| process floor | 31.7 ms |
| work, `--no-cache` | 8.8 ms |
| work, warm | 7.2 ms |
| **saved** | **1.6 ms — 18% of the work, 3.9% of the wall clock** |

Fifteen runs each, twice, put the minima at 39.8/39.9 ms disabled and 38.8/38.8 ms warm,
so the ordering is stable; the magnitude is near this method's noise floor and is reported
as an order of magnitude, not a figure.

**The first run is slower, by 24 ms.** Publishing five entries costs an `fsync` each.
That is the price of a `rename` that cannot expose a half-written file, and it is paid once
per changed module rather than per run — but a build that checks once and never again is
worse off, and saying so is more useful than averaging it away.

**What this says about the next lever.** Parsing and declaring every module happens on
every run and is *most* of the 8.8 ms; body checking is the minority. Making reuse pay
would mean reusing the front of the pipeline too, which needs either an incremental parse
over a lossless CST or a second cache keyed on source alone. Both are real milestones, and
neither is what N4 built. `capability-matrix.md` area 2a states the bound rather than the
hope.

### What a consumer of an interface does not have to read

Not a token measurement: bytes, and no tokenizer has been run. For the same five modules,
what each one's implementation weighs against what its published interface weighs — the
schema was `nazm.interface/1` when this was measured, `/2` since N9 and `/3` since N10, each
of which added definitions — records, then enums — that move these numbers for a module
exporting one:

| | source | interface |
| --- | ---: | ---: |
| `lex.nz` | 9,921 B | 3,344 B |
| `parse.nz` | 40,538 B | 2,090 B |
| `analyse.nz` | 45,536 B | 2,474 B |
| `module.nz` | 11,034 B | 468 B |
| `emit.nz` | 129,467 B | 124 B |
| **total** | **236,496 B** | **8,500 B** |

A consumer that needs only what these modules *offer* reads **3.6%** of what a consumer
that reads their implementations does. The ratio tracks how much of a module is exported
rather than how large it is — `emit.nz` is the biggest file in the tree and exports
nothing, so its interface is 124 bytes. Call this **context reduction**; converting it to
a token claim would need a tokenizer and a stated model, and neither has been run.

### Separate code generation — measured 2026-09-22, and it costs

N5 gives each Nazm module its own LLVM module and object, and links them. Nothing is
reused, so every artefact is regenerated on every build: this is an architecture change,
and the numbers are what it cost. Medians of five, Darwin arm64, against a worktree at the
commit immediately before N5 (`0bf58be`). Within-host, minutes apart, and not comparable to
`bench/baseline-linux-aarch64.json`.

| | before | after | |
| --- | ---: | ---: | --- |
| `sieve.nz` (1 module) build `-O0` | 121.7 ms | **249.6 ms** | +105% |
| `sieve.nz` build `-O2` | 138.1 ms | 267.3 ms | +94% |
| compiler (5 modules) build `-O0` | 335.7 ms | **658.2 ms** | +96% |
| compiler build `-O2` | 1670.8 ms | 1705.8 ms | **+2%** |
| `sieve` executable `-O2` | 50,440 B | 50,552 B | +112 B |
| compiler executable `-O2` | 615,080 B | **554,648 B** | **−10%** |

**The cost is `clang` processes, not code generation.** Timing each step of the five-module
build at `-O0` separately:

| artefact | IR | `clang -c` |
| --- | ---: | ---: |
| `m0` (`emit.nz`) | 1,556,038 B | 191.3 ms |
| `m1` (`analyse.nz`) | 390,149 B | 114.0 ms |
| `m2` (`parse.nz`) | 298,514 B | 106.1 ms |
| `m3` (`module.nz`) | 65,446 B | 85.4 ms |
| `m4` (`lex.nz`) | 75,867 B | 86.3 ms |
| runtime | 8,100 B | 80.5 ms |
| entry | 2,474 B | **79.4 ms** |
| link | | 91.3 ms |

The entry artefact is 2.4 kilobytes of IR and takes 79 ms, so **about 79 ms of each of the
eight invocations is process startup** — roughly 630 ms of the 658 ms build. The marginal
cost of actually generating code is 5–112 ms per artefact. At `-O2` on a real program that
overhead is 2% of the total, because optimisation dominates.

That is also the cost a cache removes: an unchanged module's `clang -c` does not run at
all. N5 does not build one, and `capability-matrix.md` does not claim one.

**The executable got 10% smaller at `-O2`, and that is the same fact from the other side.**
Per-module objects mean LLVM cannot inline across a module boundary, so less code is
duplicated into callers — and less is specialised. Measured against a possible runtime
regression: eleven runs each, twice, put `sieve` at 35.9/35.5 ms minimum before and
36.9/36.6 ms after, with overlapping medians. **About a millisecond on thirty-six, at the
edge of what this method resolves** — reported rather than dismissed, and not called a
regression on this evidence. Recovering cross-module inlining is what LTO is for; N5
establishes the boundary and adds none, because adding it to recover a number would hide
whether the boundary was affordable.

### Native object reuse — measured 2026-09-22, and it pays for the section above

N6 keys each emitted LLVM unit's object on the bytes handed to the object compiler, that
compiler's identity and the configuration it resolves, and links the recorded object instead
of compiling again. The workload is the same five-module compiler, on the same host, with
the same method: medians of five runs, and **the cache state each row names is
re-established before every one of those runs** — a row that cleared the store once and then
timed four warm builds would be reporting a number nobody experiences.

| | wall | units / compiled / reused |
| --- | ---: | --- |
| `--no-cache` clean, `-O0` | 665.4 ms | 7 / 7 / 0 |
| cold store, `-O0` | 730.7 ms | 7 / 7 / 0 |
| **warm unchanged, `-O0`** | **157.6 ms** | 7 / 0 / 7 |
| private body edit, `-O0` | 198.5 ms | 7 / 1 / 6 |
| called export's body edit, `-O0` | 211.2 ms | 7 / 1 / 6 |
| an export nobody calls, `-O0` | 217.7 ms | 7 / 1 / 6 |
| `--no-cache` clean, `-O2` | 1693.0 ms | 7 / 7 / 0 |
| cold store, `-O2` | 1755.4 ms | 7 / 7 / 0 |
| **warm unchanged, `-O2`** | **157.6 ms** | 7 / 0 / 7 |
| private body edit, `-O2` | 255.7 ms | 7 / 1 / 6 |
| called export's body edit, `-O2` | 259.1 ms | 7 / 1 / 6 |
| an export nobody calls, `-O2` | 257.3 ms | 7 / 1 / 6 |

**The three edits are indistinguishable, and that is the result.** A private body, the body
of an export every other module calls, and an export nobody calls all cost one unit of
seven. Nothing in the compiler says so; it follows from keying on the emitted bytes, which
N5 measured to contain a dependency only as a `declare` and a `call`.

**Warm builds are the same at both optimisation levels** — 157.6 ms — because no code is
generated in either. The `-O2` speedup is larger only because the work avoided was.

**The cold build pays about 65 ms**, at both levels: fingerprinting seven units, writing
seven entries and `fsync`ing each. That is 9.8% at `-O0` and 3.7% at `-O2`, and it is
reported rather than optimised away, because the durability is what makes a half-written
entry impossible.

**What is left in a warm build.** Two external processes, against eight with the cache off:

| | |
| --- | ---: |
| `nazm`'s own process, measured on a one-line program | ~36 ms |
| `clang -###`, the probe that reads the resolved configuration | 60.0 ms |
| the link, 7 objects | 89.1 ms |
| everything else — parse, check, admit, lower, emit, hash, look up | the remainder |

Those three do not sum to 157.6 ms; measured standalone from a shell each pays a spawn the
build does not, so they are an ordering rather than an addition. What they do establish is
that **the front end is not the cost** — `nazm check --no-cache` on all five modules is
45.0 ms, of which 36 ms is the process starting.

**Why the backend is identified by its version report and not by its bytes.** Hashing the
driver would be stronger and was measured: `/usr/bin/clang` on this host is a 200 KB shim in
front of a 124 MB executable, so it identifies the wrong file; reading the right one costs
146 ms and digesting it 61 ms. Two hundred milliseconds to protect a 158 ms build is not a
trade, and the limit that leaves — a toolchain replaced in place without changing what it
calls itself — is written down in `architecture.md` §7.6 rather than papered over.

**Store size.** 852 KiB in seven entries at `-O0`, 596 KiB at `-O2`; the largest entry is
562 KB, which is `emit.nz`, and the smallest is 1.6 KB, which is the entry wrapper. Nothing
is evicted. For a project that builds at several optimisation levels and edits often the
store grows without bound until someone deletes it, which is an operational limitation and
not a plan.

### Reclamation — measured 2026-09-22, and the instrument matters

N7 made `Ints` and `Strs` storage reclaimable. Two instruments, because they answer
different questions and each is misleading about the other's.

**Peak resident memory** answers *does this workload still grow*. Medians are not used
here: peak is a maximum, and a maximum over repeated runs of a deterministic program does
not move. Darwin arm64, `-O2`, against the commit before N7.

| Workload | Live set | Before | After |
| --- | --- | ---: | ---: |
| 5,000 short-lived sequences | ~400 B | 4.38 MiB | **1.78 MiB** |
| 20,000 | ~400 B | 12.28 MiB | **1.88 MiB** |
| 80,000 | ~400 B | 43.52 MiB | **1.86 MiB** |
| one 2,000,000-element sequence | 16 MiB | 19.08 MiB | 19.08 MiB |
| string-heavy loop, no sequences | grows | 23.77 MiB | 23.78 MiB |
| the self-hosted compiler on `emit.nz` | — | 46.81 MiB | 42.59 MiB |

The first three rows are the result. Before, memory tracked **work done** — 1 : 3.9 : 15.6
against iteration ratios of 1 : 4 : 16. After, it is flat, and the floor is an empty
program's 1.69 MiB. The next two rows are the control: a sequence that is genuinely live
is unchanged, and a workload whose allocation is `Str` is unchanged, which is what
reclaiming exactly one kind of value should look like.

The compiler's 9% is the honest one. Its memory is mostly `Str` bytes — it builds 2.15 MB
of output by concatenation — and `Str` is outside this slice by the argument in
`architecture.md` §7.7. A number that had moved further would have meant something else was
going on.

**Allocation and reclamation counts** answer *was this value reclaimed*, which peak
resident memory cannot: `free` returns storage to the allocator, not to the operating
system, so a program can reclaim everything and show no change at all. That is not a
hypothetical — it is why the first measurement of this work appeared to show nothing until
the counters existed. Both implementations report the same three numbers under
`NAZM_MEMORY_REPORT`, and `crates/nazm-cli/tests/memory.rs` compares them case by case.

**Runtime cost.** The traffic is at bindings, not at calls: passing a sequence to a
function emits no instruction, which is rule 2 of the constitution turned into a number.
`compiler/*.nz` creates 176 sequences and aliases **zero** of them with a `let`, so the
self-hosted compiler pays for one retain per sequence returned — it returns one — and one
release per binding at each of three exit edges. The bootstrap is unchanged at
`e5779c70…`, and the contained suite is 823 tests against 806.

**What is not claimed.** Peak memory bounded by live data for a whole program. `Str` and
`Chan` storage is still not reclaimed, so the string-heavy row above still grows without
bound, and `capability-matrix.md` area 4 states the scope per type rather than as one word.

*The last paragraph was true until N8, below, which is the same day. The rest of this
section is unchanged and its numbers are what N8 was measured against.*

### Strings and channels — measured 2026-09-22, and the incident's shape is gone

N8 made `Str` and `Chan` storage reclaimable, which completes the current type universe.
Same two instruments, same reason: peak resident memory answers *does this workload still
grow*, and the runtime counters answer *was this value reclaimed*, which peak memory cannot.
Darwin arm64, `-O2`, against the commit before N8. Peak is a maximum over a deterministic
program, so no median is taken.

| Workload | Live set | Before | After |
| --- | --- | ---: | ---: |
| 5,000 temporary heap strings | one string | 1.88 MiB | **1.73 MiB** |
| 20,000 | one string | 2.33 MiB | **1.77 MiB** |
| 80,000 | one string | 4.17 MiB | **1.77 MiB** |
| accumulator loop, 2,000 `str_concat` | 4 KB | 6.28 MiB | **2.02 MiB** |
| accumulator loop, 8,000 `str_concat` | 16 KB | **70.66 MiB** | **2.23 MiB** |
| 200 short-lived channels | one | 1.83 MiB | **1.80 MiB** |
| 2,000 short-lived channels | one | 2.38 MiB | **1.80 MiB** |
| 64 channels of capacity 256 | one | 1.88 MiB | **1.75 MiB** |
| 5,000 / 20,000 / 80,000 short-lived **sequences** | ~400 B | 1.72 / 1.77 / 1.77 MiB | 1.73 / 1.75 / 1.77 MiB |
| one 2,000,000-element sequence, genuinely live | 16 MiB | 19.06 MiB | 19.06 MiB |
| 20,000 values through one channel | one | 1.97 MiB | 1.95 MiB |
| empty program | — | 1.70 MiB | 1.69 MiB |

The fifth row is the one this work was for. That shape — `str_concat` in a loop, small live
result — is what took the machine down on 2026-09-21 and what `bootstrap.md` §1 is about;
at 8,000 iterations it is **31× smaller**, and what remains is the live string plus the
floor. The three sequence rows are the N7 regression check: unchanged, which is what
reclaiming two more kinds of value should do to the first. The genuinely live sequence, the
channel handoff and the empty program are the controls — memory that is *in use* does not
move, and neither does the floor.

**`str_concat` in a loop is still quadratic in time.** Nothing here changes that, and
`str_join` is still one pass and one allocation. What changed is that getting it wrong now
costs time rather than the machine.

### Records — measured 2026-09-23, and the cost is the fields'

N9 added user-defined records. A record allocates nothing of its own, so the question is
whether the *composition* costs anything: whether reading a field is slower than reading a
binding, and whether copying a record is slower than copying what it holds.

Median of five, `-O2`, Darwin arm64. Each loop runs three million times except the two
marked, which run one million.

| Workload | Without a record | With one | |
| --- | ---: | ---: | --- |
| two `Int`s built and read | 34 ms | **34 ms** | not measurable |
| a record inside a record, three fields read | — | **36 ms** | +2 ms over the flat case |
| three million field replacements | — | **32 ms** | |
| copying a `Str` twice, one million times | 55 ms | **54 ms** | not measurable |
| a cross-module call returning two values | 43 ms | **40 ms** | one call instead of two |

The last row is the shape `compiler/emit.nz` actually adopted: `line_of` and `column_of`
were two functions because a function returns one value, and `Place { line, column }` is
one. The measured win is small and the reason it exists is not — the second scan ran
*backwards* over the same bytes.

At `-O0`, where the generated retain and release helpers are real calls rather than
inlined, the cost appears and is still small:

| Workload | Without | With | |
| --- | ---: | ---: | --- |
| two `Int`s built and read | 39 ms | 41 ms | +2 ms over three million |
| a record inside a record | — | 49 ms | +10 ms; two aggregates per iteration |
| copying a `Str` twice | 55 ms | 56 ms | +1 ms over one million |

**Peak resident memory**, same platform, `-O2`:

| Workload | Live set | Peak |
| --- | --- | ---: |
| 80,000 short-lived records of two heap strings | one record | **1.72 MiB** |
| the same two strings, no record | one string | 1.73 MiB |
| 80,000 temporary strings — the N8 control | one string | 1.77 MiB |
| 80,000 short-lived sequences — the N7 control | ~400 B | 1.78 MiB |
| 2,000 short-lived channels — the N8 control | one | 1.75 MiB |
| empty program | — | 1.69 MiB |

The first two rows are the claim: a record holding heap strings costs what the strings
cost. The next three are the controls, and they are unmoved — adding a composite type did
not disturb the reclamation of the types it composes.

**Executable size.** A program using a record whose fields own nothing is **byte-identical**
in size to the same program written without one (50,696 bytes), because no helper is
generated. One whose fields own something costs **+96 bytes** — the retain and release
helpers, once each, however many times the record is copied.

**The compiler itself**, Darwin arm64 host: `nazm check compiler/emit.nz` 42 ms,
`nazm build … --opt-level 0` 143 ms, peak 44.75 MiB.

Contained, Linux aarch64, on `compiler/emit.nz` — now 3,756 lines:

| | Peak | Wall |
| --- | ---: | ---: |
| the reference compiler | 112.94 MiB | 1.01 s |
| the compiler written in Nazm | **32.75 MiB** | 4.01 s |

N8 recorded 107.61 MiB and 24.86 MiB for the same pair, **on a 3,221-line file**, so these
are not a controlled comparison and are not presented as one. The reference compiler's
figure moved about as much as the input did; the self-hosted one moved more, and the reason
is visible rather than mysterious — its node arena gained two columns and it now carries a
record table of its own. What is being claimed here is only that neither grew unexpectedly,
and that both still fit the 4,096 MiB the runbook allows them.

### Enums — measured 2026-09-23, and the cost is a branch and some space

N10 added closed sum types. An enum allocates nothing of its own either, so there are two
questions: what a value **costs in space**, because the representation is not a union; and
what selecting on one **costs in time**, because copy and release now branch.

Median of five, extremes dropped, `-O2`, Darwin arm64. The process floor on this machine is
**6.5 ms**, and a row at or under it is not a measurement.

**Space, computed by LLVM's own layout** for the types the compiler emits. The right-hand
column is what an ideal tagged union would be — the tag plus the largest payload — and the
gap is the cost of one slot per variant:

| Enum | Ours | Ideal union | |
| --- | ---: | ---: | --- |
| `{ A, B, C(n: Int) }` | 16 | 16 | zero-payload variants are size 0 |
| `{ Empty, Text(value: Str) }` | 32 | 32 | one owning variant costs nothing extra |
| `{ A(v: Str), B(v: Str), C(v: Str) }` | **80** | 32 | 2.5× |
| `{ Nothing, Rec(r: Big), Small(n: Int), Wide(a: Str, b: Str) }` | **120** | 64 | 1.9× |
| the record `Big { a: Str, b: Str, c: Int }`, for scale | 56 | 56 | |

**So the waste is exactly proportional to how many variants carry a payload**, and it is
nothing at all when one does. `architecture.md` §7.11 says why this form was chosen over a
sized payload area — an arithmetic mistake in the second is a buffer overflow rather than a
compile error — and `spec.md` promises nothing about an enum's size, so it can change.

**Time**, `-O2`:

| Workload | Without an enum | With one | |
| --- | ---: | ---: | --- |
| 30M selections on a tag | 26.3 ms (an `Int` and an `if`) | **26.2 ms** | not measurable |
| 3M of the same | 5.4 ms | 5.2 ms | both under the floor |
| 1M × build, copy twice, read a `Str` | 71.5 ms | **81.4 ms** | +10 ns per round |
| 1M of the same over a record payload | 71.5 ms | **81.5 ms** | +10 ns per round |
| 3M cross-module calls | 15.6 ms (two `Int` calls) | **11.9 ms** | one call instead of two |

A scalar enum costs nothing a hand-rolled integer tag does not. An enum that **owns**
something costs about ten nanoseconds a round more than the payload alone: a branch on the
discriminant, and a larger aggregate to move. The last row is the same shape records
produced and for the same reason — returning one value instead of making two calls.

At `-O0`, where the generated helpers are real calls rather than inlined, the cost appears
and is the branch:

| Workload | Without | With | |
| --- | ---: | ---: | --- |
| 3M selections on a tag | 19.7 ms | 23.3 ms | +1.2 ns per round |
| 1M × copy a `Str` twice | 78.6 ms | 104.6 ms | +26 ns per round |
| 1M of the same over a record payload | 83.2 ms | 117.9 ms | +35 ns per round |

**Peak resident memory**, `-O2`:

| Workload | Live set | Peak |
| --- | --- | ---: |
| 80,000 short-lived enums of two heap strings | one value | **1.73 MiB** |
| 80,000 short-lived records of the same two strings | one record | 1.72 MiB |
| empty program | — | 1.67 MiB |

That is the scaling claim: a value holding heap strings costs what the strings cost, and an
enum costs what the same record does. The count of live backings does not grow with the
number of values ever built.

**Executable size**, `-O0`, where the helpers survive. An enum whose payloads own nothing is
**byte-identical** to the same program written with an integer tag and an `if` (51,480
bytes both). One that owns something costs **+144 bytes** over the same program without it,
against a record's +120 — the difference is the `switch` the enum's two helpers carry.

**The compiler itself**, Darwin arm64 host, release binary, on a `compiler/emit.nz` that
grew from 3,756 lines to 4,276 (and to 4,359 with what a `break` gives back): `nazm check --no-cache` 10 ms, peak 12.6 MiB; `nazm build
--no-cache --opt-level 0` 720 ms, peak 57.7 MiB, and 120 ms with a warm object cache. These
are not comparable with N8's or N9's figures for the same command — different binary and
different cache state — and are recorded as a baseline rather than as a delta.

### Generics and `Vec[T]` — measured 2026-09-23, and the cost is the instances

N11 added parametric generics, monomorphised by `nazm build`, and one generic container.
Measured **contained, Linux aarch64** (`nazm-contained:1.98.1`, one CPU), release compiler,
median of five by a nanosecond clock; these are not comparable with the Darwin rows above,
and the process floor here is about **1.3 ms**. The programs are `target/n11/perf/gen.py`.

**`Vec[Int]` against `Ints`, `Vec[Str]` against `Strs`** — 3M push, get-and-set and pop of
`Int`s; 1M of the same over heap strings, each set taking another element's string:

| Workload | `Ints` / `Strs` | `Vec[T]` | |
| --- | ---: | ---: | --- |
| 3M `Int`s, `-O2` | 19.5 ms, 24.0 MiB | **19.4 ms**, 24.7 MiB | the same code |
| 3M `Int`s, `-O0` | 60.5 ms | 59.1 ms | |
| 1M strings, `-O2` | 156.2 ms, 69.7 MiB | **151.3 ms**, 70.4 MiB | within noise |
| 1M strings, `-O0` | 159.6 ms | 162.6 ms | |

A `Vec[T]` is the sequence runtime with the element's layout, and it costs what the
sequence it generalises costs. The stride is asked of LLVM, and at `-O2` it folds.

**Peak resident memory, short-lived containers against a constant live set**, `-O2`:

| Workload, per iteration | 5,000 | 20,000 | 80,000 |
| --- | ---: | ---: | ---: |
| a `Vec[Str]` of two heap strings | 1.17 MiB | 1.17 MiB | 1.17 MiB |
| a `Vec[Row]`, `Row { name: Str, n: Int, tags: Ints }` | 1.17 MiB | 1.17 MiB | 1.17 MiB |
| a `Vec[Tok]` of a string, an `Int` and a zero-payload variant | 1.17 MiB | 1.17 MiB | 1.17 MiB |
| a `Vec[Vec[Str]]` holding one inner vector | 1.17 MiB | 1.17 MiB | 1.17 MiB |
| empty program | 1.16 MiB | | |

Every row reports `live=0` for sequences and strings. What a program ever built does not
reach its peak; what it holds does.

**Enum pressure** — the first workload where an enum's size is multiplied. 200,001 tokens
of `enum Tok { Word(text: Str), Num(v: Int), Punct(c: Int), End }` in a `Vec[Tok]`, against
the same tokens as three parallel arrays (`Ints` kind, `Ints` number, `Strs` text), built
and then read by a `match`:

| | parallel arrays | `Vec[Tok]` | |
| --- | ---: | ---: | --- |
| bytes per token | 40 (8 + 8 + 24) | **48** (tag 8, `Num` 8, `Punct` 8, `Word` 24, `End` 0) | +20% |
| peak RSS, `-O2` | 11.8 MiB | **14.0 MiB** | +18% |
| time, `-O2` | 12.3 ms | 12.5 ms | not measurable |

The slot-per-variant layout N10 chose costs 8 bytes a token here, a fifth; an ideal union
would be 32. `spec.md` promises nothing about the size, so a compact representation stays
possible — and is a separate milestone, not an N11 optimisation.

**Monomorphisation's growth** — one generic function, `twice[T]`, instantiated for 1, 10 and
100 distinct records:

| Instances | `nazm check` | cold build | warm build | instance units compiled cold / warm | IR | cache | executable |
| ---: | ---: | ---: | ---: | --- | ---: | ---: | ---: |
| 1 | 2.2 ms | 0.11 s | 0.04 s | 1 / **0** | 19 KB, 4 units | 12 KB | 72,496 B |
| 10 | 1.9 ms | 0.27 s | 0.04 s | 10 / **0** | 75 KB, 13 units | 41 KB | 74,360 B |
| 100 | 2.7 ms | 1.79 s | 0.05 s | 100 / **0** | 637 KB, 103 units | 324 KB | 93,008 B |

**Checking does not grow**: a generic body is checked once, however many instances there
are. **Code generation grows linearly**: about 6.2 KB of IR, 3.2 KB of cached object, 206
bytes of executable and 17 ms of cold build per instance, almost all of it one `clang -c`
each. A warm build compiles **no** instance, and the build report says so
(`native.instances.compiled = 0`). An instance symbol names its definition and its
arguments' canonical keys, which makes it long — 60 bytes for `twice[R7]` in a module named
`inst_10.nz` — and injective. No cross-instance deduplication, polymorphisation or LTO was
added; this is the measurement a later milestone would start from.

**The compiler itself**, same host: `nazm check --no-cache compiler/emit.nz` 45.5 ms, peak
20.5 MiB; `nazm build` cold 1.68 s, peak 119 MiB, warm **0.15 s**.

**The dogfood** — the Nazm-written compiler's diagnostics moved from four parallel arrays to
one `Vec[Diag]`. C1 compiling `compiler/emit.nz`, three runs each:

| | four arrays | `Vec[Diag]` |
| --- | ---: | ---: |
| source lines, `compiler/*.nz` | 11,885 | 11,877 |
| wall | 10.31–10.36 s | 10.22–10.27 s |
| peak RSS | 54.1–56.3 MiB | 51.7–52.3 MiB |
| emitted IR | 6,000,902 B | 5,974,992 B |
| C2 executable | 1,724,704 B | 1,724,800 B |

The same output, a little less IR and memory, and no claim about speed: 1% of wall time is
inside the noise of one run to the next. What the migration bought is the invariant — a code
cannot be pushed without its message — not a number.

### Typed errors — measured 2026-09-24, and `?` costs what the `match` it means costs

N12 added `Result`, `Option` and `?`. Measured **contained, Linux aarch64**
(`nazm-contained:1.98.1`, one CPU), release compiler, median of five by a nanosecond clock,
as for N11. The programs are `target/n12/perf/gen.py`; the raw output is
`target/n12/perf/results.txt`.

**Layout** — read off the emitted IR. An enum is one slot per variant (N10's choice), so a
`Result` carries both payloads:

| Type | bytes | an ideal tagged union | |
| --- | ---: | ---: | --- |
| `Result[Int, Int]` | 24 | 16 | tag 8, `Err` 8, `Ok` 8 |
| `Result[Str, Str]` | 56 | 32 | two 24-byte strings |
| `Result[Large, Small]`, a 72-byte record and an 8-byte one | 88 | 80 | the small variant's size is the overhead |
| `Result[Int, Vec[Diag]]` | 24 | 16 | a `Vec` is one pointer |
| `Option[Int]` | 16 | 16 | `None` is empty |
| `Option[Str]` | 32 | 32 | |
| `Option[Rec]`, a 32-byte record | 40 | 40 | |

`Option` costs nothing over a tagged union, because `None` has no payload; `Result` costs the
smaller variant. No niche is used anywhere — `Option[Str]` is not a null pointer — and none is
promised; a compact representation is a later milestone that can start from this table.

**Explicit `match` against `?`** — the same function spelled both ways, 20,000,000 calls,
each taking apart a `Result[Int, Oops]` from a leaf and returning its own:

| | `match` | `?` |
| --- | ---: | ---: |
| success, `-O2` | 21.3 ms | 21.3 ms |
| error, `-O2` | 19.4 ms | 19.2 ms |
| success, `-O0` | 284.2 ms | 288.7 ms |
| error, `-O0` | 353.0 ms | 350.0 ms |

**No difference**, which is the expected result: `?` lowers to the `match` (`architecture.md`
§7.13), and every gap above is inside run-to-run noise. At `-O0` a propagation is about 14 ns
of the loop; at `-O2` the leaf and the `match` fold.

**Propagation depth** — a static chain `f100 → f99 → … → f0`, each level `f(k-1)(…)? + 1`,
the top called 1,000,000 times:

| Depth | `nazm check` | `nazm build` | IR | executable | success, `-O0` | error, `-O0` |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1.5 ms | 72 ms | 23 KB | 71,648 B | 15.0 ms | 18.4 ms |
| 10 | 1.7 ms | 81 ms | 69 KB | 72,128 B | 80.5 ms | 92.5 ms |
| 100 | 3.2 ms | 135 ms | 537 KB | 77,088 B | 1,070 ms | 1,197 ms |

Linear throughout: about 5.1 KB of IR, 55 bytes of executable and 0.6 ms of build per level,
and 10–12 ns per level per call unoptimised. The chain is static, so the stack is the depth of
ordinary calls and nothing more; an error at depth 100 travels a hundred returns and costs a
little more than a success because each return releases the `Result` it took apart.

**Code per generic instance** — `pass[T, E](r: Result[T, E]) -> Result[T, E]` instantiated for
1, 10 and 50 records, once returning `r` and once written `let v = r?; Result[T, E].Ok(value: v)`:

| Instances | IR, plain | IR, with `?` | executable, plain | executable, with `?` |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 29 KB | 39 KB | 73,056 B | 73,072 B |
| 10 | 185 KB | 282 KB | 78,224 B | 78,456 B |
| 50 | 886 KB | 1,379 KB | 166,880 B | 233,608 B |

From 10 to 50 instances a plain instance costs 17.5 KB of IR and 2.2 KB of executable, one with
`?` 27.4 KB and 3.9 KB: the propagation's two blocks, its tag test and the error path's
release of the frame are duplicated in **every** instance, as monomorphisation duplicates
everything. No cross-instance deduplication was added. A warm rebuild of the 50-instance
program compiles **0** units and **0** instances (`native.instances.compiled = 0`).

**The dogfood** — the Nazm-written compiler's front end as one stage returning
`Result[Checked, Vec[Diag]]`, with `emit_program` beginning `check_program(…)?`. C1 (built by
the reference) compiling `compiler/emit.nz`, three runs each, against the same compiler with
the migration mechanically undone (`target/n12/dogfood/`):

| | before | after |
| --- | ---: | ---: |
| source lines, `compiler/*.nz` | 12,227 | 12,216 |
| `check.nz` / `emit.nz` / `analyse.nz` | 171 / 5,236 / 4,409 | **64** / 5,174 / 4,567 |
| front-end pipelines written out | 2 | **1** |
| drivers testing `vec_len(diags) > 0` to decide whether to continue | 2 | 1 (`check.nz`'s output) |
| driver lines threading the diagnostic sink, `check.nz` + `emit.nz`'s `main` | 12 + 12 | 4 + 0 (the four print it) |
| tables declared by `check.nz` | 57 | 7 |
| wall | 10.93–10.97 s | 11.04–11.09 s |
| peak RSS | 55.4–56.8 MiB | 54.6–55.4 MiB |
| emitted IR | 6,332,226 B | 6,360,949 B |
| C2 executable | 1,987,168 B | 1,987,712 B |
| C2 compiling itself | 10.97 s | 11.03 s |

What moved is the structure: the front end exists once, and `check.nz` lost two-thirds of its
lines. The cost is 0.45% more IR and about 1% more time — consistent across the runs, and too
small to attribute with one session's measurements; no speed claim is made in either
direction. The C2 and C3 of the migrated compiler emit identical IR.

### Value blocks and the first `Option` in the compiler — measured 2026-09-24

N12.1 made a block used as a value compile natively and moved one compiler table from a `-1`
sentinel to an `Option[Int]`. Measured **contained, Linux aarch64** (`nazm-contained:1.98.1`,
one CPU), release compiler, median of five, as for N12. Programs: `target/n121/perf/gen.py`;
raw output: `target/n121/perf/results.txt` and `target/n121/dogfood/results.txt`.

**One `match` arm written four ways**, 20,000,000 calls of a function that builds a
two-variant enum (an `Int` payload or a `Str` one) and takes it apart:

| arm | `-O2` | `-O0` | IR | `pick` in IR |
| --- | ---: | ---: | ---: | ---: |
| `=> n + 1` — a direct expression | 510.0 ms | 743.3 ms | 23,377 B | 129 lines |
| `=> { n + 1 }` — the same, as a block | 514.8 ms | 738.9 ms | 23,287 B | 129 lines |
| `=> { let m = n + 1; m }` — one local | 506.5 ms | 773.4 ms | 23,487 B | 135 lines |
| `=> { let t = s0; n + str_len(t) }` — an owning local | 847.1 ms | 1,053.4 ms | 24,804 B | 161 lines |

**A block costs nothing over the expression it contains**: the first two rows lower to the
same instructions, and every gap between them is noise. A local costs a store and a load at
`-O0` — about 1.5 ns a call — and nothing at `-O2`, where the slot is promoted. The owning
row does more work, not the same work more slowly: binding a `Str` local takes a reference
and the frame gives it back, and the arm calls `str_len`, so the extra ~17 ns a call is that
pair and that call. No claim is made that blocks are free in general: that is measured for
these shapes, and a block whose locals own something pays for what it owns.

**Arms per `match`** — an enum of N one-field variants and one `match` over it, each arm a
direct expression or a block with one local:

| N | IR, direct | IR, blocks | executable, direct / blocks | `nazm build` | `nazm check` |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 11,672 B | 11,744 B | 71,600 B / 71,600 B | 68 / 71 ms | 1.6 / 1.5 ms |
| 10 | 19,443 B | 20,391 B | 71,608 B / 71,600 B | 73 / 71 ms | 1.6 / 1.6 ms |
| 100 | 100,756 B | 110,935 B | 71,632 B / 71,632 B | 94 / 102 ms | 2.2 / 2.6 ms |

Linear: a block arm with a local costs about 100 bytes of IR more than the direct arm — the
local's store and load — and nothing in the executable at these sizes. No pathological
growth.

**The `Option` dogfood** — `record_owned` returning `Option[Int]` instead of `-1`. C1 (built
by the reference) compiling `compiler/emit.nz`, three runs each, the N12 script unchanged;
*before* is N12.1's compiler with the migration undone:

| | before | after |
| --- | ---: | ---: |
| guards testing a `record_owned` result for `>= 0` | 4 | **0** |
| sites taking a `record_owned` result apart | 4 `if`s | 4 `match`es and `applies_core_result` |
| `analyse.nz` lines / non-comment lines | 4,580 / 3,613 | 4,598 / 3,622 |
| wall | 11.03–11.11 s | 10.91–10.95 s |
| peak RSS | 53.4–55.5 MiB | 53.2–55.3 MiB |
| emitted IR | 6,366,359 B | 6,361,900 B |
| C2 executable | 1,987,872 B | 1,922,368 B |
| C2 compiling itself | 10.98 s | 10.94 s |

What moved is the meaning: "none" is a variant, so no comparison of a declaration with a
definition can see it. The code is 0.07% smaller in IR; the time and memory differences are
within one session's run-to-run spread, and no speed claim is made. The executable size
moves by one 64 KiB page between runs of unrelated compilers here — N12's own compiler,
measured in the same session, gave 1,922,176 B — so it is not attributed to the migration.
C2 and C3 of the migrated compiler emit identical IR.

### Derived equality — measured 2026-09-25, and at `-O2` it is the fields' comparisons

N13 made records, enums and their generic instances comparable, each through a helper the
emitter generates per compared type. Two questions: what a comparison costs against the
scalar comparisons it stands for, and what the helpers cost in code.

**Time.** Contained (Linux aarch64, 1 CPU), median of five, one comparison per iteration with
operands built from the loop counter so nothing is loop-invariant; 10M iterations at `-O0`,
30M at `-O2`. The rows are the programs in `target/n13/bench/` at the N13 commit.

| Workload | `-O0`, 10M | `-O2`, 30M |
| --- | ---: | ---: |
| `Int` baseline — `(i % 8) == ((i / 2) % 8)` | 56 ms | 14 ms |
| `Str` baseline — two literals chosen by parity | 157 ms | 176 ms |
| record `{ x, y: Int }`, equal a quarter of the time | 71 ms | 15 ms |
| record, unequal in the first field in layout order | 31 ms | 0 ms — folded |
| record, unequal in the last field | 60 ms | 14 ms |
| nested record (two records and an `Int`) | 94 ms | 14 ms |
| enum, different variants | 57 ms | 0 ms — folded |
| enum, same variant, payload compared | 78 ms | 15 ms |
| enum, same variant, payload always unequal | 38 ms | 0 ms — folded |
| `Option[Int]`, both `Some` | 78 ms | 14 ms |
| `Result[Int, Str]`, both `Ok` | 88 ms | 15 ms |

At `-O2` the helpers are inlined and a composite comparison costs what its field comparisons
cost: every row that compares is within a millisecond of the `Int` baseline over 30M, and
the rows LLVM can decide from the construction — different variants, a first field that
always differs — are folded away with the loop. **At `-O0`** the helper is a real call: about
**1.5 ns** per comparison over the baseline for a two-field record, 3.8 ns for the nested
one, 2.2 ns for an enum's tag and payload, and 3.2 ns for a `Result` — and less than the
baseline where the first comparison decides (the unequal-early record and different-variant
enum stop there). The `Str` rows are the existing `memcmp` path and are not changed by N13.
No zero-cost claim is made for `-O0`.

**Code.** One helper per compared record or enum per unit, generated only when a comparison
reaches it — a type nobody compares carries none — and one per instance: `Box[Int]` and
`Box[Str]` are two. A nested type's helper calls its fields' helpers (the nested row above
has two). Against the `Int` baseline program, the two-field record's helper adds 1,011 bytes
of unoptimised IR and 56 bytes of executable at `-O0`; the enum's adds 2,293 bytes of IR; a
`Result[Int, Str]`'s, which compares a `Str` arm too, 2,828. At `-O2` every executable is
within 24 bytes of the baseline's 72,928. **Across units** a helper is `internal` and
duplicated: a record compared in two modules is emitted once in each (measured: one helper
in each of the two units, none in the entry or runtime units). Nothing is exported, so no
symbol is promised.

**The dogfood** — the compiler's completion states as an enum, compared with `==` —
measured by the bootstrap of record before and after, contained:

| | before | after |
| --- | ---: | ---: |
| `analyse.nz` lines | 4,662 | 4,678 |
| C2 IR | 6,486,154 B | 6,488,724 B (+2,570, +0.04%) |
| C2 executable | 1,922,560 B | 1,922,496 B (−64) |
| C2 compiling `emit.nz`, median of 3 | 11.64 s, 54.2 MB peak | 11.65 s, 54.0 MB peak |
| C2 compiling `check.nz`, median of 3 | 3.30 s, 25.8 MB peak | 3.29 s, 25.8 MB peak |

Every difference is within noise; none is claimed. What changed is what a completion can be:
three variants rather than any `Int`, and "no arm yet" an `Option` rather than `-1`.

### Equality requirements — measured 2026-09-25, and the requirement itself costs nothing

N14 lets a generic function require equality of `T`. A requirement is a fact for the checker,
so the questions are what it costs to check and publish, and whether anything of it reaches
the program. Contained (Linux aarch64, 1 CPU), median of five; programs in
`target/n14/bench/` at the N14 commit.

**Checking**, release `nazm check --no-cache` on 200 generic functions each called once:
bounded and compared, 4 ms; the same 200 as concrete `Int` functions, 4 ms; unbounded, 4 ms;
200 refused calls, 5 ms. All at the process floor — no cost is measurable, and none is
claimed either way.

**The interface.** `pub fn same[T](…)` publishes 226 bytes; `pub fn same[T: Equality](…)`
250 — the 24 bytes of `"requires_equality":[0],`. Renaming `T` to `Value` gives identical bytes
and an identical `InterfaceHash`; adding the requirement moves it. A function that requires
nothing is written exactly as before the field existed.

**The program.** One comparison per iteration, operands built from the loop counter:

| Workload | `-O0`, 10M | `-O2`, 30M | exe `-O2` |
| --- | ---: | ---: | ---: |
| hand-written `same_int(a: Int, b: Int)` | 70 ms | **15 ms** | 72,936 B |
| unbounded generic call at `Int` (`keep[T]`) | 88 ms | 50 ms | 73,072 B |
| bounded `same[T: Equality]` at `Int` | 72 ms | 50 ms | 73,048 B |
| … at a two-field record | 82 ms | 50 ms | 73,096 B |
| … at an enum, same variant | 91 ms | 54 ms | 73,088 B |
| … at `Box[Int]` | 83 ms | 50 ms | 73,096 B |
| … at `Str` (the `memcmp` path) | 180 ms | 342 ms | 73,120 B |

**The requirement adds nothing**: a bounded instance runs as fast as an unbounded generic
call, and its IR body is the concrete function's instruction for instruction
(`a_requirement_leaves_no_trace_in_the_program`) — no dictionary, descriptor or test exists.
**What does cost is genericity, and it predates N14**: an instance is defined in a unit of its
own and is external to every caller (`architecture.md` §7.5), so at `-O2` the call is not
inlined and `same[Int]` costs 50 ms where an inlined `same_int` costs 15. That is recorded as
the cross-unit-inlining item in `roadmap.md`, not as a cost of requirements. The `Str` row is
slower at `-O2` than at `-O0` over three times the iterations for the same reason — the call
survives — and is not a regression of N14.

**Dogfood**: none. No compiler code uses a requirement, so the bootstrap's size and speed
moved only by the checker's own new code (`bootstrap.md`).

### The lossless syntax tree — measured 2026-09-25, and it doubles the parse

N15 builds a concrete tree on every parse, so parsing now keeps what it used to discard:
every byte of trivia, every punctuation token, and a node per construct. Measured in
process, because a parse is below process-launch noise: the committed pre-N15 parser
(`git show a129cae`'s `nazm-syntax`, abstract tree only) against the N15 parser on the same
text, release build, median of 30 parses after 3 warm-ups, heap from a counting allocator.
Contained, P1, nothing else running (`target/n15/bench`, not committed).

| Input | Bytes | Leaves / nodes | pre-N15 | N15 `parse_file` | N15 `parse_cst` | Peak heap, pre-N15 → N15 |
| --- | --- | --- | --- | --- | --- | --- |
| `compiler/*.nz`, concatenated | 606,088 | 136,056 / 56,847 | 14.3 ms | 28.9 ms (**2.0×**) | 29.0 ms | 15.8 MB → 29.2 MB (1.8×) |
| the same, every 40th token removed | 599,185 | 133,089 / 9,912 | 5.1 ms | 15.7 ms (3.1×) | 14.8 ms | 9.6 MB → 19.1 MB |
| `examples/sum.nz` | 550 | 197 / 70 | 13.5 µs | 36.2 µs | 34.4 µs | 15 KB → 38 KB |
| `library/core/prelude.nz` | 901 | 83 / 23 | 2.8 µs | 14.2 µs | 12.8 µs | 6 KB → 20 KB |

**What the numbers say.** On real code the tree costs about as much as the parse did before
it: 2.0× the time and 1.8× the peak heap, for a tree that holds 2.7 MB of a 606 KB source.
The malformed input is 3.1× because the pre-N15 parser did less work there, not because
recovery is slow: it abandoned every broken body, and N15 parses the rest of each. The two
small files show a fixed cost of about 10 µs — the builder and its interner — which is
invisible in any command but is most of their ratio. `parse_file`, which the compiler uses,
builds the tree and drops it; a parse that built only one tree would be a second path
through the grammar, which N15 does not have.

**Where it does not show.** Parsing is a small part of any command: the contained selfhost
suite, which parses the compiler written in Nazm many times over, took 42.8 s of test time
against 37.2 s at N14.1's final run (contained, P4T4, one run each): +15%, which is the tree's
cost where parsing is a large share of the work. The workspace suite took 150 s against
118 s, with 27 more tests in it. The release `nazm` binary grew from 2,312,000 to 2,397,984 bytes
(+3.7%), and the workspace gained ten locked crates, nine of them `cstree`'s: `lock_api`,
`parking_lot`, `parking_lot_core`, `rustc-hash`, `scopeguard`, `stable_deref_trait`,
`text-size`, `triomphe`, and `redox_syscall`, which is only resolved for that target.

One cost was removed after it was measured: the first version copied every token — each
identifier's and string's text — out of the lossless scan for the parser to read. Borrowing
them took the compiler's parse from 33.6 ms and 34.6 MB to the figures above.

### The language service — measured 2026-09-25, and it is fast enough without incremental reparse

`nazm lsp` re-analyses every open document in full on every change (`architecture.md`
§7.18). Whether that is acceptable is a latency question, measured rather than assumed: in
process against `nazm-service` for everything but startup, and against the real release
binary for startup. Release build, contained, P1 — one CPU — nothing else running; medians
(`target/n16/bench`, not committed).

| What | Small file (`examples/sum.nz`, 550 B) | The compiler written in Nazm (`compiler/emit.nz` and its imports, 12,543 lines) |
| --- | --- | --- |
| cold start: spawn to `initialize` response | 0.8 ms (10 runs) | — |
| cold open → diagnostics, new service | 0.3 ms | 76.8 ms (7) |
| warm edit → diagnostics, same process | 0.2 ms | 79.2 ms (7) |
| definition query | 7.5 µs | 1.86 ms |

And on the compiler: a syntax error in the middle of `emit.nz`, cold open → diagnostics,
77.4 ms, two diagnostics; a signature edit in `lex.nz` with both `lex.nz` and `emit.nz` open,
82.5 ms to both documents' diagnostics. Resident memory: 1.9 MB at start, 44.2 MB with the
compiler open, 46.3 MB after 10 edits and 46.3 MB after 100 — flat, with one analysis and
0.89 MB of source text retained whatever the edit count.

**What the numbers say.** A warm edit costs what a cold open does: nothing is reused
between versions except the process, and the process was never the cost — startup is under
a millisecond. On the largest program there is, an edit is answered in about 80 ms on one
CPU; on anything a person edits by hand it is below a millisecond, which is below the noise
of any editor's round trip and is reported as measured rather than as a percentage. The
definition query walks the document's leaves to find the token, which is the 1.9 ms on the
compiler. None of this makes a case for incremental reparse yet; a file much larger than
the compiler, or a workspace with many large documents open, would be the evidence.

**What it added to the binary.** The release `nazm` grew from 2,397,984 to 2,768,592 bytes
(+370,608, +15.5%), almost all of it the protocol's message types; the workspace gained six
locked crates — `lsp-server`, `lsp-types`, `crossbeam-channel`, `crossbeam-utils`,
`fluent-uri`, `serde_repr` — all pure Rust. That was the measurement the choice between
`nazm lsp` and a separate `nazm-lsp` binary waited for, and a third of a megabyte did not
earn a second executable every editor configuration would have to find: the server is
`nazm lsp`.

### The reference index — measured 2026-09-25, and it does not change the incremental-reparse answer

N17 builds one reference index per analysis (`architecture.md` §7.19) and rebuilds it with the
analysis on every change. Measured as N16 was: in process against `nazm-service`, release,
contained, P1 — one CPU — nothing else running; medians (`target/n17/bench`, not committed).
Index construction is timed apart from analysis, and a query apart from both.

| What | Small file (`examples/sum.nz`) | The compiler (`compiler/emit.nz` and its imports) |
| --- | --- | --- |
| parse and check (`nazm_core::analyse`) | 0.08 ms | 32.3 ms |
| **index construction** (`ReferenceIndex::of`) | 0.006 ms | **3.85 ms** |
| cold open → diagnostics | 0.2 ms (N16: 0.3) | 80.3 ms (N16: 76.8) |
| warm edit → diagnostics and a new index | 0.2 ms (N16: 0.2) | 81.4 ms (N16: 79.2) |
| definition query | 7.1 µs (N16: 7.5) | 1.72 ms (N16: 1.86) |
| references query | 8.0 µs | 1.76 ms (a function, 62 uses); 1.76 ms (a local of the emitter) |
| cross-file references, three compilations open | — | 2.27 ms (`t_int`, 62 uses) |

The compiler's index: 21,884 occurrences, 3,752 entities, 18,132 uses. Resident memory: 1.9 MB
at start, 48.1 MB with the compiler open (N16: 44.2), 50.2 MB after 10 edits and 50.2 MB after
100 (N16: 46.3 both) — flat, with one analysis and one index retained whatever the edit count.

**What the numbers say.** The index costs about 12% of a check and under 5% of an edit on the
largest program there is — 3.9 ms of an 81 ms warm edit, which is inside the run-to-run spread
of the N16 figures it is compared with. A query costs what finding the token does: the 1.7 ms
is the leaf walk definition already paid, and the reverse lookup itself is a hash probe and a
copy of the uses. About 4 MB more is resident with the compiler open, the index's spans.
Nothing here makes a case for incremental reparse or for incremental index maintenance: a
complete rebuild with the analysis is cheap, and correct by construction.

**What it added to the binary.** The release `nazm` grew from 2,768,592 to 2,823,040 bytes
(+54,448, +2.0%); no dependency was added.

### Rename — measured 2026-09-25

N18 adds type-name occurrences to every index and a rename that re-analyses its candidate
program. Measured as N17 was: in process, release, contained, P1, nothing else running;
medians (`target/n18/bench`, not committed). Planning and validation are one call, so the
validation's share is stated from its parts: a rename re-runs one full analysis per open
compilation that contains the edited file.

| What | Small (`sum_to` in `examples/sum.nz`) | The compiler (private `nl` in `emit.nz`) | Cross-file (private `is_digit` in `lex.nz`, `lex.nz` and `emit.nz` open) |
| --- | --- | --- | --- |
| prepareRename | 12.2 µs | 2.25 ms | 175 µs |
| rename: plan, candidate re-analysis, partition comparison | 0.3 ms (2 edits) | **93.3 ms** (17 edits, 1 compilation) | 97.8 ms (4 edits, 2 compilations) |

And against N17's figures, on the compiler: index construction 3.91 ms (N17: 3.85), now 22,088
occurrences (N17: 21,884 — the difference is the written type names); warm edit 83.3 ms (N17:
81.4); references 1.78 ms (N17: 1.76); cross-file references 2.17 ms (N17: 2.27); definition
1.81 ms. Resident memory: 48.1 MB with the compiler open (N17: 48.1), 48.6 MB after 10 edits
and 50.5 MB after 100 (N17: 50.2 at both) — one sample each, with retained documents, analyses,
text and index sizes constant (`retained()`, `indexed()` and the thousand-plan test); a
1.9 MB difference between two RSS samples is not evidence of growth, and is not claimed as its
absence either.

**What the numbers say.** Recording type names costs nothing measurable: every difference from
N17 is inside the run-to-run spread. A rename costs what it proves: the plan itself is a
references query, and the rest is one full check of the candidate program per compilation that
contains the file — about 80 ms for the whole compiler, so a rename there is answered in under
a tenth of a second, and a rename in a file anyone edits by hand in well under a millisecond. A
rename request is expected to cost more than a cursor query, and this one does not make a case
for incremental reparse. Serialising the edit is not measured separately: it is a handful of
ranges.

**What it added to the binary.** The release `nazm` grew from 2,823,040 to 2,888,576 bytes
(+65,536, +2.3%); no dependency was added.

### Scope at a position and completion — measured 2026-09-25

N19 records the checker's scopes as it checks. Measured as N18 was: in process, release,
contained, P1, nothing else running; medians (`target/n19/bench`, not committed). The trace is
written inside the check, so its cost is inside `analyse` and is stated as the difference from
N18's.

| What | Small (`examples/sum.nz`) | The compiler (`emit.nz` and imports) | Multi-module (`diamond/main.nz`) | 200 nested scopes |
| --- | --- | --- | --- | --- |
| scope trace recorded (frames, bindings) | 8, 7 | 2,725, 3,250 | 8, 0 | 202, 200 |
| `scope_at` | 6.6 µs | 0.72 ms | 5.8 µs | 59 µs |
| `completion` | 14.3 µs (1 item) | 2.12 ms (a call head, 16 items) | 15.2 µs (40 items) | 208 µs (111 items) |

On the compiler, against N18: `analyse` 32.9–33.5 ms over two runs (N18: 33.6) — the trace's
cost is not separable from the run-to-run spread; warm edit 80.7–81.6 ms (N18: 83.3); index
construction 3.85–3.88 ms (N18: 3.91). Resident memory: 49.5–49.9 MB with the compiler open
(N18: 48.1), 51.7–51.8 MB after 10 edits and the same after 100 (N18: 48.6 and 50.5) — about
1.5 MB more, the trace's frames and bindings, and flat across edits, with retained documents,
analyses, text, index and trace sizes held constant by the thousand-edit test.

**What the numbers say.** Recording what the checker already decides costs nothing measurable.
A scope query on the whole compiler is under a millisecond — it scans the trace's frames and
checks the function around the position for recovery — and a completion there is about 2 ms,
most of it finding the token, as definition's is. The protocol's conversion is not measured
apart: it is one range and a list of names. None of this makes a case for incremental reparse.

**What it added to the binary.** The release `nazm` grew from 2,888,576 to 2,954,112 bytes
(+65,536, +2.3%); no dependency was added.

### The call at a position and signature help — measured 2026-09-26

N20 records every checked call as the checker checks it. Measured as N19 was: in process,
release, contained, P1, nothing else running; medians over two runs (`target/n20/bench`, not
committed). The record is written inside the check, so its cost is inside `analyse` and a warm
edit, stated against N19's.

| What | Small (`examples/sum.nz`) | The compiler (`emit.nz` and imports) | 200 nested calls | Multi-module (an imported generic) |
| --- | --- | --- | --- | --- |
| checked calls recorded | 2 | 8,873 | 200 | 2 |
| `call_at` | 2.0 µs | 5.9 µs | 61 µs (innermost) | 2.0 µs |
| `signature_help` (structured, rendered) | 2.3 µs | 6.3 µs | 62 µs | 2.6 µs |

On the compiler, against N19: `analyse` 34.9–38.3 ms (N19: 32.9–33.5); warm edit 84.7–86.4 ms
(N19: 80.7–81.6); index construction 3.93–3.99 ms (N19: 3.85–3.88); `scope_at` 0.70–0.73 ms
and completion 2.09–2.13 ms, unchanged. Resident memory: 58.7–58.8 MB with the compiler open,
and the same after 10 and after 100 edits (N19: 49.5–49.9 open, 51.7–51.8 after edits) — about
9 MB more, and flat, with retained documents, analyses, text and checked-call count held
constant by the thousand-edit test. The protocol's conversion is not measured apart: it is one
label and its parameters' offsets.

**What the numbers say.** A query is a walk down one path of the tree and one lookup, so it is
microseconds even on the whole compiler — faster than hover, which scans the tokens. The cost
is the record: about 8,900 calls, each with its argument spans and parameter types, add 2–5 ms
to checking the compiler, 3–5 ms (4–7%) to a warm edit, and about 9 MB of resident memory. The
memory was not attributed further than that; the record is what changed. It is paid by every
compilation, since the checker writes it whether or not a tool reads it. None of this makes a
case for incremental reparse; whether the record should become cheaper, or optional outside the
language service, is left to review.

**What it added to the binary.** The release `nazm` grew from 2,954,112 to 3,019,648 bytes
(+65,536, +2.2%); no dependency was added.

### Structure at a position — measured 2026-09-26

N21 answers from facts the checker already recorded, plus `Resolution::looked_up_on`, which is
written only where a field or variant lookup fails. **No persistent table was introduced.** The
new fact holds **0 entries** in every clean fixture measured — the compiler included — and one
per unresolved member name in a program being edited.

The host was contended throughout (other processes drove its load average between 3 and 70),
and two sequential runs of the usual benchmark disagreed by up to 5× on code N21 did not touch.
So the cost to checking and editing was measured **interleaved**: the N20 tree (`b7bb35d`) and
the N21 tree built side by side in one container and run alternately, four times each,
contained, P1 (`target/n21/ab`, not committed).

| On the compiler | N20 | N21 |
| --- | --- | --- |
| `analyse` | 38.5–48.9 ms | 37.7–41.6 ms (and one 117 ms run during a load spike) |
| warm edit | 95.0–106.6 ms | 94.2–105.3 ms |
| resident, compiler open | 34.40 MB | 34.40 MB (+4 kB) |
| resident, after 15 edits | 35.5–36.2 MB | 35.5–36.8 MB |

The queries, from the quieter of the two sequential runs (`target/n21/bench`), medians:

| What | Small | The compiler (`emit.nz`) | Generic record and enum | Construction inside 200 nested calls | Imported record and enum |
| --- | --- | --- | --- | --- | --- |
| `structure_at` | 14–15 µs | 3.5–5.5 ms | 9–10 µs | 127–148 µs | 7–8 µs |
| member / variant / label completion | 16 µs | 3.6–5.5 ms | 10–11 µs | 138–161 µs | 8–9 µs |
| constructor signature help (`help_at`) | 5 µs | 14–17 µs | 5 µs | 147–167 µs | 5 µs |

**What the numbers say.** Under the contended host, the interleaved N20/N21 comparison detected
no N21-specific analyse, warm-edit or RSS delta. Because host load was high, this is not precise
evidence that the true delta is zero; it establishes that no delta was detectable in this
measurement. N21 adds no persistent clean-program structure table: `looked_up_on` has zero
entries in clean code. A structure query on the whole
compiler is a few milliseconds, and almost all of it is finding the token under the position —
the same scan N19's completion and N16's definition make; constructor signature help, which
walks down the tree from the root instead, is microseconds. The benchmark's usual whole-program
figures for this run are not reported against N20's, because the host, not N21, moved them.

**What it added to the binary.** Nothing measurable: the release `nazm` is 3,019,648 bytes, as it
was at N20; no dependency was added.

### Document and workspace symbols — measured 2026-09-26

N22 adds no work to analysis and keeps nothing: both queries are derived on demand from the
checker's definition tables and the parsed items, when asked. **No persistent symbol table was
introduced**; the compiler open as four programs holds exactly the documents, analyses and
text it held before (`retained` = 4 documents, 4 analyses, 1,316,013 bytes of text), and the
number of symbol entries kept between queries is zero by construction.

The host was quiet this time (load average about 2.4–3.6), but the comparison was made the same
way as N21's, **interleaved**: the N21 tree (`ce0c4ae`) and the N22 tree built side by side in
one container and run alternately, four times each, contained, P1 (`target/n22/ab`, not
committed).

| On the compiler (`emit.nz`) | N21 | N22 |
| --- | --- | --- |
| `analyse` | 35.5–36.1 ms | 35.4–36.6 ms |
| warm edit | 85.8–87.5 ms | 86.2–88.2 ms |
| resident, compiler open | 34.39–34.61 MB | 34.33–34.54 MB |
| resident, after 15 edits | 35.5–36.6 MB | 35.4–36.5 MB |

The queries, two runs in the same container (`target/n22/bench`), medians:

| What | Result |
| --- | --- |
| `document_symbols`, small (`examples/sum.nz`, 3 symbols) | 2.4–2.5 µs |
| `document_symbols`, generic record and enum (9 symbols) | 3.5–3.7 µs |
| `document_symbols`, the compiler's `emit.nz` (135 symbols) | 133 µs |
| `document_symbols`, one of 40 modules declaring the same names (29 symbols) | 11.5–11.6 µs |
| `workspace_symbols("")`, small | 3.2 µs |
| `workspace_symbols("")`, the compiler, 1 root (5 files, 497 symbols) | 1.48–1.49 ms |
| `workspace_symbols("")`, the compiler, 4 roots sharing `lex.nz` (8 files, 500 symbols) | 2.18–2.19 ms |
| `workspace_symbols("emit")`, same (14 symbols) | 1.88–1.89 ms |
| `workspace_symbols("Zzz")`, same (none) | 1.89 ms |
| `workspace_symbols("")`, 40 roots declaring the same names (1,160 symbols) | 4.19–4.20 ms |
| `workspace_symbols("Point")`, same (40 symbols) | 3.12–3.19 ms |
| `workspace_symbols("f1")`, same (440 symbols) | 3.45–3.54 ms |

**What the numbers say.** The interleaved N21/N22 comparison detected no N22-specific analyse,
warm-edit or RSS delta, and none is expected: N22 changes no code that analysis runs. This is
still a measurement, not a proof — the ranges overlap, which is all it can show. A document's
outline is microseconds, the whole compiler's file 0.13 ms. A workspace query derives every
analysed file's symbols from every current compilation and deduplicates them, so it costs
about the same whatever the query: the filter is applied to a universe built each time, and
most of the cost is building it (four compilations of the compiler, 2.2 ms; forty small
programs, 4.2 ms). That is well inside an interactive request, so no index was kept to make it
cheaper and no result is truncated; if an open universe grows until it is not, an index is the
measured next step, not an assumption. The protocol conversion was not timed separately: it is
one line-table pass per file over results of this size.

**What it added to the binary.** The release `nazm`, built from both trees in the same container,
is 3,019,648 bytes at N21 (the accepted baseline, reproduced) and 3,085,184 bytes at N22:
**+65,536 bytes, +2.2%**, one 64 KiB step of the file's layout, for the symbol module and the two
protocol handlers and their `lsp-types` structures. No dependency was added.

### Semantic identifiers and semantic tokens — measured 2026-09-26

N23 derives its view on demand and keeps no token array, no previous result and no cache. It
adds one checker record, `Resolution::written_type`: every written built-in type name and type
parameter name the checker resolved, and every type parameter's declaration. That record is
kept with each analysis like the other resolution maps, and it is the only new retained state:
**1,989 entries** for `emit.nz`'s compilation (the compiler's emitter and its four imports),
1,151 for `analyse.nz`'s, 12 for `examples/sum.nz`.

Compared interleaved, as at N21 and N22: the N22 tree (`19be58e`) and the N23 tree built side
by side in one container and run alternately, four times each, contained, P1, on a quiet host
(`target/n23/ab`, not committed).

| On the compiler (`emit.nz`) | N22 | N23 |
| --- | --- | --- |
| `analyse` | 34.70–34.85 ms | 34.77–35.58 ms |
| warm edit | 84.45–84.91 ms | 84.03–87.12 ms |
| resident, compiler open | 34.33–34.35 MB | 34.52–34.53 MB |
| resident, after 15 edits | 35.4–36.5 MB | 35.6–36.7 MB |

The queries, two runs in the same container (`target/n23/bench`), medians:

| Document | Identifiers | `semantic_identifiers` | `semanticTokens/full`, real server over stdio |
| --- | ---: | --- | --- |
| `examples/sum.nz` | 34 | 9.9–10.0 µs | 88–91 µs |
| `compiler/emit.nz` (286 KB) | 13,550 | 3.24 ms | 9.27 ms |
| `compiler/analyse.nz` (210 KB) | 10,891 | 2.89–2.94 ms | — |
| 200 functions of shadowing, generics and a record and a function both `Box` | 6,820 | 1.62 ms | 4.95 ms |

**What the numbers say.** The resident delta is real and detected in every round: about
**+180 kB (+0.5%)** with the compiler open, which is what 1,989 recorded spans cost in a hash
map. `analyse` was at or above N22 in each paired round, by 0.0–0.9 ms; the ranges overlap and
this measurement cannot say whether recording the names costs anything measurable — it is not
evidence of zero. The warm edit showed no detectable delta. Deriving a whole compiler file's
identifiers is a few milliseconds, one hash lookup or three per identifier token; the full
request over the protocol, which adds line and UTF-16 conversion, the relative encoding, JSON
of 67,750 integers and the pipe, is about 9 ms for the largest file in the repository, so the
adapter's share is about 6 ms there. Nothing justifies a range request, deltas or a cache yet.

**What it added to the binary.** Nothing measurable: the release `nazm`, built from both trees in
the same container, is 3,085,184 bytes at N22 and at N23 — the new code fits the layout step N22
reached. No dependency was added.

### Quick fixes — measured 2026-09-26

N24 keeps nothing: a fix plan is made per request from the current analysis's diagnostics and
dropped with the response — no action cache, no resolve state, no stored edit. **Persistent
code-action state: zero entries**, and no checker record was added.

Compared interleaved with N23 (`21f626e`), four rounds each in one container, contained, P1
(`target/n24/ab`, not committed):

| On the compiler (`emit.nz`) | N23 | N24 |
| --- | --- | --- |
| `analyse` | 35.33–36.16 ms | 35.29–36.18 ms |
| warm edit | 85.72–87.41 ms | 85.21–87.79 ms |
| resident, compiler open | 34.50–34.52 MB | 34.50–34.53 MB |

The requests, two runs in the same container (`target/n24/bench`), medians:

| Document | Fix-bearing diagnostics | `fix_plans` at a cursor | `fix_plans`, whole file | `fix_plan_is_current`, every plan | `codeAction` over stdio, cursor / whole file |
| --- | ---: | --- | --- | --- | --- |
| one automatic fix | 1 | 1.9–2.0 µs | 1.9 µs | 1.3 µs | 98 / 97 µs |
| one fix needing review | 1 | 1.9–2.0 µs | 1.9 µs | 1.3 µs | 96–100 / 96–99 µs |
| one fix after `é😀` | 1 | 1.9–2.0 µs | 1.9 µs | 1.3 µs | 98 / 97 µs |
| 100 assignments to immutable bindings | 100 | 10–11 µs | 83–84 µs | 131 µs | 139–140 µs / 1.54–1.55 ms |

**What the numbers say.** The interleaved comparison detected no analyse, warm-edit or resident
delta, and none is expected: N24 changes no code that analysis runs, and keeps nothing. Planning
a document's fixes is microseconds; the currency check compares the document's whole text once
per plan, which is what makes 100 plans 131 µs. A request is dominated by the protocol round
trip for a few actions (about 0.1 ms) and by building, converting and serialising the edits for
many — 100 actions in 1.5 ms, of which the adapter's share, conversion to UTF-16 and JSON and
the pipe, is about 1.3 ms.

**What it added to the binary.** The release `nazm`, built from both trees in the same
container, is 3,085,184 bytes at N23 and 3,150,720 bytes at N24: **+65,536 bytes, +2.1%**, one
64 KiB step of the file's layout, for the fix-plan module, the quick-fix handler and their
`lsp-types` structures. No dependency was added.

### Call hierarchy — measured 2026-09-26

N25 adds no per-call state: the caller of each checked call is the body whose `call_sites` the
checker already records at the same point. **Persistent call-hierarchy state: zero entries** —
no item table, no graph, no field on `CheckedCall`. Incoming calls scan every call site of the
item's compilation once (O(calls), a hash lookup each, into a request-local map from caller to
spans that is dropped with the answer); outgoing calls read the item's own call sites
(O(its calls)). On the compiler's largest compilation (`emit.nz`, 286,160 bytes): 120 functions
in the file, 8,873 checked calls in its compilation, 603 outgoing edges carrying 1,702
navigable call occurrences from the file's functions, to 191 distinct callees.

Compared interleaved with N24 (`7406b3e`), four rounds each in one container, contained, P1
(`target/n25/ab`, not committed):

| On the compiler (`emit.nz`) | N24 | N25 |
| --- | --- | --- |
| `analyse` | 34.63–35.28 ms | 34.68–35.76 ms |
| warm edit | 84.58–85.69 ms | 84.98–85.16 ms |
| resident, compiler open | 34.51–34.53 MB | 34.51–34.72 MB |

The requests, two runs in the same container (`target/n25/bench`), medians:

| Fixture | prepare | incoming | outgoing | over stdio: prepare / incoming / outgoing |
| --- | --- | --- | --- | --- |
| two functions, two calls | 4.8 µs | 2.7 µs | 1.4 µs | 83–96 / 91–104 / 79–91 µs |
| four modules, an import cycle | 4.3 µs | 3.8 µs | 3.7 µs | — |
| two roots over one file, each root | 4.1–4.2 µs | 2.5–2.7 µs | 1.5 µs | — |
| one target, 200 callers | 285 µs | 239 µs | 1.7 µs | 587–593 µs / 2.98–2.99 ms / 102–103 µs |
| one caller, 200 callees | 288 µs | 10 µs | 235 µs | 639–680 µs / 110–111 µs / 2.94–2.98 ms |
| `emit.nz`, its busiest caller (30 callees, 260 calls) | 1.84 ms | 369 µs | 124 µs | 2.04–2.15 / 0.78–0.79 / 1.32 ms |
| `emit.nz`, its most-called function (48 callers, 372 calls) | 1.81 ms | 567 µs | 2.1 µs | 2.45–2.46 / 2.04–2.06 ms / 101 µs |

**What the numbers say.** The interleaved comparison detected no analyse, warm-edit or resident
delta beyond the rounds' own spread — one N25 round's resident figure is 0.2 MB higher, within
what the edits leave behind — and none is expected: N25 changes no code analysis runs and keeps
nothing. Preparing costs what finding the name under the cursor costs: `definition` at the same
name in `emit.nz` is 1.84 ms, the same as prepare, because both walk the document's concrete
tree to find the token (N16's rule, shared). Incoming calls over the whole compiler's
compilation are about half a millisecond; outgoing, a tenth. Over stdio, a request with many
edges is dominated by building and serialising the items — 200 items with their data in about
3 ms. Before any evidence run the adapter built a line index of the whole file for every item
and range list, which made incoming calls of `emit.nz`'s most-called function 21 ms over stdio
on the host; it now builds one per file per response (and a mutation guards that).

**What it added to the binary.** The release `nazm`, built from both trees in the same
container, is 3,150,720 bytes at N24 and 3,216,256 bytes at N25: **+65,536 bytes, +2.1%**, one
64 KiB step of the file's layout, for the hierarchy module, the three handlers and their
`lsp-types` structures. No dependency was added.

### Completion at a hole — measured 2026-09-27

N26 keeps nothing and records nothing in an ordinary analysis: **clean-program N26 state is zero
entries**, and an incomplete program's ordinary analysis is unchanged — `nazm check` from the N25
and N26 release binaries gives byte-identical output and status on all 200 `.nz` files of the
repository (the CLI's deliberately broken test programs among them) and thirteen unfinished
fixtures (`target/n26/incomplete`). What a hole costs is its **probe**: one more parse and check
of the compilation, made for the request and dropped with the response, whose resolution holds the
hole's anchor — one unresolved-member or construction entry — and whose diagnostics are never
published. No completion, probe or anchor is cached.

Compared interleaved with N25 (`e0982a5`), four rounds each in one container, contained, P1
(`target/n26/ab`, not committed), on the final source:

| On the compiler (`emit.nz`) | N25 | N26 |
| --- | --- | --- |
| parse | 25.51–26.24 ms | 25.48–25.90 ms |
| `analyse` | 35.02–35.75 ms | 35.20–35.40 ms |
| warm edit | 84.64–85.50 ms | 85.47–86.74 ms |
| resident, compiler open | 34.51–34.54 MB | 34.53–34.54 MB |

**An ordinary-path regression, found and removed.** The first comparison, on the source frozen
before this one, showed the ordinary parse 1.7 ms slower (25.3–25.9 against 27.2–28.2 ms, in
either order across six more rounds, and not on the host) though that path runs no hole code: the
hole blocks inlined into the parser's hottest recursive functions had changed their shape. Moved
into cold, never-inlined helpers, parse and `analyse` overlap N25 again. The warm-edit ranges of
the final run touch rather than overlap (N26's median about 1 ms, 1 %, higher); an earlier
interleaved run of the same code gave 84.99–86.31 against 85.06–85.78 ms. No delta is detected
beyond that, and none is claimed to be zero.

The requests, two runs in the same container (`target/n26/bench`), medians:

| Hole | `completion` in process | `.`-triggered over stdio |
| --- | --- | --- |
| `p.` on a record, small | 92.5–93.2 µs | 195–196 µs |
| `b.` on `Box[Int]`, small | 94.8–94.9 µs | 194–196 µs |
| `State.`, small | 91.8 µs | 191–192 µs |
| `Maybe[Int].`, small | 94.5–95.1 µs | — |
| `Point(`, small | 91.1–92.6 µs | — |
| `State.Done(`, small | 92.3–92.4 µs | — |
| a pattern's `State.Done(`, small | 93.7–94.5 µs | — |
| a member hole in `emit.nz` (286,156 bytes, 19 candidates) | 41.0–41.8 ms | 41.7–42.3 ms |

The probe apart, on the compiler's compilation: **parse 25.4–25.9 ms, parse and check together
33.8–34.8 ms** — the same as an ordinary `analyse` (34.7–34.8 ms), which it is, less the
reference index and concrete tree the service builds beside it. The rest of a compiler-scale
request is finding the hole and building the candidates. Resident memory rises by the probe's
peak while it is alive — 35.0 MB to 51.1–51.8 MB here, the high-water mark of one more analysis of
the compiler — and nothing it allocated is kept. So a hole costs a compilation's analysis: about
0.1 ms on a small file, about 42 ms on the compiler, which is the price of reading a buffer the
ordinary analysis cannot. A name already written is answered from the current analysis as before,
without a probe.

**What it added to the binary.** The release `nazm`, built from both trees in the same
container, is 3,216,256 bytes at N25 and at N26: **no change**, the additions inside the file's
existing 64 KiB layout step. No dependency was added.

### Semantic context packets and `nazm-mcp` — measured 2026-09-27

N27 keeps nothing between requests: a packet is derived from one analysis of its root, serialised
and dropped with it — no packet, dependency graph or analysis cache. **Persistent N27 state: zero
entries.** The ordinary compiler path does no packet work.

Compared interleaved with N26 (`2798b98`), four rounds each in one container, contained, P1
(`target/n27/ab`, not committed):

| On the compiler (`emit.nz`) | N26 | N27 |
| --- | --- | --- |
| parse | 25.06–25.46 ms | 24.92–25.67 ms |
| `analyse` | 34.33–36.42 ms | 34.20–34.52 ms |
| warm edit | 83.34–84.17 ms | 82.88–83.86 ms |
| resident, compiler open | 34.54–34.56 MB | 34.53–34.54 MB |

No delta is detected; the ranges overlap.

A packet, in process, two runs in the same container (`target/n27/bench`), medians — opening the
root from disk and analysing it, deriving the packet, and serialising it, which is what
`nazm context` does once per run:

| Target | open + analyse | derive | serialise | packet | target source | compilation source |
| --- | --- | --- | --- | ---: | ---: | ---: |
| small function | 0.13 ms | 0.049 ms | 0.004 ms | 1,627 B | 35 B | 1,021 B |
| small record | 0.12 ms | 0.036 ms | 0.003 ms | 714 B | 24 B | 1,021 B |
| small enum | 0.12 ms | 0.036 ms | 0.003 ms | 732 B | 32 B | 1,021 B |
| a function with 500 callers, 1,000 references | 6.09 ms | 5.43–5.48 ms | 0.37 ms | 159,709 B | 24 B | 21,316 B |
| `emit.nz`, a typical function (`hex_digit`) | 80.4–80.6 ms | 21.2–21.3 ms | 0.013 ms | 1,225 B | 234 B | 601,518 B |
| `emit.nz`, its largest function (`emit_module`) | 80.4–80.5 ms | 21.6–21.7 ms | 0.14 ms | 103,431 B | 59,243 B | 601,518 B |
| `emit.nz`, a record | 80.6 ms | 20.9 ms | 0.011 ms | 835 B | 48 B | 601,518 B |
| `emit.nz`, an enum | 80.3–80.4 ms | 20.4–20.7 ms | 0.016 ms | 3,284 B | 375 B | 601,518 B |

Over `stdio`, the real `nazm-mcp` process, medians of the full `tools/call` round trip:

| Target | `tools/call` | response frame | server resident: before, after, peak |
| --- | --- | ---: | --- |
| small function | 0.48 ms | 1,715 B (was 3,643) | 3.2 → 4.3 MB, peak 4.3 MB |
| 500 callers | 16.2 ms | 159,796 B (was 347,632) | 3.2 → 11.4 MB |
| `emit.nz`, typical function | 108.1 ms | 1,312 B (was 2,752) | 3.2 → 37.3 MB, peak 37.3 MB |
| `emit.nz`, largest function | 108.4 ms | 103,518 B (was 214,808) | 3.2 → 38.5 MB |

**What the numbers say.** A packet costs one analysis of its root: about 80 ms of the compiler's
105 ms tool call is loading and analysing the compilation from disk, which every call does so
that it answers the disk as it is; the protocol adds a few milliseconds. Deriving a packet at
compiler scale is about 21 ms whatever the target, because it walks the compilation's reference
index once and re-parses the target's file for the token at the offset; serialising is
negligible. Resident memory rises by one analysis during a call and stays at that high-water
mark afterwards (the allocator keeps its pages): 1,000 calls in `crates/nazm-mcp/tests/protocol.rs`
leave it within a megabyte of where it settled, which the test asserts (48 kB in the host run). No cache was added to reduce the 80 ms: that would need a
freshness contract this milestone does not have.

**What a packet weighs.** A typical function's packet is 0.2 % of the bytes its compilation's
sources hold, a record's 0.1 %, an enum's 0.5 %. It is not always smaller than source: a target
with many references carries one link per use — 500 callers and 1,000 references make 160 kB, 7.5
times the fixture's source, because nothing is truncated — and a large function carries its own
source, 59 kB of `emit_module`'s 103 kB packet. These are byte ratios, not token counts: no
tokenizer was measured, and no token saving is claimed. Over MCP the frame carries the packet
**once**, as structured content, with an empty `content`: each frame is the packet plus an 87-byte
JSON-RPC envelope. The first measurement (the "was" column) sent it twice — the SDK's constructor
also copies structured content into a text block, which the specification only suggests for older
clients — and the closure correction removed the copy: **52–54 % fewer bytes per response**, in
bytes, not tokens.

**What it added to the binaries.** Built from both trees in the same container: `nazm` is
3,216,256 bytes at N26 and 3,347,328 at N27, **+131,072 bytes (+4.1 %)**, two 64 KiB steps, for the
packet module, its serialisation and the `context` command — no MCP crate reaches it (`cargo tree
-p nazm-cli` has no `rmcp`, `tokio` or `schemars`). `nazm-mcp` is a separate binary of **2,627,296
bytes**, carrying the SDK: 54 crates new to `Cargo.lock` (`rmcp` 3.4.1 and its tree — `tokio`,
`futures`, `schemars`, `chrono`, `pastey` and others), all in that crate alone, and a one-time
rebuild of the contained image so they are fetched ahead of offline runs.

### Semantic snapshots, deltas and their MCP tools — measured 2026-09-27

N28 keeps nothing between requests: a snapshot or delta is derived from one analysis of its root,
serialised and dropped with it — no snapshot cache, dependency graph, call graph or history.
**Persistent N28 state: zero entries.** The ordinary compiler path does no snapshot work; the only
change on it is two helpers N27 and N25 code now calls (`context::incomplete`,
`hierarchy::callee`) with the bodies they had inline.

In process, contained, P1 (`target/n28/bench`, not committed), medians — opening the root from disk
and analysing it, deriving the snapshot, serialising it:

| Root | definitions | open + analyse | derive | serialise | snapshot | loaded source | all N27 packets |
| --- | ---: | --- | --- | --- | ---: | ---: | ---: |
| small (a record, an enum, two functions) | 4 | 0.13 ms | 0.046 ms | 0.003 ms | 2,958 B | 1,021 B | 4,028 B |
| 500 callers, 1,000 references | 501 | 6.24 ms | 6.29 ms | 0.27 ms | 376,319 B | 21,316 B | 721,000 B |
| 2,000 definitions (250 records, 250 enums, 1,500 functions) | 2,000 | 32.0 ms | 29.7 ms | 1.40 ms | 1,441,797 B | 82,794 B | 3,376,156 B |
| the compiler (`emit.nz` and its imports) | 438 | 80.7 ms | 13.4 ms | 0.33 ms | 332,252 B | 601,518 B | 2,227,799 B |

A delta, in process, against a baseline of the same root — parsing the baseline, validating it (a
baseline refused at its last digest, so every entry is checked), deriving the current snapshot, the
whole delta, and serialising it:

| Root and edit | parse | validate | current snapshot | whole delta | delta |
| --- | --- | --- | --- | --- | ---: |
| small, no edit | 0.007 ms | 0.007 ms | 0.045 ms | 0.053 ms | 329 B |
| 500 callers, no edit | 0.86 ms | 1.08 ms | 6.40 ms | 7.59 ms | 334 B |
| 2,000 definitions, no edit | 3.12 ms | 5.52 ms | 30.3 ms | 36.6 ms | 337 B |
| compiler, no edit | 0.82 ms | 1.19 ms | 13.2 ms | 14.4 ms | 334 B |
| compiler, a comment in one body | 0.80 ms | 1.19 ms | 13.4 ms | 14.5 ms | 600 B — one definition, `source` alone |
| compiler, one new call (`add_line` → `max_instances`) | 0.84 ms | 1.24 ms | 13.6 ms | 15.7 ms | 871 B — the caller's source, dependencies and callees; the callee's references and callers |
| compiler, one added function | 0.81 ms | 1.20 ms | 13.1 ms | 14.6 ms | 449 B — one added |

Comparing is under a millisecond everywhere; a delta costs a snapshot plus reading the baseline.
Over `stdio`, the real `nazm-mcp` process, medians of the full `tools/call` round trip:

| Root | snapshot call | snapshot frame | delta call (baseline sent) | delta frame | server resident: before, after |
| --- | --- | ---: | --- | ---: | --- |
| small | 0.48 ms | 3,045 B | 0.64 ms | 416 B | 3.3 → 4.5 MB |
| 500 callers | 16.8 ms | 376,405 B | 36.0 ms | 420 B | 3.2 → 13.2 MB |
| 2,000 definitions | 76.2 ms | 1,441,883 B | 190 ms | 423 B | 3.2 → 45.7 MB |
| compiler | 99.9 ms | 332,338 B | 125 ms | 420 B | 3.2 → 40.4 MB |

Each frame is the result plus an 86–87-byte JSON-RPC envelope: the result travels once. A delta
call costs more than a snapshot call because the client sends the whole baseline, which the server
parses from the request and validates before deriving the current snapshot. Resident memory rises
by one analysis and stays at that high-water mark (the allocator keeps its pages); 1,000 snapshot
and delta calls in `crates/nazm-mcp/tests/protocol.rs` stay within a megabyte of where they settled,
which the test asserts.

**What a snapshot weighs.** About 720–760 bytes per definition — an identity, a place and eight
64-digit digests — whatever the definition's size. So a snapshot is **smaller than its sources
where definitions are real** — the compiler's is 55 % of its 601 kB of source, and 15 % of the
2.2 MB its 438 N27 packets would be — and **larger** where they are tiny: the generated fixtures of
one-line functions are 17–18 times their source, and the four-definition file is three times its.
A delta is proportional to what changed, not to the compilation: 329–337 bytes for no change,
about 270 more per changed definition. These are byte counts, not token counts: no tokenizer was
measured, and no token saving is claimed.

**What it added to the binaries.** Built in the same container: `nazm` is 3,347,328 bytes at N27
and **3,478,400** at N28, **+131,072 bytes (+3.9 %)**, two 64 KiB steps, for the snapshot and delta
modules, the baseline parser and two commands; `nazm-mcp` is 2,627,296 and **2,823,904**, +196,608
bytes. No crate was added to `Cargo.lock` — one dependency edge: `nazm-service` now uses the
workspace's existing `blake3`, the one hash the cache and interface already use.

### Semantic patch plans and `nazm.semantic_patch` — measured 2026-09-28

N29 keeps nothing between requests: a patch is planned from one analysis of its root, serialised
and dropped. **Persistent N29 state: zero entries** — no patch cache, patch history or
application history, and nothing is applied. The ordinary compiler path does no patch work; the
only change on it is `rename::Edit` gaining a serialisation and one of N18's functions becoming
visible to the patch module.

In process, contained, P1 (`target/n29/bench`, not committed), medians — opening the root from disk
and analysing it; binding the snapshot (deriving `nazm.snapshot/1`, serialising it, BLAKE3); the
whole patch; the underlying N18 rename or N24 fix plan alone; and serialising:

| Case | open + analyse | snapshot binding | whole patch | N18 / N24 plan | serialise | edits | patch | replacement | affected source |
| --- | --- | --- | --- | --- | --- | ---: | ---: | ---: | ---: |
| small, local rename | 0.19 ms | 0.083 ms | 0.31 ms | 0.19 ms | 0.001 ms | 2 | 667 B | 6 B | 312 B |
| small, private function rename | 0.19 ms | 0.083 ms | 0.31 ms | 0.19 ms | 0.002 ms | 2 | 708 B | 12 B | 312 B |
| small, field rename | 0.19 ms | 0.083 ms | 0.32 ms | 0.20 ms | 0.002 ms | 3 | 738 B | 6 B | 312 B |
| small, variant rename | 0.19 ms | 0.083 ms | 0.32 ms | 0.20 ms | 0.002 ms | 3 | 756 B | 12 B | 312 B |
| small, automatic fix | 0.09 ms | 0.017 ms | 0.029 ms | 0.002 ms | 0.001 ms | 1 | 733 B | 5 B | 53 B |
| small, needs-review fix | 0.10 ms | 0.017 ms | 0.029 ms | 0.002 ms | 0.001 ms | 1 | 745 B | 1 B | 99 B |
| compiler, private function `v` (373 occurrences) | 82.7 ms | 14.0 ms | 117 ms | 97.4 ms | 0.036 ms | 373 | 25,096 B | 1,865 B | 286,160 B |
| compiler, automatic fix | 82.1 ms | 14.2 ms | 14.0 ms | 0.012 ms | 0.003 ms | 1 | 749 B | 5 B | 286,216 B |

A rename costs N18's validation — the candidate program re-parsed and re-checked, about 97 ms on
the compiler — plus the snapshot binding, about 14 ms there (N28's derivation and a hash). A fix
costs the binding and almost nothing else: the compiler already attached it. No multi-file case
exists: N18's scope rule keeps a private entity's occurrences in its declaring file.

Over `stdio`, the real `nazm-mcp` process, medians of the full `tools/call` round trip:

| Case | `tools/call` | frame | server resident: before, after |
| --- | --- | ---: | --- |
| small, local rename | 0.82 ms | 754 B | 3.3 → 4.5 MB |
| small, automatic fix | 0.41 ms | 820 B | 3.3 → 4.3 MB |
| compiler, private function rename | 203 ms | 25,182 B | 3.4 → 64.2 MB |
| compiler, automatic fix | 101 ms | 835 B | 3.4 → 36.1 MB |

Each frame is the patch plus an 86–87-byte JSON-RPC envelope: the patch travels once. Resident
memory rises to one analysis's high-water mark — a rename's, which analyses the candidate too, is
higher — and stays there; 1,000 planning calls in `crates/nazm-mcp/tests/protocol.rs` stay within a
megabyte of where they settled, which the test asserts.

**What a patch weighs.** About 650–750 bytes of fixed structure — the operation, the target or
the fix's facts and precondition, three 64-digit digests, the root — plus about 65 bytes per edit.
So **a patch is larger than the source for tiny fixtures**: 2.1–2.4 times the 312-byte file for a
small rename, and 7.5–14 times a one-function file for a fix. At compiler scale it is small beside
what it edits: a 373-occurrence rename is 8.8 % of its 286 kB file, and a fix 0.26 %. The bytes a
patch changes are only its replacements — 1,865 bytes for the 373-edit rename. These are byte
counts, not token counts: no tokenizer was measured, and no token saving is claimed.

**What it added to the binaries.** Built in the same container: `nazm` is 3,478,400 bytes at N28
and **3,609,504** at N29, **+131,104 bytes (+3.8 %)**, for the patch module and the `patch`
command; `nazm-mcp` is 2,823,904 and **3,020,512**, +196,608 bytes, for the tool and its typed
request. No crate was added to `Cargo.lock` — one dependency edge: `nazm-mcp` names `serde`
directly for the request, and uses the `schemars` derivation `rmcp` already carries.

### Compact diagnostics and diagnostic detail — measured 2026-09-28

N30 keeps nothing between requests: an index or a detail is derived from one analysis of its
root and dropped. **Persistent N30 state: zero entries** — no index or detail cache, no history.
The ordinary compiler path, `nazm check --json` and the language server's diagnostics do no N30
work.

In process, contained, P1 (`target/n30/bench`, not committed), medians. `nazm.diagnostic/1` stream
is every diagnostic as `nazm check --json` prints it, one line each:

| Fixture | diagnostics | open + analyse | index | serialise | detail | index | one detail | `nazm.diagnostic/1` stream |
| --- | ---: | --- | --- | --- | --- | ---: | ---: | ---: |
| unterminated string (a syntax error) | 2 | 0.080 ms | 0.008 ms | 0.001 ms | 0.008 ms | 682 B | 881 B | 909 B |
| one type error, two secondary labels | 1 | 0.082 ms | 0.023 ms | 0.001 ms | 0.026 ms | 611 B | 948 B | 356 B |
| one error with help and a fix | 1 | 0.093 ms | 0.023 ms | 0.001 ms | 0.027 ms | 623 B | 1,280 B | 571 B |
| 20 functions, each with help, a fix and labels | 40 | 0.53 ms | 0.31 ms | 0.016 ms | 0.30 ms | 10,156 B | 1,276 B | 18,798 B |
| 500 type errors | 500 | 6.26 ms | 7.25 ms | 0.28 ms | 7.01 ms | 123,238 B | 950 B | 184,864 B |
| the compiler, with 20 such functions added | 40 | 83.0 ms | 16.0 ms | 0.024 ms | 16.2 ms | 10,862 B | 1,334 B | 19,500 B |

A detail costs what an index does: it derives the current diagnostics to find its id and check
its state, then projects one. At compiler scale both are about 16 ms after the 83 ms analysis —
the snapshot binding and the outline behind owners.

**What the bytes say.** An index is about 330 bytes of fixed structure — root, two 64-digit state
digests, counts — plus about 245 bytes per diagnostic (180 for a syntax error with no owner),
whatever its prose. So **for one or two
diagnostics the index is not smaller**: 611 bytes against a 356-byte diagnostic, 1.7 times, and
75 % of a two-diagnostic stream. From about twenty it is **54–67 % of the stream** — 10,156 against
18,798 bytes for forty diagnostics with help, fixes and labels, 123,238 against 184,864 for five
hundred terse ones — the saving larger where the prose is longer. Progressive disclosure: an
agent that reads the index of forty diagnostics and then one in full receives 11,432 bytes, 61 %
of the stream (12,196, 63 %, at compiler scale). These are byte counts, not token counts: no
tokenizer was measured, and no token saving is claimed.

Over `stdio`, the real `nazm-mcp` process, medians of the full `tools/call` round trip:

| Fixture | `nazm.diagnostics` | frame | `nazm.diagnostic_detail` | frame | server resident: before, after |
| --- | --- | ---: | --- | ---: | --- |
| unterminated string | 0.34 ms | 769 B | 0.37 ms | 968 B | 3.4 → 4.7 MB |
| 40 diagnostics | 1.30 ms | 10,243 B | 1.14 ms | 1,363 B | 3.4 → 5.0 MB |
| the compiler, 40 diagnostics | 98.4 ms | 10,948 B | 99.0 ms | 1,420 B | 3.3 → 36.7 MB |

Each frame is the result plus an 87-byte envelope: it travels once. 1,000 index, detail, edit and
repair calls in `crates/nazm-mcp/tests/protocol.rs` stay within a megabyte of resident memory,
which the test asserts.

**What it added to the binaries.** Built in the same container: `nazm` is 3,609,504 bytes at N29
and **3,675,040** at N30, **+65,536 bytes (+1.8 %)**, one 64 KiB step, for the diagnostics module
and the `diagnostics` command; `nazm-mcp` is 3,020,512 and **3,151,584**, +131,072 bytes, for the
two tools. No crate and no dependency edge was added: `Cargo.lock` is unchanged.

### Command and test summaries — measured 2026-09-28

N31 keeps nothing: a summary is derived from the command's own outcome, printed and dropped.
**Persistent N31 state: zero entries**; no timing is recorded, so none is reported. Without
`--summary-json`, `nazm check`, `nazm build` and `nazm test` do no N31 work.

Contained, P1 (`target/n31/bench`, not committed), medians of the real `nazm` process. `--json` is
what the same command prints with it (stdout and stderr); a summary is its one stdout line:

| Command | diagnostics | `--json` | summary | summary + one detail | time: `--json` → summary |
| --- | ---: | ---: | ---: | ---: | --- |
| check, clean | 0 | 3 B | 305 B | — | 1.0 → 1.2 ms |
| check, a syntax error | 1 | 250 B | 494 B | 1,137 B | 1.0 → 1.2 ms |
| check, no `main` | 1 | 311 B | 439 B | — (a command reference has no detail) | 1.0 → 1.2 ms |
| check, 40 diagnostics | 40 | 18,814 B | 7,723 B | 8,986 B | 1.4 → 2.5 ms |
| check, the compiler plus 40 | 40 | 19,516 B | 8,110 B | 9,438 B | 72 → 175 ms |
| build, success | 0 | 6 B | 317 B | — | 36.8 → 37.5 ms |
| build, 40 diagnostics | 40 | 18,814 B | 7,723 B | 8,986 B | 1.4 → 2.5 ms |

A summary costs one more analysis of the root: linking references to N30's ids analyses it as N30
does, in process 1.0 ms after a 0.3 ms check at 40 diagnostics and **98 ms after a 38 ms check on
the compiler** — the summary's dominant cost at scale, paid only when it is asked for. Serialising
is under 0.03 ms.

**What the bytes say.** A summary is about 300 bytes of fixed structure — command, status, exit
status, root, state digest, counts — plus about 185 bytes per diagnostic reference. So **for a clean
or single-diagnostic run it is larger than what the command prints**: 305 bytes against a
three-byte `ok`, 494 against a 250-byte syntax error. With forty diagnostics it is **41–42 % of the
`--json` stream**, and reading the summary and then one diagnostic in full is 48 %. These are
bytes, not tokens: no tokenizer was measured, and no token saving is claimed.

Tests, `--interpret-only`, the same run three ways:

| Run | `nazm.test/1` stream | summary | share | run time |
| --- | ---: | ---: | ---: | --- |
| 1 case, passing | 158 B | 161 B | 102 % | 1.8 ms |
| 10 cases, all passing | 1,590 B | 163 B | 10 % | 9.8 ms |
| 100 cases, 10 failing | 16,301 B | 1,134 B | 7.0 % | 91 ms |
| 1,000 cases, 5 failing | 164,790 B | 650 B | 0.39 % | 919 ms |

A test summary lists no passed case, so its size is about 150 bytes plus about 100 per failure,
whatever the run's size: **a one-case run is not smaller** (161 against 158 bytes), and a thousand
cases with five failures is 0.39 % of the stream. The run time is the tests', unchanged by asking
for a summary.

Over `stdio`, the real `nazm-mcp` process, medians of `nazm.command_summary`: 1.88 ms and a 7,808-byte
frame at 40 diagnostics; 167.5 ms and 8,195 bytes on the compiler, where resident memory rises from
3.3 to 37.4 MB (peak 54.8 MB: the check's analysis and N30's, one after the other). 1,000 calls through
edits, breaks and repairs in `crates/nazm-mcp/tests/protocol.rs` stay within a megabyte, which the
test asserts.

**What it added to the binaries.** Built in the same container: `nazm` is **3,675,040 bytes at N30
and at N31 — no change**, the additions inside the file's existing 64 KiB layout step; `nazm-mcp`
is 3,151,584 and **3,217,120**, +65,536 bytes, for the summary tool. No crate and no dependency edge
was added: `Cargo.lock` is unchanged.

### Documentation index and sections — measured 2026-09-29

`nazm docs` and `nazm-mcp`'s two documentation tools (N32, `architecture.md` §7.34), contained at
P1 on the M1 Pro, release builds, over the corpus as it stood when the gate ran: **14 documents,
1,042 sections, 48 of them grammar productions, 1,157,667 bytes**. Bytes, lines and Unicode scalars
only — no tokenizer was run, and no token claim is made.

| Retrieval | Whole document | Section body | `nazm.docs-section/1` | Document index + section |
| --- | ---: | ---: | ---: | ---: |
| A generic-semantics rule, `spec:generics/generic-definitions-are-checked-once-parametrically` | 142,128 B | 1,005 B (0.71%) | 1,577 B (1.11%) | 28,174 B (19.8%) |
| The diagnostic compatibility law, `diagnostics:what-compatibility-means` | 12,326 B | 1,363 B (11.1%) | 1,903 B (15.4%) | 3,923 B (31.8%) |
| An architecture invariant, `architecture:3/cache-key-correctness` | 259,005 B | 603 B (0.23%) | 1,135 B (0.44%) | 40,311 B (15.6%) |
| G78, `goals:G78` | 130,787 B | 409 B (0.31%) | 924 B (0.71%) | 75,055 B (57.4%) |
| One production, `grammar:function` | 16,667 B | 429 B (2.57%) | 1,732 B (10.4%) | 10,643 B (63.9%) |
| One capability row, `capabilities:25` | 192,375 B | 47,474 B (24.7%) | 48,528 B (25.2%) | 58,450 B (30.4%) |

Three things the table does not hide. **The whole-corpus index is 225,915 bytes**, 19.5% of the
corpus — larger than every document but `architecture.md` — because it lists 1,042 sections with a
64-hex digest each; asking for one document's index (`--document`) is what makes index-then-section
smaller than reading the document, and for the goals, whose 394 sections are short, it is still 57%.
**A tiny section is larger as JSON than as text**: the smallest, `capabilities:tooling`, is 12 bytes
of body and 610 of detail. And a long section is long: capability row 25 is a quarter of its
document. What selective retrieval avoids is the unrelated text, not the metadata.

| Cost | Median |
| --- | ---: |
| read the 14 files | 1.89 ms |
| load: read, section, resolve links, digest | 19.65 ms |
| build the index / serialise it | 0.110 ms / 0.179 ms |
| look up and extract one section / serialise it | 0.0013 ms / 0.0017 ms |
| `nazm docs --index --json`, `--section ID --json`, `--section ID` (process) | 22.3 / 22.0 / 21.9 ms |
| `nazm.docs_index` / `nazm.docs_section` over MCP | 23.7 ms (226,001-byte frame) / 21.2 ms (1,010-byte frame) |

Parsing dominates, and it is paid at every request because nothing is kept. The MCP server's
resident memory was 3.5 MB at start, 10.9 MB after 60 calls and 13.6 MB after 1,000 more over
the full corpus, peak equal to the last — the growth of an allocator's arenas under a 226 KB frame,
not a cache, of which there is none; over a small corpus `crates/nazm-mcp/tests/protocol.rs` holds
1,001 calls through edits within a megabyte. `nazm` grew from 3,675,040 to 3,806,112 bytes
(+131,072) and `nazm-mcp` from 3,217,120 to 3,413,728 (+196,608); one new crate, no new external
dependency.

### Repository map and task contexts — measured 2026-09-29

`nazm repo` and `nazm-mcp`'s two repository tools (N33, `architecture.md` §7.35), contained at P1
on the M1 Pro, release builds, over this repository at `16b5b27`. **Bytes, never tokens**: no
tokenizer was run, and no model.

**The map is 111,263 bytes — 4.1 % of what it indexes**: 1,192,961 bytes of the fourteen canonical
documents, 1,024,292 of Nazm source in the three source roots, and 472,905 of Cargo manifests, the
mutation catalogue and the published schemas (2,690,158 in all). It lists 15 packages, 84 targets,
3 source roots, 30 compilation roots (7 incomplete — they needed syntax recovery), 34 modules, 477
durable definitions, 14 documents, 16 schemas and 12 profiles, and delegates 1,038 sections, 601
mutations, 256 catalogue tests and 16 diagnostics to the answers that enumerate them.

**Seven representative tasks** (`crates/nazm-repo/tests/benchmark.rs`). The naive baseline is what
an agent without the planner reads: the whole files the facts are in, the whole documents the
sections are in, and — for tests — the catalogue entries a search for the file's path returns. Every
row's mechanical checks pass against the authorities themselves (N27's packet, N32's section, the
catalogue parsed independently): the exact signature and source, each direct dependency and
signature type, each direct caller in both compilations, each killer of a mutation inside the seed,
the diagnostic's code, message and owner's source, each linked or generating section's exact text.

| Task | Naive bytes | Context bytes (JSON) | Reduction | Source + text included | Items | Checks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A understand `analyse.nz::fn check_program` | 356,043 | 20,059 | 94.4 % | 6,642 | 20 | 22 |
| B edit `module.nz::fn attach_core` | 348,233 | 7,844 | 97.7 % | 3,242 | 10 | 7 |
| C diagnose `N0300` in `return_type_mismatch.nz` | 123 | 1,925 | **−1,465 %** | 84 | 2 | 3 |
| D understand `spec:returns` | 142,128 | 3,769 | 97.3 % | 2,540 | 2 | 3 |
| D understand `guide:the-syntax/record` | 53,386 | 2,768 | 94.8 % | 1,561 | 2 | 3 |
| E tests of `package:nazm-docs` | 26,649 | 5,577 | 79.1 % | 0 | 19 | 19 |
| E tests of `module.nz::fn core_module` | 18,223 | 1,911 | 89.5 % | 186 | 4 | 2 |

Row C is recorded as measured: the whole program is 123 bytes, and a structured context with its
diagnostic, owner, retrieval and state is larger than the program. The reduction appears at the
scale of a real module, not of a one-function example.

**Latency**, in-process, three runs each after the first: a map **433 ms the first time in the
process, then 372–380 ms**, serialising 0.16 ms. A task whose seed needs no compilation — a section,
a package's tests, a diagnostic of a small example — **50–54 ms**, almost all of it reading and
digesting the repository's inputs for the state; `lex.nz::fn is_alnum` 170 ms, `attach_core`
(edit: four compilations) 240–244 ms, `check_program` (twenty packets from the largest
compilation) 479–605 ms. Serialising a context: 0.01–0.08 ms. The command line, one process each:
the map 352 ms; tasks 46 ms (`package:nazm-docs`), 50 ms (`spec:returns`), 237 ms
(`attach_core`), 579 ms (`check_program`).

**Memory.** `nazm-mcp` over this repository, five mixed seeds in rotation: **1,000 task contexts at
100.5 ms each on average, resident memory 73,224 kB settled and 73,224 kB after them.** Flat
across those calls — which is what was measured, not a claim that nothing can ever leak. The
protocol suite also runs 1,000 task contexts over a small repository on every workspace run, and
asserts they stay within 1 MB.

**What it added to the binaries.** `nazm` is **4,527,008 bytes, from 3,806,112 at N32-H3:
+720,896 (+19 %)**, for `nazm-repo` and the TOML reader it brings into the binary (`toml` was
already in the lockfile, for `xtask`). The compiler's own speed is unchanged: `cargo xtask contained
bench`, back to back at `75a2859` and at `16b5b27`, has a median ratio of **1.02** over 38
measurements, the largest 1.26 on a 1.9 → 2.4 ms check, under the 5 ms reporting floor. Both are
about twice the 2026-09-21 baseline for the `nazm` process's own stages — compiled programs and
the C reference are unchanged — a drift that predates N33 and is not attributed to it here.

**The MILESTONE gate** (`gate-plan`: full lifecycle, the MCP entries, every benchmark family —
the root manifest and `xtask/` changed), every cache empty after a disk-full Docker failure was
cleaned up: mutation 1,076 s, workspace 319 s (1,757 passed across 99 suites; the container's
memory peak read 4 GiB, its limit, with no OOM kill — a cold build's page cache counts toward
it), lifecycle 188 s, selfhost 57 s, bootstrap 37 s, release benchmarks 535 s (re-run: the first
attempt's script used a shell form the container's `sh` refused, and failed in 10 s before
measuring anything), compiler benchmark 200 s, checks 16 s — **2,428 s, 40.5 minutes**. The
benchmark stage's release builds and the mutation stage's pristine build started from nothing.

### The post-v1 baseline — N75, frozen 2026-10-02

The release gate's benchmark stage at the candidate `054efc1`: `cargo xtask contained bench`, one
CPU, 4 GiB, offline, with the host otherwise idle. Milliseconds, minimum / median, five runs; the
record is kept with the gate's evidence (`bench/record.json` of that run). It replaces N48's as the
reference; no single score is derived from it.

| program | check | build `-O0` | build `-O2` | interpret | native `-O2` |
| --- | --- | --- | --- | --- | --- |
| arith | 2.8 / 2.9 | 88.2 / 95.3 | 98.9 / 99.7 | 2,749.5 / 2,765.2 | 4.5 / 4.5 |
| calls | 3.1 / 3.3 | 91.4 / 93.7 | 98.1 / 100.1 | 1,531.2 / 1,534.7 | 0.9 / 1.0 |
| channels | 2.9 / 3.1 | 99.3 / 103.0 | 149.8 / 150.5 | 1,036.9 / 1,335.9 | 1,259.8 / 1,331.5 |
| floor | 2.8 / 3.0 | 88.7 / 90.4 | 95.3 / 99.2 | 2.4 / 2.5 | 0.3 / 0.3 |
| sequences | 3.0 / 3.1 | 91.8 / 93.5 | 112.7 / 115.6 | 764.5 / 771.1 | 2.3 / 2.7 |
| sieve | 3.0 / 3.1 | 91.3 / 95.1 | 116.7 / 117.5 | 1,003.9 / 1,013.2 | 2.9 / 2.9 |
| strings | 2.9 / 3.2 | 91.4 / 94.3 | 121.7 / 129.0 | 48.7 / 48.9 | 7.1 / 7.4 |
| compiler | 107.2 / 107.4 | 1,924.7 / 1,939.6 | | | |

`sieve/reference-c` 1.8 / 2.6; `reference-python` not measured (no Python in the image). Peak
memory, bytes: interpreted 5.7 M (`arith`) to 13.0 M (`strings`); native 1.2 M to 5.8 M.

**Against N48**, medians: the compiler's own `-O0` build is 9 % faster (2,131 → 1,940 ms), the
direction N59's SSA temporaries predicted; checking is slower — `compiler/check` 97.1 → 107.4 ms
(+11 %), the small programs 0.2–0.5 ms each — over the twenty-six milestones' checker work, not
attributed to one; `-O2` builds of `channels`, `strings`, `sieve` and `sequences` are 11–15 % slower,
and `channels` runs 9 % slower natively (1,225 → 1,332 ms) and interpreted, with a wide spread
(1,037 / 1,336) that one run cannot settle. Nothing here is a claim against another language.

**Beside it, on the host** (Apple M1 Pro, release builds, while the contained mutation campaign used
four of ten cores — indicative, not a baseline): 10,000 tasks started and joined in scopes of 50 in
143.5 ms (LLVM) / 159.6 ms (Cranelift); a channel round trip 4.66 / 4.82 µs; a streamed value 58 /
60 ns; 400 M iterations over 1, 2 and 4 tasks 1,655, 828 and 417 ms (LLVM; Cranelift the same within
1 ms). A three-package build: lock 4.4 ms, check 6.1 ms cold and 7.4 ms warm, build 211.6 ms with no
cache and 82.0 ms warm. The figures of N62–N68 above — a board image's bytes and stack, a vectorised
sum, a GPU map, field-by-field vectors — were measured at their milestones and not again here; their
run-verified tests passed at the candidate. A contract's static gas bound for the `contract`
template: `transfer` 59,420, `pause` 30,824, 831 bytes of runtime code; the EVM run stays inside it.

### The v1 baseline — N48, frozen 2026-10-01

**The numbers a later milestone compares against**, in place of `bench/baseline-linux-aarch64.json`,
which was recorded at `ada3ae2` — before N1 — and against which every row now reads 2–6× slower for
reasons forty milestones old (the per-milestone gate runs have been compared with each other, not
with it, since N33). That file is left as it is; these are the v1 figures.

Contained compiler benchmark (`cargo xtask contained bench`), Linux aarch64, 1 CPU, offline, at
`74727bb` (`a8a7b3f` and `84d3c80` differ from it in tests and the mutation catalogue only), min /
median ms:

| program | check | build `-O0` | build `-O2` | interpret | native `-O2` |
| --- | --- | --- | --- | --- | --- |
| arith | 2.5 / 2.6 | 88.6 / 89.0 | 95.9 / 96.0 | 2,753.8 / 2,760.9 | 4.5 / 4.5 |
| calls | 2.6 / 2.7 | 91.4 / 94.4 | 96.6 / 104.6 | 1,466.8 / 1,471.1 | 1.0 / 1.0 |
| channels | 2.8 / 2.9 | 96.3 / 99.0 | 122.5 / 130.8 | 951.6 / 1,012.0 | 1,203.5 / 1,225.2 |
| floor | 2.5 / 2.8 | 88.2 / 90.2 | 92.9 / 97.9 | 2.0 / 2.0 | 0.3 / 0.3 |
| sequences | 2.6 / 2.6 | 90.6 / 94.9 | 102.3 / 104.4 | 764.4 / 771.8 | 2.3 / 2.4 |
| sieve | 2.7 / 2.7 | 91.0 / 92.6 | 104.4 / 104.8 | 998.7 / 1,025.2 | 2.9 / 3.0 |
| strings | 2.5 / 2.9 | 101.4 / 102.7 | 111.6 / 115.1 | 49.1 / 51.6 | 7.4 / 7.6 |
| compiler | 92.3 / 97.1 | 2,045.7 / 2,131.0 | | | |

`sieve/reference-c` 1.7 / 1.8 ms. The run was not on an idle machine (host builds ran beside it),
so a later comparison should be made on one, or as an interleaved A/B like the one below.

**Against N39's own gate run** the interpreted rows hold within 0.3–6 % (`calls` 1,467 → 1,471,
`sequences` 770 → 772, `arith` 2,748 → 2,761, `sieve` 999 → 1,025, `strings` 48.7 → 51.6) and
`compiler/check` 93.0 → 97.1; `compiler/build-O0` moved 1,847 → 2,159 at N40 (2,131 now). An
interleaved A/B on the host, release, N39's `ab0a761` against HEAD on the same input (N39's
`compiler/emit.nz`) attributes it: `nazm check` 59.6 / 60.1 ms (1.01), `arith` interpreted
617.6 / 611.3 ms (0.99), **`nazm build -O0` 1,025 / 1,201 ms (1.17)**. The build's extra time is
clang's: the MIR emitter (N40) hands it 8.44 MB of LLVM text against 6.77 MB, 177,239
instructions against 138,522, and 13,836 `alloca`s against 3,275 — a stack slot per MIR local,
which `-O0` does not promote — and clang's compile is 1,091 ms of the build's 1,256. No program's
behaviour changed. Promoting locals to SSA in the emitter is the evidence-backed fix, and it is a
backend change for after v1, not a release-audit one.

### Restriction profiles — N47, measured 2026-10-01

Host, release, `nazm check --no-cache`, median of 9. The rules themselves cost nothing measurable:
they read facts the check already settled. What a profile costs is the check it runs to get those
facts, before the command's own: a 2,000-function pure program takes 31.4 ms under `general`, 56.2 ms
under `embedded` (accepted: two checks) and 31.8 ms under `cyber` (refused before the command
checks); `--profile-report` alone costs the same second check, 56.0 ms. On the compiler's own
`compiler/emit.nz`, refused under `embedded` and `critical`, 59.4 ms against 59.5 ms. Reusing the
command's check for the profile would remove the second one; v1 does not.

### Packages — N46, measured 2026-10-01

Host, best of 5 (`what_packages_cost`, `crates/nazm-cli/tests/packages.rs`, `--ignored`), the
three-package diamond of the tests: `nazm lock` 5.2 ms (resolution, three manifests, three
digests, the lockfile's bytes compared and left alone); `nazm check` 8.5 ms with `--no-cache` and
10.0 ms from a warm cache (for three one-function packages the cache's reads cost more than the
checking they save); `nazm build --no-cache` 210.9 ms and a warm build 86.9 ms (clang is most of
both). Two hundred packages, each depending on up to three earlier ones: resolving, locking,
checking and locking again takes 2.6 s in all, dominated by checking 200 modules. Every existing
program is unaffected: nothing that is not a package takes the new paths, and the only change to
the link — `ZERO_AR_DATE=1`, and linking under the final file name — makes executables
reproducible without changing what they contain.

### The standard library — N45, measured 2026-10-01

The standard library is Nazm source, so what it costs is what the code generators make of it.
Host, `-O2`, best of 5 (`what_the_standard_library_costs`, `crates/nazm-cli/tests/stdlib.rs`,
`--ignored`):

| | LLVM | Cranelift |
| --- | --- | --- |
| `text_split` of a 120 KB string into 20,000 pieces, 50 times (1 M pieces) | 111.9 ms | 84.6 ms |
| `text_find` over 100,001 bytes, 20 times (2 M positions) | 27.2 ms | 27.3 ms |
| `text_parse_int` of `int_to_str(i)` for 1 M values | 83.0 ms | 102.8 ms |
| `ints_sum` and `ints_max` over 1 M elements, 20 times | 17.4 ms | 72.6 ms |

About 110 ns a piece to split (each piece a borrowed slice pushed into a `Strs`), 14 ns a
position to search (a slice and a byte comparison), 80–100 ns to format and parse an integer. The
sequence loop is where the backends differ most: LLVM keeps the loop in registers; Cranelift, which
holds every local in a stack slot (§7.43), reloads it each iteration. No program's code changed:
nothing in the tree imports a standard module.

### The formal core's check — N61, measured 2026-10-02

`cargo test -p nazm-formal`, debug, M1 Pro: 94,352 programs enumerated, 28,238 well-typed (27,680 before R1a, L6), each
typed program checked and run in-process by the interpreter and each program checked by the
checker — 54 s for the five properties. The bound is five nodes; six would be roughly twenty times
as many programs.

### Scalar temporaries — N59, measured 2026-10-02

The LLVM emitter now gives no slot to a scalar temporary assigned once and read only in its block
(§7.61). M1 Pro, Apple clang 21.0.0, the debug `nazm` before (`0acdf20`) and after, interleaved,
on a host also running a contained mutation session — so the spread is wide:

| | before | after |
| --- | --- | --- |
| `compiler/emit.nz` at `-O0`: `alloca`s | 13,867 | 6,328 |
| its LLVM text | 8.47 MB, 177,531 instructions | 7.69 MB, 157,328 |
| `nazm build -O0` of it, five runs | 1,992 / 2,067 / 2,087 / 2,091 / 2,101 ms | 1,937 / 1,982 / 1,983 / 2,011 / 2,993 ms |
| a 20 M-iteration loop and `fib(27)`, built `-O0`, three runs | 133 / 144 / 759 ms | 103 / 105 / 443 ms |

The build's median moved 5 %: clang's `-O0` time is not mostly slots. The `-O0` program is about a
quarter faster, because a promoted temporary is a register and not a store and a load. `-O2` is
unchanged in kind — LLVM promoted these already. Cranelift was not touched: its scalar locals were
already SSA variables.

### Targets — N57, measured 2026-10-02

One program (a recursive `fib(20)` and a task sending a string through a `Chan[Str]`), built on an
M1 Pro (macOS, Apple clang 21.0.0) by both backends for each target:

| target | how | result |
| --- | --- | --- |
| `aarch64-apple-darwin` | built and run on the host | `from task 6765`, all reclaimed |
| `x86_64-apple-darwin` | built and linked on the host, run under Rosetta | the same, both backends |
| `aarch64-unknown-linux-gnu` | `--objects` on the host; `cc 00-m0.o 01-runtime.o 02-entry.o -lpthread` and run in `nazm-contained:1.98.1` (`docker run --network none`) | the same, both backends |
| `x86_64-unknown-linux-gnu` | `--objects` on the host; ELF x86-64 objects | compile-only: no amd64 image or emulator here |

Cross-host reproducibility — the same target's objects from two hosts — was not measured.

### Field-by-field vectors — N68, measured 2026-10-02

1,000,000 records of eight `Int` fields in a `Vec`, `--opt-level 2`, Apple M1 Pro; seconds, the
median of the last four of five runs (fill included, ~0.13 s of each):

| loop | element by element (`aos`) | field by field (`soa`) | hand-written, eight `Ints` |
| --- | --- | --- | --- |
| sum of one field, 500 passes | 0.58 | 0.21 | 0.21 |
| sum of all eight fields, 50 passes | 0.10 | 0.20 | — |

The layout wins where a loop reads few fields of wide records and loses where it reads them all;
nothing here chooses between them for a program.

### A GPU map — N67, measured 2026-10-02

`collatz` (steps to 1, plus a helper call) over 1..=1,000,000 on the M1 Pro's GPU through macOS's
OpenCL 1.2 (`nazm accel --no-check`, three runs), against the same sum by a native `-O2` build on one
CPU core:

| | GPU | CPU, one core |
| --- | --- | --- |
| kernel build | 1.6–3.3 ms (the driver's cache warm; 300 ms cold) | — |
| host to device, 8,000,004 B | 2.3–4.4 ms | — |
| run, to the synchronisation | 22.6–29.6 ms | 190 ms |
| device to host, 8,000,004 B | 1.0–1.8 ms | — |
| checksum | 144434412 | 144434412 |

End to end about 6× one core; not compared against all cores, and not a claim about any other
kernel: a map whose elements do little work loses to its transfers.

### Vectorised sums — N66, measured 2026-10-02

`total(v)`, the counted summation loop, against the same loop with its operands swapped
(`s = ints_get(v, i) + s` — the same work and checks, not the idiom), each summing `v` until 2·10⁹
elements are added, `--opt-level 2`, Apple M1 Pro, Apple clang 21. Seconds, steady state (the median
of the last four of five runs; the first run of each is ~0.35 s slower, warming):

| elements | scalar | vectorised | |
| --- | --- | --- | --- |
| 1,000 | 0.77 | 0.40 | 1.9× |
| 100,000 | 0.75 | 0.39 | 1.9× |
| 10,000,000 | 0.79 | 0.45 | 1.75× (memory-bound) |
| 100,000 of ±2^60 (every block on the checked path) | 0.75 | 1.00 | 0.75× — the fallback's scan |

The executables differ by 24 bytes: `nz.ints_sum` is in every runtime that has sequences, used or not.
x86_64 was not measured. At `-O0` the runtime is not vectorised and the speed-up is not claimed.

### Stack: the stated bound and a painted run — N63, measured 2026-10-02

`crates/nazm-cli/tests/realtime.rs`'s ignored test: each program built for `aarch64-unknown-none`
with `--stack-watermark`, `bounds.json` read, the image booted on QEMU `virt` (`nazm-qemu:n62`),
and the deepest painted word the run overwrote reported on the UART. Bytes, measured / bound:

| program | `-O0` | `-O2` |
| --- | --- | --- |
| three counted loops and a call (`BOUNDED`) | 176 / 192 | 24 / 48 |
| a four-deep call chain in a 1,000-turn loop | 304 / 320 | 24 / 48 |
| a nine-argument call in a loop | 264 / 288 | 24 / 48 |

The bound is the claim; each measurement is one run on an emulator and says only that this run
stayed inside it. The gap is the deepest path's frames that this run's path did not take (at `-O2`,
the failure path through `nz.fail`). No timing is reported: an emulator's is not a machine's.

### A freestanding image — N62, measured 2026-10-02

`crates/nazm-cli/tests/freestanding.rs`'s program (`Hi` through `mmio_write32`, a loop and a
recursive `fib(10)`), built on the host with `--target aarch64-unknown-none --objects`, linked with
`ld.lld -T link.ld` and booted with `qemu-system-aarch64 -M virt -cpu cortex-a53 -nographic -nic none
-semihosting` in `nazm-qemu:n62` (`docker/qemu.Dockerfile`, `docker run --network none`):

| | |
| --- | --- |
| image | `.text` 1,424 B, `.rodata` 583 B, `.bss` 24 B — 2,421 B, plus the 64 KiB stack the script reserves |
| output | `Hi`, `100`; status 0 |
| QEMU start to exit, three runs | 50, 27, 29 ms — QEMU's own start-up, not the program |
| an overflow, a deep recursion | `N0400`, `N0408` on the UART; status 2 |

One board, emulated: no hardware was run, and the timing says nothing about one.

### Select and the event count — N54, measured 2026-10-02

N54 added a process-wide event count that every typed send and close advances (§7.56), so what is
measured is what that costs a channel and what a select costs over a receive. Host (Apple M1 Pro,
Apple clang 21.0.0), LLVM `-O2`, three runs of one program at `4ce95f3`+N54, with a contained
mutation session running beside it, so the spread is wide and the figures are an order of
magnitude, not a benchmark:

| | three runs |
| --- | --- |
| 100,000 typed send-then-receive pairs on one task, a 1-slot `Chan[Int]` | 20–30 ns a pair |
| 100,000 round trips between two tasks through two `Chan[Int]`, received with `chan_recv_of` | 6.7–7.4 µs each |
| the same, the worker waiting in `chan_select_of` over one channel | 6.4–7.1 µs each |

- **The event count costs a send one atomic increment and one load** when nobody selects —
  a single-task pair stays in tens of nanoseconds.
- **A select costs no more than a receive** at one channel: both wait on a condition variable and
  are woken by a broadcast; the wake-up dominates.
- The round trip is slower than N44's `Int`-channel 4.6 µs (best of 5, quiet host); this run did
  not repeat N44's conditions, so no regression is claimed or excluded. What a pool would change —
  the thread wake-up behind every figure here — is §7.56's designed and unbuilt part.

### Tasks and channels — N44, measured 2026-10-01

N44 kept the scheduler — one OS thread per task, joined by its scope — and wrote its contract
down, so what is measured is the baseline anything more elaborate would have to beat. Host, `-O2`,
best of 5 (`what_tasks_and_channels_cost`, `crates/nazm-cli/tests/scheduler.rs`, `--ignored`),
with a one-core mutation container running beside it:

| | LLVM | Cranelift |
| --- | --- | --- |
| 10,000 tasks started and joined, in scopes of 50 | 131.7 ms (13.2 µs each) | 128.8 ms (12.9 µs) |
| 100,000 channel round trips between two tasks | 462.7 ms (4.63 µs each) | 468.2 ms (4.68 µs) |
| 1,000,000 values streamed through a 1,024-slot channel | 59.7 ms (60 ns each) | 60.3 ms (60 ns) |
| 400 M loop iterations over 1 / 2 / 4 tasks | 1,653 / 829 / 419 ms | 1,655 / 829 / 416 ms |

- **Scaling** is linear to four tasks (3.95× at 4), because independent tasks share nothing but
  the atomic accounting counters.
- **Memory plateau.** A program running rounds of 100 tasks that each allocate a string and
  report on a channel: peak RSS 3.75 MB after 5,000 tasks, 3.83 MB after 50,000, 3.80 MB after
  500,000 (`/usr/bin/time -l`, 16 KiB pages). No per-task growth: every thread is joined and every
  block freed by its scope.

### The runtime contract — N43, measured 2026-10-01

N43 moved the runtime into `crates/nazm-lir/src/runtime/` (its own crate, `crates/nazm-runtime/`, since N53) and wrote its contract down; it changed
no instruction, so what is measured is what the runtime costs, now that there is a harness that
calls it directly.

- **Nothing a program runs changed.** All 205 sources, N42 (`9b35099`) against N43 release builds,
  `nazm build --no-cache --emit-ir`: the same status and diagnostics for all 205, and every LLVM
  file of the 104 that build — runtime and entry units included — byte-identical.
- **Cold start.** An executable whose `main` returns `0`, host, 200 runs: median 3.65 ms (LLVM),
  3.73 ms (Cranelift); p10–p90 3.25–4.22 and 3.37–4.30 ms. Nothing is initialised lazily and the
  entry does four stores before calling `main`, so this is the process's own cost.
- **What a runtime call costs**, host, clang `-O2`, 10 million iterations, best of four: a string
  backing allocated and released 15.3 ns; a retain and a release of a shared backing (two atomic
  operations) 11.6 ns; a sequence push through `nz.arr_grow`, amortised over doubling, 1.7 ns.
- **Memory.** The same harness peaks at 84.1 MB, which is the 10-million-element sequence
  (80 MB of data after doubling) and nothing else; the direct-test harness runs at under 10 MB.
- **Size.** The smallest executable is 50,680 B (LLVM) and 52,832 B (Cranelift, which links the
  whole runtime); unchanged by N43.

### Foreign calls — N42, measured 2026-10-01

A foreign call is a direct call with the C convention and no failure check after it, so what is
measured is what one costs against a Nazm call, and what the feature costs a build.

- **A call into C costs what a Nazm call costs.** Host, `-O2`, best of 3, a checked loop of 10
  million iterations whose body is one call (`t = add(t, i)`) and an overflow-checked `+`: calling
  a clang `-O1` C `c_add` 56.6 ms with the LLVM backend and 53.8 ms with Cranelift; the same loop
  calling a Nazm `add` 48.0 ms (LLVM, which can inline it) and 62.3 ms (Cranelift, which cannot,
  and checks for a failure after each call). About 5–6 ns an iteration either way; nothing is
  marshalled, because only `Int` and `Bool` cross.
- **Nothing else moved.** A build of the loop takes 0.14 s with or without the foreign
  declaration and `--link`. A program with no foreign declaration is untouched: all 205 sources in
  the tree, N41 (`eceeccc`) against N42 release builds, `nazm build --no-cache --emit-ir` — the same
  status and diagnostics for all 205, and every LLVM file of the 104 that build byte-identical.

### The Cranelift backend — N41, measured 2026-10-01

- **Every buildable program behaves identically under both backends**: the 104 programs of the
  205-source corpus that build, stdout, stderr, exit status and the memory report.
- **Build time.** `nazm build --no-cache compiler/emit.nz` at `-O0`, host: Cranelift 0.74 s, LLVM
  (clang) 1.21 s. The Cranelift figure still includes clang compiling the runtime's LLVM text and
  linking.
- **Code size.** The resulting executable: 1.89 MB (Cranelift) and 1.87 MB (LLVM `-O0`).
- **Reuse.** An unchanged unit's Cranelift object is found by a key computed from MIR before any
  code is generated, so a warm rebuild generates nothing for it
  (`an_unchanged_unit_is_reused_by_its_key_and_a_changed_one_is_regenerated`).
### MIR — N40, measured 2026-10-01

- **Nothing changed in any program.** All 205 sources, N39 against N40: `check`, `run` and `build`
  diagnostics identical, and the 104 buildable programs' stdout, stderr, exit status and memory
  report identical.
- **What each phase costs**, container, release, median of 15 (`what_each_phase_costs_on_the_compiler`):
  `compiler/emit.nz` parse 29.3 ms, checking +19.3, Core IR +11.6 (verifying 0.4), **MIR +8.1
  (verifying 2.3)**, layout +1.2, LLVM text +40.1 — 111.9 ms; a 3,001-function chain 96.8 ms, of
  which MIR 8.3. On the host during development: MIR 5.6 ms (verifying 2.0) in an 85.7 ms pipeline.
- **Its size.** `compiler/emit.nz` is 432 MIR functions, 4,633 blocks, 20,077 statements and 13,835
  locals; the largest function, `check_all`, 427 blocks and 1,238 locals.
- **Scale.** Linear: 1.5 ms for a function of 250 bindings, 6.9 ms for 1,000 (release, host).
- **Size.** Contained release: `nazm` 4,920,224 B (+65,536 against N39's 4,854,688), `nazm-mcp`
  4,265,696 B, unchanged.

### Core IR — N39, measured 2026-09-30

Core IR is a lowering every checked program now passes through (`architecture.md` §7.41), so what
is measured is what it costs a build and a run, what it changed in what programs do, and what
the interpreter gained by running it instead of the tree.

- **Nothing changed in any program.** All 205 `.nz` sources in the tree, under the N38 release
  build (`git archive 5e7e487`) and the N39 one, host: `nazm check --no-cache` output and status
  identical for 205; `nazm run` stdout, stderr, `NAZM_MEMORY_REPORT` line and status identical for
  205 (95 exit 0, the rest their documented diagnostics); `nazm build --no-cache --emit-ir`
  identical output for all 205, and **every one of the 383 LLVM IR files the 104 buildable ones
  emit byte-identical**. The native backend now lowers Core IR and produces the same text,
  hidden slots and all.
- **What each phase costs**, release, host, median of 15
  (`what_each_phase_costs_on_the_compiler`, `crates/nazm-cli/tests/core_ir.rs`), cumulative:
  `compiler/emit.nz` parse 16.7 ms, checking +15.9, **to Core IR +5.6** (verifying it 0.4 of that),
  to LIR +4.1, to LLVM text +29.9 — 72.1 ms; `compiler/check.nz` parse 9.3, checking +8.6, to
  Core IR +2.6; a 3,001-function chain parse 14.0, checking +12.2, to Core IR +3.4, to LIR +4.0,
  to LLVM text +20.4.
- **Whole commands, N38 against N39**, release, host: `nazm check --no-cache compiler/emit.nz`
  57.3 and 57.5 ms, `compiler/check.nz` 34.6 and 34.5 (median of 25) — checking builds no Core
  IR; `nazm build --no-cache compiler/emit.nz` 947 and 958 ms (+1.1 %, median of 7, clang
  dominating); `examples/primes.nz` 137.6 and 136.3 ms.
- **The interpreter got faster**, because it no longer searches frames for a name or asks the
  resolution at every call and field (median of 7): `bench/programs/calls.nz` 897.6 → 430.9 ms
  (−52 %), `sieve.nz` 424.4 → 245.0 (−42 %), `sequences.nz` 330.9 → 199.1 (−40 %), `strings.nz`
  25.8 → 19.7 (−24 %), `arith.nz` 733.6 → 615.0 (−16 %), `channels.nz` 271.8 → 256.7 (−6 %),
  `floor.nz` 4.5 → 4.4.
- **Memory.** Peak RSS, host, median of 5, N38 and N39: `nazm check compiler/emit.nz` 29.3 and
  29.2 MB; `nazm build compiler/emit.nz` 64.0 and 63.5; `nazm run` of the 3,001-function chain
  51.2 and 50.5; `nazm build` of it 68.2 and 68.2; `nazm run` of a 2,000-binding function 37.1 and
  38.6. The tree is dropped as soon as Core IR exists, in both `nazm run` and `nazm build`, and the
  interpreter no longer clones the tree and the resolution into itself; what a run keeps is Core
  IR alone.
- **Scale.** Lowering is linear in functions and in one function's size
  (`crates/nazm-core/tests/core_ir.rs`, a 3,000-function program and a 1,000-binding function
  against a quarter of each). Checking is not linear in the number of bindings one function has:
  `nazm check` of a function with 1,000, 2,000 and 4,000 bindings takes 0.05, 0.19 and 0.69 s under
  N38 and N39 alike — a cost of the checker's own, found by N39's stress test and not addressed by
  it.
- **In the container the interpreter's gain does not hold everywhere.** The compiler benchmark's
  interpreted rows, against N38's own gate run, Linux, 1 CPU: `calls` 1,672 → 1,467 ms (−12 %),
  `strings` 48.6 → 48.7, `sieve` 948 → 999 (+5 %), `sequences` 723 → 770 (+6.5 %), `arith` 2,495
  → 2,748 (+10 %). Those rows had held within about 2 % from N33 to N38, so the slowdown is real on
  that platform while the same programs run 16–52 % faster on the host. Why is not established: the
  interpreter's work per step fell on paper (a slot index for a name search, no frame per region),
  and a profile on Linux is what would say. No optimisation was attempted — N39 adds no optimiser.
- **The compiler benchmark otherwise** moved within a few per cent of N38's run: `compiler/check`
  98.2 → 93.0 ms, `compiler/build-O0` 1,779 → 1,847 (+3.9 %), every program's `-O0` and `-O2`
  build within −4 % to +3.5 %. The 21 drifts it reports are the same pre-N33 baseline ones.
- **In the container**, the phase benchmark (`what_each_phase_costs_on_the_compiler`, release,
  median of 15): `compiler/emit.nz` parse 29.0 ms, checking +20.5, to Core IR +9.3 (verifying 0.4),
  to LIR +7.5, to LLVM text +36.6 — 102.8 ms; the 3,001-function chain 84.1 ms, of which Core IR 7.4.
- **Size.** Linux release, contained: `nazm` 4,723,616 → 4,854,688 B (+131,072, +2.8 %); `nazm-mcp`
  4,265,696 B, unchanged, since the server does not reach the lowering.
- **The planner and servers**, contained: `repo --map` 391–411 ms, the four task contexts 52–635 ms,
  1,000 MCP task contexts 115.5 ms each, the docs index 26.1 ms — within N38's. The MCP memory law
  saw one allocator step during warm-up and a flat measured window (112,012–112,168 kB), `Flat`.

**The gate**, offline, at `ab0a761`: mutation 13,876 s over six sessions (37 of 37 caught — 23 at
tier 1 with killers verified, 13 at tier 2, 1 at tier 3; 34 at `ab0a761` and the three entries
repaired after it at `eb80464`; `capability-matrix.md` area 30), workspace 478 s (1,903 passed, 0
failed, 25 ignored, 121 suites; `memory.peak` again read its 4 GiB limit with no OOM kill), lifecycle
186 s (19 of 19 — selected in full, since the harness's rules and catalogue changed), selfhost 61 s
(38 of 38), bootstrap 39 s (C2 = C3, IR identical, executables identical once the linker UUID is
removed), release benchmarks 960 s, compiler benchmark 212 s, checks 8 s (19 of 19, the new *core
ir boundary* among them) — every stage passed, with no network (`NETWORK-ABSENT`). After the gate,
`eb80464` changed one test's recursion depth, from 1,000 to 200 (area 30); that binary passes 116 of
116 on the host.


### Provenance — N38, measured 2026-09-30

Provenance is a checker fact and a whole-program solve over kept facts (`architecture.md` §7.40),
so what is measured is what it costs the compiler, what it leaves in programs, and what it did to
the servers that analyse the repository.

- **Nothing in the program.** `nazm build --emit-ir -O0` under the N37 and N38 release builds gives
  byte-identical IR for `examples/capabilities/workers.nz` and `ledger.nz`, `examples/effects/tasks.nz`,
  `examples/provenance/tally.nz`, `examples/primes.nz`, `examples/pipeline.nz` and `compiler/emit.nz`
  (host, built and not run). `nazm-lir` reads no provenance.
- **Compatibility.** All 203 `.nz` sources at N37's HEAD (`git archive 6577c14`) give byte-identical
  `nazm check --no-cache` output and exit status under the N37 and N38 release builds: none is newly
  refused, since no existing function with a declared effect set writes to a file-derived path.
- **Checking time.** Release, host, median of 25: `compiler/emit.nz` 51.3 ms under N37 and 56.6 ms
  under N38 (+10 %); `compiler/check.nz` 31.7 and 34.7 ms. Of the added time on `emit.nz`, reducing
  bodies to facts is about 5 ms and the solve about 1.5 ms. Two optimisations came before the gate: a
  join that reports whether it grew, rather than a clone compared after, and re-walking a body only
  when a binding grew after it was read — 261 of `emit.nz`'s 432 functions had needed a second,
  confirming walk. In the container the compiler benchmark's `compiler/check` is 98.2 ms, against
  N37's 80.6 (+22 %).
- **Memory.** Peak RSS of `nazm check compiler/emit.nz`, host, median of 7: 29.0 MB under N37, 29.6 MB
  under N38.
- **Size.** Linux release, contained: `nazm` 4,592,544 → 4,723,616 B (+131,072, +2.85 %); `nazm-mcp`
  4,134,624 → 4,265,696 B (+131,072). Host (macOS) `nazm`: 4,782,752 B.
- **The large graph.** A 2,000-function chain passing the command line through, and a 500-function
  cycle one of whose members reads a file, check in one debug test well under its 60 s bound — the
  whole provenance suite is 1.3 s in debug. Before the worklist the same test took 29 s: rounds that
  moved a summary one call each were quadratic along a chain.
- **Precision.** A function returning a constant is handed a file's contents and its result is local;
  a function returning its second parameter carries only that one; a choice made on `file_exists`
  is local (`crates/nazm-core/tests/provenance.rs`).
- **The planner and servers**, contained: `repo --map` 407–419 ms (N37 352–363), the four task
  contexts 59–634 ms (49–567), 1,000 MCP task contexts 113.6 ms each (104.2), the docs index 28.4 ms
  (25.6) — about 10–15 % slower, since every analysis they request now includes the solve.
- **The MCP task-context memory check, and why its law changed.** In the gate it failed: RSS read
  53,240 kB after warm-up and 93,576 kB after 1,000 calls, over its +4 MB allowance. Diagnosis:
  sampled every 250 calls over 3,000, RSS was flat at 53,252 kB for 750 calls, stepped once to
  93,416 kB, and stayed flat to the end; with `MALLOC_ARENA_MAX=1` — a diagnostic only, never the
  benchmark's environment — the same run was flat at 61,308–61,320 kB throughout. The step is glibc
  giving a worker thread its own arena the first time threads contend, at a moment set by
  scheduling rather than by how many requests came before: a sequential warm-up of 1,000 requests,
  flat throughout, was followed by the step inside the measured window. Concurrent warm-up
  absorbed it, but reached 174–321 MB of retained memory a leak could hide in, and was not used.
  **The law now** (`crates/nazm-mcp/tests/protocol.rs`, `growth`): after a sequential warm-up,
  bounded at 3,000 requests and ended once five consecutive samples 250 requests apart lie within
  4 MB, the 1,000-request window is sampled every 250 requests. It passes if every sample is within
  +4 MB of the baseline, or if there is exactly one adjacent increase over +4 MB with every sample
  before it within +4 MB of the baseline and at least one after it, all within +4 MB of the first
  post-step sample. Two steps, growth past the bound before or after one, and a step at the last
  sample, with no plateau seen, fail — synthetic sequences in its unit test cover each.
  Confirmation, 3,000 sequential requests, normal allocator: 72,904 kB at every one of 13 samples
  (the step came before the first), peak 74,872 kB. The release-benchmark stage, run again alone:
  warm-up 1,000 requests at 53,128 kB, measured window 53,128 kB at all five samples, `Flat`, peak
  72,760 kB — **passed**.

**The gate**, offline, at `2861d31`: mutation 5,848 s (34 of 34 caught: 32 at tier 1 with killers
verified, one killerless entry at tier 2 and one at tier 3, over two sessions and three resumes that
found nothing left), workspace 416 s (1,869 passed, 0 failed, 23 ignored, 117 suites; the container's
`memory.peak` again read its 4 GiB limit with no OOM kill), lifecycle 185 s (19 of 19), selfhost 57 s
(38 of 38), bootstrap 37 s (C2 = C3, IR identical, executables identical once the linker UUID is
removed), release benchmarks 460 s (failed at the MCP memory check above; after its law changed, run
again alone at `e6e9454` and passed in 327 s), compiler benchmark 197
s (the same 21 pre-N33 drifts), checks 17 s (18 of 18) — 7,217 s of wall time, one run, no network
(`NETWORK-ABSENT`). The compiler benchmark's harness counted one `nazm-` container at its end; none
remained afterwards, and which it was is not established.

### Capabilities — N37, measured 2026-09-30

Authority is checked statically and a capability erases (`architecture.md` §7.39), so what is
measured is what the check costs the compiler and what a capability leaves in the program.

- **Next to nothing in the program.** A function taking an `IoCap` lowers to exactly the IR of the
  same function taking an `Int` (`crates/nazm-cli/tests/capabilities.rs`); `main` receives one
  `i64 0` per root from the entry wrapper. `examples/capabilities/workers.nz` and its twin with
  `Int` in place of every capability build to executables of the same size at `-O2` (52,104 B,
  host); the `-O2` IR differs by 254 B, `main`'s two parameters and the entry's call.
- **Compatibility.** The 200 `.nz` sources at N36's HEAD (`git archive 9deed77`) were checked with
  the N36 and N37 release builds (host, `--no-cache`): 197 give byte-identical output and exit
  status; the three that differ are `examples/effects/pure.nz`, `report.nz` and `tasks.nz`, which
  declared effects and exercised them with no capability, and were migrated. The N36 build used is
  the one built from its sources before its last commits, none of which touched `crates/*/src`.
- **Census** over the tree's roots: 1,054 function checks, 20 declaring a set, 11 holding a
  capability; the inferred sets are N36's plus the new examples (870 `{}`, 27 `{ io }`, 3
  `{ spawn }`, 154 `{ io, spawn }`).
- **Checking time.** `nazm check --no-cache`, release, host, median of 25: `compiler/emit.nz`
  52.4–52.9 ms under N36 and 52.9–53.0 ms under N37; `compiler/check.nz` 33.0–33.5 and 33.0–33.4
  ms — the same within noise, since no function there declares a set and the check runs only for
  those that do. A synthetic 3,001-function chain in which every function declares `! { io }` and
  threads an `IoCap` checks in 73.3–73.8 ms, against 66.6–67.8 ms for its twin with no sets and an
  `Int` in place of the capability: about 6.5 ms for 3,001 contracts checked for effects and
  authority. The compiler benchmark's `compiler/check` is 80.6 ms (N36: 83.0).
- **Memory.** Peak RSS of `nazm check compiler/emit.nz`, host: 27.9 MB under N36, 27.8 MB under N37.
  One capability set per call site is recorded.
- **Size.** Linux release, contained: `nazm` 4,592,544 B and `nazm-mcp` 4,134,624 B, both the same as
  N36 at the 64 KiB granularity these sizes move in. Host (macOS) `nazm`: 4,631,328 → 4,647,984 B.
- **The planner and servers**, contained: `repo --map` 352–363 ms, the four task contexts 49–567 ms,
  1,000 MCP task contexts 104.2 ms each, RSS settled 72,268 kB; the docs index 25.6 ms (frame
  237,983 B). Within N36's range.

**The gate**, offline, at `0c94d74`: mutation 4,395 s (33 of 33 caught, 32 at tier 1 with killers
verified and 1 at tier 2, over two sessions and three resumes that found nothing left), workspace
392 s (1,846 passed, 0 failed, 23 ignored, 115 suites), lifecycle 185 s (19 of 19), selfhost 53 s
(38 of 38), bootstrap 37 s (C2 = C3, IR identical, executables identical once the linker UUID is
removed), release benchmarks 463 s, compiler benchmark 195 s (the same 21 pre-N33 drifts), checks
17 s (18 of 18) — 5,737 s of wall time, one run. The container had no network (`NETWORK-ABSENT`).
The workspace container's `memory.peak` read 4,294,967,296 B — its limit — with no OOM kill; that
counter includes page cache, and N36's read 1.96 GB. Why it was higher this time was not
established. After the gate, the tier-2 mutant's declared killer was strengthened and the mutant
verified alone at tier 1 (164 s, one test file changed).

### Typed effects — N36, measured 2026-09-30

Effects are a checker fact (`architecture.md` §7.38), so what is measured is what they cost the
compiler and what they leave in the program.

- **Nothing in the program.** A program with every function's effects declared and the same
  program without them emit byte-identical IR at `-O0`, one module and two
  (`crates/nazm-cli/tests/effects.rs`), with each body at the same line and column in both — a
  runtime error message carries its position, and an annotation on a body's own line moves it.
  The interpreter never reads a set.
- **Compatibility.** Every one of the 116 `.nz` sources the tree had before N36 — the compiler,
  the conformance corpus, `examples/` including `examples/bad/`, `corpus/`, `bench/programs/` —
  gives byte-identical `nazm check` output and exit status under the N35 and the N36 release
  builds (host, `--no-cache`). None needed a change; none declares a set.
- **What the checker infers** over the tree's 34 compilation roots (1,044 function checks, 11
  declared, all in `examples/effects/`): 867 `{}`, 22 `{ io }`, 3 `{ spawn }`, 152 `{ io, spawn }`
  — the last almost all in the multi-module compiler sources, whose calls to undeclared imports
  must assume every effect (`crates/nazm-service/tests/effects.rs`, the ignored census).
- **Checking time.** `nazm check --no-cache`, release, host, median of eight after a warm-up:
  `compiler/emit.nz` 52.9 ms under N35 and 51.9 ms under N36; `compiler/check.nz` 33.9 and 31.5 ms
  — the same within noise. In the container, `analyse` of `compiler/emit.nz` (432 functions)
  takes 40.6 ms in all, effects included. The compiler benchmark's `compiler/check` is 83.0 ms
  against N35's 81.1, inside the drift every measurement shows (below). The synthetic graph — a
  2,000-long chain, a 300-wide fan-out and a 500-long cycle in one module — settles in one test
  in debug, well under its 60 s bound.
- **Memory.** Peak RSS of `nazm check compiler/emit.nz`, host: 27.4 MB under N35, 28.7 MB under
  N36 (+4.5 %): one reason per effect per function, and the declared and inferred sets, are kept;
  no provenance graph is.
- **Size.** `nazm` 4,527,008 B at N35, 4,592,544 B at N36 (+65,536, +1.45 %); `nazm-mcp`
  4,134,624 B, unchanged. Linux release, contained.
- **The planner and servers** over this repository, contained, against N33's run of the same
  harness: `repo --map` 360–367 ms (350–356), the four task contexts 50–594 ms (46–579), 1,000 MCP
  task contexts 107.0 ms each (100.5), RSS settled 73,256 kB (73,224); the docs index 24.7 ms
  (23.1). A few per cent slower over a corpus that has grown since (the docs index frame is
  234,410 B, was 228,934), and nothing on those paths reads an effect beyond the one set a packet
  carries.

**The gate**, offline, at `973ae9f`: mutation 5,862 s (85 of 85 caught: 78 at tier 1 with killers
verified, 7 at tier 2), workspace 360 s (1,825 passed, 0 failed, 23 ignored, 111 suites, peak
1.96 GB), lifecycle 185 s (19 of 19), selfhost 47 s (38 of 38), bootstrap 38 s (C2 = C3, IR
identical, executables identical once the linker UUID is removed), release benchmarks 537 s (run
again on its own: the gate script's form of the stage used a `bash`-only `time ( … )` that the
container's `sh` refused before anything ran), compiler benchmark 200 s (the same 21 pre-N33 drifts
as N34's and N35's, each within about 2 % of them), checks 12 s (18 of 18) — 7,242 s of wall time.
Two earlier runs of the gate were not evidence: the first stopped at its disk guard before the
lifecycle with four failures of new tests in the workspace, the second with two; each was fixed and
the gate run again whole. The container had no network (`NETWORK-ABSENT`).

### Agent task tokens, cost and correctness — N35, measured 2026-09-29

`nazm-agent-bench` (N35, `architecture.md` §7.37). **One model configuration, recorded here and
nowhere generalised:** Anthropic's `claude-haiku-4-5-20251001`, reached through the Claude Code
client in print mode (`claude --print`, client 2.1.283) on this session's own sign-in — one turn,
no tools, no MCP server, no setting source, no thinking (`MAX_THINKING_TOKENS=0`), at most 1,024
output tokens, the benchmark's system text in place of the client's. **The client sets no
temperature, so the model's default applies**; this is the benchmark's largest limitation. The
direct OpenAI and Anthropic adapters exist, are tested against recorded responses, and were not
run: no API key was supplied, and a developer who wants them brings their own
(`runbook.md`, *The agent task benchmark*).

Frozen before the run, at `c130f72`: suite `b7db4ccc…` (`nazm.agent-bench-suite/1`, eight tasks,
116 required facts over two trials), prompt `nazm.agent-bench-prompt/1` (template `de954887…`),
benchmark `ce659979f4f695b8`, two trials per task and arm, the arms alternating in order by
trial, every request independent. The price list is `tools/agent-bench/pricing.toml`, read
2026-09-29 from the provider's pricing page: $1 per million input tokens, $0.10 cache reads, $2
one-hour cache writes, $5 output. The client's own list-price cost of every one of the 34 paid
requests (the pilot's and the run's) equals the benchmark's to the micro-dollar.

**Per task** (medians over two trials; *solved* is every fact correct and no false claim;
*lenient* reads an answer that was prose around a JSON block by that block, and is never the
verdict; cost is the sum of both trials):

| Task | Solved, base / N33 | Lenient | Facts, base / N33 | False claims, base / N33 | Input tokens, base → N33 | Output, base / N33 | Cost billed, base → N33 | Cost uncached, base → N33 | Verdict |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| T1 understand `check_program` | 1/2 / 2/2 | 1/2 / 2/2 | 35/36 / 36/36 | 1 / 0 | 111,398 → 7,791 | 329 / 328 | $0.4489 → $0.0344 | $0.2261 → $0.0189 | N33 better |
| T2 `attach_core`'s dependencies and callers | 0/2 / 0/2 | 0/2 / 0/2 | 0/8 / 8/8 | 0 / 32 | 111,471 → 3,360 | 676 / 293 | $0.4526 → $0.0097 | $0.2297 → $0.0097 | baseline better |
| T3 edit plan for `attach_core` | 0/2 / 2/2 | 0/2 / 2/2 | 10/12 / 12/12 | 3 / 0 | 111,568 → 3,454 | 158 / 152 | $0.4478 → $0.0084 | $0.2247 → $0.0084 | N33 better |
| T4 diagnose N0300 (stress case) | 2/2 / 2/2 | 2/2 / 2/2 | 6/6 / 6/6 | 0 / 0 | 744 → 1,367 | 72 / 72 | $0.0022 → $0.0035 | $0.0022 → $0.0035 | baseline better |
| T5 specification: `return` | 1/2 / 2/2 | 1/2 / 2/2 | 11/12 / 12/12 | 0 / 0 | 37,914 → 1,916 | 122 / 102 | $0.1529 → $0.0049 | $0.0771 → $0.0049 | N33 better |
| T6 grammar: `record` | 2/2 / 2/2 | 2/2 / 2/2 | 12/12 / 12/12 | 0 / 0 | 18,987 → 1,699 | 106 / 100 | $0.0770 → $0.0044 | $0.0390 → $0.0044 | N33 better |
| T7 tests of `nazm-docs` | 0/2 / 0/2 | 0/2 / 0/2 | 21/26 / 22/26 | 0 / 0 | 16,090 → 2,486 | 823 / 324 | $0.0529 → $0.0082 | $0.0404 → $0.0082 | N33 better |
| T8 tests of `core_module` | 0/2 / 2/2 | 2/2 / 2/2 | 2/2 / 2/2 | 0 / 0 | 6,720 → 1,310 | 752 / 90 | $0.0344 → $0.0035 | $0.0210 → $0.0035 | N33 better |

**By category and in all** (input and cost over both trials):

| Group | Correctness preserved | Solved, base / N33 | Facts, base / N33 | Input reduction | Total-token reduction | Cost reduction, billed | Cost reduction, uncached | Context-only reduction (o200k) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| understand (T1, T2) | 1/2 | 1/4 / 2/4 | 35/44 / 44/44 | 95.00 % | 94.74 % | 95.11 % | 93.74 % | 95.40 % |
| edit (T3) | 1/1 | 0/2 / 2/2 | 10/12 / 12/12 | 96.90 % | 96.77 % | 98.12 % | 96.25 % | 97.46 % |
| diagnose (T4) | 1/1 | 2/2 / 2/2 | 6/6 / 6/6 | −83.68 % | −76.30 % | −56.41 % | −56.41 % | −960.38 % |
| docs (T5, T6) | 2/2 | 3/4 / 4/4 | 23/24 / 24/24 | 93.65 % | 93.32 % | 95.98 % | 92.03 % | 96.18 % |
| tests (T7, T8) | 2/2 | 0/4 / 2/4 | 21/30 / 26/30 | 83.35 % | 82.73 % | 86.56 % | 80.88 % | 83.20 % |
| **all eight** | **7/8** | **6/16 / 12/16** | **95/116 / 112/116** | **94.36 %** | **94.05 %** | **95.39 %** | **92.86 %** | **95.43 %** |

- **Correctness first.** The N33 context solved 12 of 16 requests and the baseline 6; N33 got
  112 of 116 facts, the baseline 95. Neither arm hallucinated a repository fact. The baseline's
  four false claims were misreadings (`parse.nz::build_children`, `emit.nz::emit_program`, and a
  package given as a test target); four of its answers broke the JSON-only contract by reasoning
  in prose first — two of them (T8) correct when read leniently.
- **The one correctness regression is T2, by the pre-declared rule.** The N33 arm named all
  eight facts in both trials, and also listed sixteen of the language's builtins
  (`ints_push`, `str_concat`, …) as `module.nz` definitions that `attach_core` depends on: 32
  false claims, each a name the context does show being called. The baseline produced no valid
  answer in either trial. The rule (solved, then facts minus false claims) scores that as
  baseline better; it is reported as the rule says, not special-cased.
- **Tokens and cost.** Across all sixteen pairs the N33 arm used 46,772 input tokens to the
  baseline's 829,789 (−94.36 %), 49,694 total to 835,867 (−94.05 %), and cost $0.0770 to $1.6687
  as billed (−95.39 %) or $0.0614 to $0.8602 with every input token at the uncached rate
  (−92.86 %). The client wrote a one-hour cache for every prompt of 4,096 tokens or more and
  read one back once in 32 requests, so its bill charges large prompts about twice the uncached
  rate; the uncached figure is the comparison no caching choice can tilt. Output was 2,922 tokens
  to 6,078: the smaller context did not buy its saving with longer answers.
- **Efficiency.** Tokens per solved task: 139,311 baseline, 4,141 N33. Cost per solved task:
  $0.2781 and $0.0064. Correct facts per thousand input tokens: 0.11 and 2.39; per dollar billed,
  56.93 and 1,455.32.
- **Scenario C and the crossover.** On the 123-byte program both arms solved both trials; the
  structured context cost 1,367 input tokens to the raw source's 744 (+84 %, $0.0035 to $0.0022).
  The client's own framing is about 430 tokens of every request, and the benchmark's fixed prompt
  233–346 more (o200k); both are the same in both arms. The N33 context was the cheaper input
  on every other task, the smallest of which had a 6,720-token baseline: for this model and suite
  the crossover lies between 744 and 6,720 input tokens. That is an observation, not a routing
  rule; nothing routes on it.
- **Local counts.** Haiku's input was 1.08–1.26× the local `o200k_base` count of the same text
  once the client's ~430 framing tokens are set aside (1.01× on the 53-token program): no N34
  tokenizer is Anthropic's, and none is claimed to be.
- **Latency** (a reply's own; no request was retried): baseline median 5,879 ms, 3,240–14,038;
  N33 median 3,857 ms, 3,153–5,553. One baseline answer (T7, trial 2) reached the output limit
  and the client continued it in a second call, which the record keeps.

Spend: the authoritative run $1.745696, the two pilots $0.016399 and $0.021533 — $1.783628 of the
$2 cap, which every attempt was checked against before it was sent. The pilots are not evidence:
the first found that the worst case priced input as uncached though a cache write costs more, and
that the client's own spend limit, set from that worst case, withheld one answer, which had been
scored as the model's; both were fixed and the pilot re-run before the suite was frozen. The
structured report is `tools/agent-bench/results/n35-v1-claude-code-haiku-4-5.json`; the journal
and raw replies stay in the local, ignored evidence directory.

**The gate**, offline after the paid run, at `0419b25`, contained on the M1 Pro: mutation 1,508 s
(16 of 16 caught, 16 killers verified), workspace 393 s (1,795 passed, 0 failed, 22 ignored, 108
suites, peak 3.6 GB), lifecycle 185 s (19 of 19), selfhost 57 s (38 of 38), bootstrap 38 s (C2 = C3,
IR identical), release benchmarks 596 s, compiler benchmark 198 s (the same 21 pre-N33 drifts as
N34's, each within 1 % of it), checks 2 s (18 of 18) — 2,977 s of wall time. The container had no
network (`NETWORK-ABSENT`); the agent benchmark's 21 tests passed there on the fake provider and
recorded responses. `nazm` is 4,527,008 bytes and `nazm-mcp` 4,134,624, both the same as at N34;
`nazm-agent-bench` is 11,343,120 and ships in neither.

**What this does not show.** One model, one client, two trials, the model's default
temperature; the ranges above are what two samples show, not confidence intervals, and no
significance is claimed. Eight tasks over one repository. At the recorded prices.

### Context under four tokenizers — N34, measured 2026-09-29

`nazm-tokens` (N34, `architecture.md` §7.36), contained at P1 on the M1 Pro with **no network in
the container**, release builds, at `ab499fa`. Four pinned tokenizers of three families:
`openai-bpe/cl100k_base` and `openai-bpe/o200k_base` (one family), `sentencepiece-bpe/mistral-7b-v0.1`
and `sentencepiece-unigram/t5-small`. Content tokens only — no template framing, no chat protocol.
Every count is the library's own encoding of the exact bytes; the golden fixtures hold every
tokenizer to an independent implementation's ids.

**The seven N33 tasks, baselines unchanged** (one definition, `crates/nazm-repo/tests/scenarios/`,
used by both benchmarks), naive → N33 tokens and reduction; every N33 mechanical check passes in the
same run:

| Task | Naive → N33 bytes | cl100k_base | o200k_base | Mistral 7B v0.1 | T5-small | Spread |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A understand `check_program` | 356,043 → 20,059 (94.37 %) | 89,446 → 6,031 (93.26 %) | 89,260 → 5,936 (93.35 %) | 112,475 → 7,248 (93.56 %) | 121,458 → 9,872 (91.87 %) | 1.69 pts |
| B edit `attach_core` | 348,233 → 7,844 (97.75 %) | 88,399 → 2,232 (97.48 %) | 88,337 → 2,245 (97.46 %) | 111,444 → 2,836 (97.46 %) | 124,660 → 3,660 (97.06 %) | 0.42 pts |
| D understand `spec:returns` | 142,128 → 3,769 (97.35 %) | 34,334 → 1,054 (96.93 %) | 34,338 → 1,060 (96.91 %) | 38,782 → 1,256 (96.76 %) | 41,388 → 1,523 (96.32 %) | 0.61 pts |
| D understand guide `record` | 53,386 → 2,768 (94.82 %) | 15,812 → 846 (94.65 %) | 15,857 → 854 (94.61 %) | 18,488 → 1,060 (94.27 %) | 22,383 → 1,329 (94.06 %) | 0.59 pts |
| E tests of `nazm-docs` | 26,649 → 5,577 (79.07 %) | 7,327 → 1,541 (78.97 %) | 7,306 → 1,577 (78.42 %) | 9,605 → 2,081 (78.33 %) | 10,530 → 2,873 (72.72 %) | 6.25 pts |
| E tests of `core_module` | 18,223 → 1,911 (89.51 %) | 4,824 → 535 (88.91 %) | 4,788 → 545 (88.62 %) | 6,023 → 721 (88.03 %) | 6,449 → 983 (84.76 %) | 4.15 pts |
| **C diagnose `N0300` — the fixed-overhead stress case** | 123 → 1,925 (−1,465 %) | 40 → 563 (−1,308 %) | 40 → 565 (−1,313 %) | 50 → 782 (−1,464 %) | 51 → 1,007 (−1,875 %) | 567 pts |

Excluding only the stress case: median reduction **93.95 %** (cl100k), **93.98 %** (o200k),
**93.91 %** (Mistral), **92.96 %** (T5); every tokenizer's worst task is the `nazm-docs` tests
(72.72–78.97 %) and its best the `attach_core` edit (97.06–97.48 %); **median spread 1.15 points,
largest 6.25**. The benefit is not one tokenizer's: the smallest reduction under any tokenizer is
72.72 %, and the ranking of tasks is the same under all four. T5 is consistently the lowest, because
its vocabulary has no piece for `{`, `}` and several other characters JSON is made of — its
repository-map count carries 2,188 unknown pieces — which is a property of the tokenizer, not of the
context. A task context's exact token count also moves with its `state` digest, which is in the
text: two builds of the same tree at different commits differ by a few tokens.

**Where the stress case's tokens go** (cl100k / o200k / Mistral / T5): the whole context 563 / 565
/ 782 / 1,007; without the three retrieval references 437 / 442 / 599 / 788; without the envelope
(schema, state, budget, used, empty lists) 437 / 441 / 600 / 794; without reason, class, authority,
via and compilation 478 / 484 / 663 / 845; the content strings alone (source, message, help) 53 /
53 / 58 / 65; the naive program 40 / 40 / 50 / 51. The overhead is structural and fixed, about 400–700
tokens, spread across retrieval, envelope and explanation roughly equally — and every tokenizer
agrees on that ordering. No compact transport was adopted: each part is what the planner's law
requires (a way to retrieve the item, the state it is of, and why it is there), and it is constant,
not proportional to the task.

**Source, JSON, Markdown and scripts** (tokens, bytes per token): `compiler/lex.nz` (11,558 B) 3,251
(3.56) / 3,231 (3.58) / 3,957 (2.92) / 4,564 (2.53, 355 unknown); the repository map (112,735 B)
29,241 (3.86) / 29,067 (3.88) / 36,608 (3.08) / 59,933 (1.88, 2,188 unknown); `spec:generics` 270 /
270 / 330 / 345; `architecture:7.35` 2,264 / 2,267 / 2,608 / 2,836. Bangla prose (290 B): **133 /
37 / 123 / 35** (T5 with 17 unknown); Arabic (149 B): 63 / 30 / 76 / 27 (13 unknown); mixed English,
Bangla and code (164 B): 64 / 34 / 57 / 42. The families differ most on scripts — `cl100k_base`
spends 3.6× the tokens of `o200k_base` on the same Bangla — and least on JSON and code, where the
two OpenAI vocabularies agree within 1 %.

**One byte budget, one selection** (`check_program`, understand, `max_entities` 3, 8, 20): 3, 8 and
20 items — the planner's, the same whichever tokenizer then counts them — at 10,591, 13,266 and
20,057 bytes; in tokens 3,114–4,995, 3,950–6,454 and 5,936–9,870, **1.63–1.66× between the
cheapest and the dearest tokenizer**. A token budget would select differently for each tokenizer;
the byte and entity budgets select once.

**What measuring costs.** Loading the four tokenizers: 256 ms (the OpenAI vocabularies are digested
rank by rank at load). The stress context (1,925 bytes): 0.37–0.80 ms per tokenizer. Task A's naive
baseline (356,043 bytes): 17.7 ms (o200k), 26.9 ms (cl100k), 100.2 ms (Mistral), 117.4 ms (T5).
**1,000 measurements of an N33 context under all four: 4.24 ms each on average, resident memory
209,392 kB settled and 209,392 kB after** — flat across those calls, in a process that had already
loaded the tokenizers for earlier tests. `nazm-tokens` is 9,180,488 bytes. **`nazm` is 4,527,008
bytes, exactly as at N33**; neither it nor `nazm-mcp` (4,134,624) has a tokenizer in its graph.

**The MILESTONE gate** (`gate-plan`: full lifecycle — `xtask/`, the root manifest and
`tools/` changed — the eleven N34 mutations and every benchmark family; no MCP entries, the server
unchanged), every workload with no network, every cache empty — the lockfile changed, and the
N33-key caches were cleared first for disk: mutation 835 s, workspace 318 s (1,773 passed across
104 suites; the first run, 344 s, failed one test — the interface table did not list
`nazm.token-cost/1` — and was re-run after the row was added), lifecycle 185 s, selfhost 58 s,
bootstrap 39 s, release benchmarks 459 s, compiler benchmark 193 s, checks 3 s: **2,090 s of stages,
2,436 s (40.6 minutes) of wall time** including the failed run. The compiler benchmark shows the
same ~2× drift against the 2026-09-21 baseline as at N33, which N33's back-to-back comparison placed
before N33; `nazm` is unchanged byte for byte. The image was rebuilt once before the gate, with the
network, to carry the new crates; that was bootstrap, not evidence.

### What the counting costs

Workloads sized so process start is noise. Median of five, `-O2`, Darwin arm64.

| Workload | Before | After | |
| --- | ---: | ---: | --- |
| 1,000,000 short strings | 31.7 ms | 48.2 ms | **+16.5 ms**, ≈16 ns per string |
| 1,000,000 slices of one string | 31.9 ms | 45.2 ms | **+13.3 ms**, ≈13 ns per slice |
| 200,000 strings through a `Strs` | 45.9 ms | 50.3 ms | +4.4 ms |
| 1,000,000 sequences | 63.5 ms | 64.3 ms | noise |
| 4,000,000 pushes into one sequence | 46.0 ms | 46.0 ms | — |
| 50,000 channels | 38.5 ms | 36.9 ms | noise |
| 200,000 values through one channel | 49.8 ms | 48.6 ms | noise |
| sieve to 2,000,000 | 47.0 ms | 48.1 ms | noise |

The cost is where the ownership is and nowhere else. A string operation pays an atomic
adjustment and, for a heap string, a `free`; a sequence pays nothing new; arithmetic and
indexing pay nothing at all. **13 ns for a slice is the honest price of N8's central
decision** — a slice retains the buffer it points into, and that is what lets a slice
outlive the binding of the buffer it was cut from.

Executable size: **+512 bytes** for a program that touches a string, +352 more for one that
touches a channel, against ~50 KB.

### The compiler process, and the programs it emits

Two different questions, so two measurements. Both inside `nazm-contained:1.98.1`, Linux
aarch64, so the two columns are comparable with each other and not with the table above.

| | Before | After |
| --- | ---: | ---: |
| the **self-hosted** compiler compiling `emit.nz` — the compiler *process* | 52.61 MiB | **24.86 MiB** |
| a program that compiler emitted: 80,000 temporary strings | 6.04 MiB | **1.17 MiB** |
| the **reference** compiler compiling `emit.nz` | 98.82 MiB | 107.61 MiB |

The first row is the milestone's own dogfood: the Nazm-written compiler is a string-heavy
program, so reclaiming strings halves its peak. The second is the question §34 of the
directive keeps separate from it — what the emitted program costs, which is not the same
question and does not have the same answer.

The third row went **up 8.9%**, and that is a real cost rather than noise. The reference
compiler holds the whole LLVM text it is building, the emitted IR now carries retain and
release calls and the string runtime, and a bigger text is a bigger buffer. It is the price
of the emitted program's 5× and it is recorded rather than left for a reader to find.

### Incremental reparse — N76, measured 2026-10-03

**Hypothesis:** an edit inside one item reparses that item, not the file. **Changed path:**
`nazm_syntax::Revision::edit` against `Revision::new` and `parse_both` of the same text.
**Workload:** the three largest compiler sources, one `x` inserted after the first `let ` past the
middle of the file. **Method:** `cargo test --release -p nazm-syntax --test incremental -- --ignored
--nocapture measure_full_parse_against_one_edit`, 5 warm-ups discarded, the median of 31; every
result is checked for being a full or an incremental parse as labelled, and its correctness is
the convergence suite's, not this run's. Apple M1 Pro, macOS 27.2, rustc 1.98.1, release profile,
one thread, same host and process for all three columns.

| File | Bytes | `parse_both` | `Revision::new` | One edit | Relexed | Reparsed tokens | Items kept |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `compiler/emit.nz` | 286,952 | 8.23 ms | 8.11 ms | 1.22 ms | 2 of 58,947 | 618 of 40,284 | 125 of 126 |
| `compiler/analyse.nz` | 210,347 | 6.66 ms | 6.55 ms | 1.01 ms | 2 of 50,327 | 518 of 32,060 | 158 of 159 |
| `compiler/parse.nz` | 77,480 | 2.50 ms | 2.45 ms | 0.38 ms | 2 of 19,030 | 290 of 12,152 | 92 of 93 |

About 6.6–6.8× faster than a full parse. The rest is not parsing: 1.5% of the tokens are reparsed,
and an edit still copies the scan and moves its suffix, which is linear in the file's lexemes. That
copy is the next cost, and it is not attacked here. No variance beyond the median is recorded, and
peak memory was not measured. A revision holds the scan, the chunk table and the tree, which is more
than a parse that drops its scan.

### The compiler written in Nazm at parity — N102, measured 2026-10-05

**What changed:** `compiler/*.nz` grew from 12,767 to 16,200 lines (`cat compiler/*.nz | wc -l`).
**Method:** the debug `nazm` binary on the host (Apple M1 Pro, macOS 27.2), the tree before N102 (a
pristine export of `875f459`) against the tree after, `nazm check compiler/emit.nz` with every
`.nazm` cache removed before each of three runs, and `nazm build --no-cache compiler/emit.nz`;
`/usr/bin/time -l`, wall time and maximum resident set.

| | Before | After |
| --- | ---: | ---: |
| cold check, wall | 1.05 s | 1.36 s |
| cold check, peak resident | 50 MB | 75 MB |
| build, wall | 2.39 s | 2.66 s |
| build, peak resident | 82 MB | 106 MB |

About a quarter more source, about 30 % more check time and half again the check's memory: the
checker's work is the compiler's size, and the new trait and effect tables. A debug binary
measures the compiler's own cost on a large input, not a release user's; no release or contained
run was made for this row.

### Performance evidence v2 — N92, measured 2026-10-04

**Method:** `cargo xtask contained bench --save` at N92's tree: one CPU, 4 GiB, offline, the host
otherwise idle, five runs after a discarded warm-up; `nazm.bench/2` in `bench/record.json` and
`bench/baseline-linux-aarch64.json`, which it replaces — the file held a baseline older than N75's,
from another configuration, and `--check` against it reported twenty-one "regressions" that were the
configuration's. Medians in ms, with N75's from the section below.

| program | check | build `-O0` | build `-O2` | interpret | native `-O2` | executable |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| arith | 2.8 | 90.5 (95.3) | 98.9 (99.7) | 2,718.7 (2,765.2) | 4.6 (4.5) | 71,984 B |
| calls | 3.0 | 91.3 (93.7) | 99.1 (100.1) | 1,492.2 (1,534.7) | 1.0 (1.0) | 71,984 B |
| channels | 3.1 | 116.3 (103.0) | 197.8 (150.5) | 1,270.2 (1,335.9) | 1,239.4 (1,331.5) | 77,040 B |
| floor | 2.9 | 89.3 (90.4) | 94.3 (99.2) | 2.3 (2.5) | 0.3 (0.3) | 71,936 B |
| sequences | 3.0 | 91.2 (93.5) | 115.2 (115.6) | 765.0 (771.1) | 2.3 (2.7) | 72,896 B |
| sieve | 3.1 | 90.8 (95.1) | 119.0 (117.5) | 1,009.9 (1,013.2) | 3.4 (2.9) | 72,888 B |
| strings | 3.1 | 93.3 (94.3) | 124.6 (129.0) | 49.5 (48.9) | 7.1 (7.4) | 73,376 B |
| compiler | **165.6 (107.4)** | 2,030.2 (1,939.6) | | | | |

The noise floor (the empty program, natively) is 0.3 ms; the median absolute deviation is under 1.5
ms everywhere but the two `channels` runs (51 and 32 ms), whose spread N75 also recorded. The sieve's
references: C (`-O2`, unchecked) 2.5 ms, **Rust (`-O`, overflow- and bounds-checked) 2.6 ms**, Nazm
3.4 ms; Python and Go are not in the image, and the record says so.

**Two regressions since N75, stated and not hidden.** `nazm check compiler/emit.nz` is 54 % slower
(107.4 → 165.6 ms), and `channels` builds 13 % (`-O0`) and 31 % (`-O2`) slower. Located for the
first by release builds of each milestone's records commit on the host (Apple M1 Pro, eleven runs,
median, the same `compiler/` for all): N75 54.0 ms, N76 63.9, N77 67.3, N78 68.8, N79 67.5, N80
75.2, N92 76.0 — the steps are N76 (the lossless tree beneath every parse) and N80 (provenance v3),
each of which `performance.md` measured on its own files at the time; nothing since moved it. Which
work inside those milestones costs it is not measured. The `channels` build regression is not
located. Interpretation and native code are unchanged within noise.

### Debugging and sampling — N91, measured 2026-10-04

**Hypothesis:** sampling observes a run without changing what it measures much, and Cranelift's
debug information costs a debug build little. **Method:** Apple M1 Pro, macOS 27.2, debug `nazm`;
seven runs each, median (min–max). **Sampling:** one LLVM `--debug` executable of a 120,000,000-step
checked loop (`work` in `crates/nazm-cli/tests/debugger_v3.rs`'s `SPIN`, at that count), run alone
and under `/usr/bin/sample` at two intervals, wall time from launch to exit.

| | wall, ms |
| --- | ---: |
| alone | 775 (774–802) |
| sampled every 1 ms | 821 (811–822) |
| sampled every 10 ms | 783 (782–784) |

About 6% at the default interval, 1% at 10 ms: the sampler suspends the process for each sample, so
the cost is per sample, not per instruction. **A Cranelift debug build:** `bench/programs/strings.nz`,
`--no-cache`, five builds each — 198 ms ordinary, 222 ms with `--debug` (`dsymutil` included). Not
measured: the cost on a large program, and memory.

**A launch is not the program's time.** A fresh executable spends about 300 ms before its first
instruction on this host, and a sample taken then names `_dyld_start` in `dyld`: `nazm profile`
builds a new executable every time, so its `wall_ms` includes that launch, and its samples show it
as system time — never as the program's.

### Accelerators v2 — N88, measured 2026-10-04

**Hypothesis:** a zip and a fold are expressible and agree, and what they cost is stated whole —
transfers and the host fold included. **Workload:** `zipped(x, y) = x * y + x` over 1,000,000 pairs
(`x` = 1…1,000,000, `y` = `x % 7`) folded with `add`; the same as a native loop computing `y`
itself. **Method:** debug `nazm`, OpenCL on the Apple M1 Pro's GPU, three runs (the first builds the
kernel); the native loop at `--opt-level 2`, best of five including the 32 ms process floor.

| | ms |
| --- | ---: |
| kernel build (first run / cached by the driver) | 129.6 / 1.5 |
| host to device, two inputs (16 MB) | 2.9–3.2 |
| run | 0.77–0.85 |
| device to host (8 MB) | 0.94–0.99 |
| fold on the host, in index order (a debug build of `nazm`) | 13.8–14.2 |
| the whole job as a native loop, less the process floor | about 3 |

The device is not the cost; the transfers and the fold are, and the CPU computes this workload faster
than it can be shipped. This is the honest answer for a light kernel: the row's acceptance — a
workload a CPU cannot serve — is unmet, and N88 does not claim it. The fold's time would shrink in a
release build of `nazm`; a device-side `min`/`max` would remove it, and is not built.

### Contracts — N87, measured 2026-10-04

**Hypothesis:** a contract costs its clauses' evaluation and nothing more. **Workload:** 20,000,000
calls of a two-line function `step(n, k)` with `requires n >= 0 && k > 0` and `ensures result >= n`,
against the same program with the two clauses removed; the result printed and equal. **Method:**
debug `nazm`, `--opt-level 2`, best of five wall-clock runs including process start. Apple M1 Pro,
macOS 27.2.

| 20,000,000 calls | LLVM | Cranelift |
| --- | ---: | ---: |
| with the contract | 116.3 ms | 114.6 ms |
| without | 117.1 ms | 108.0 ms |

Under LLVM the difference is inside the run-to-run noise: the checks are compares and a branch to
the failure path, which `-O2` schedules among the call's own work. Under Cranelift about 6 %, the
compares and branches as written. Not measured: checking time (the clauses are typed with the body),
and a clause that calls a function, which costs that call.

### Two boards under QEMU — N86, measured 2026-10-04

**Hypothesis:** a program means the same on both boards, and each board's measured stack stays within
its stated bound. **Method:** `nazm-qemu:n86` (Debian, clang 19 with RISC-V, `ld.lld`, QEMU 10.0),
no network, 8 GiB memory and swap, 4 CPUs; `nazm` built from the tree inside it; each program built
at `-O0` and `-O2`, linked with `ld.lld -T link.ld`, booted with the board's `emulator` line and a
20 s deadline; the stack painted with `--stack-watermark`. Host: Apple M1 Pro, macOS 27.2.

| Program | AArch64 `virt` | RISC-V `virt` |
| --- | --- | --- |
| byte writes to the UART, result `100` | `HI` / `100`, status 0 | `HI` / `100`, status 0 |
| `Int` overflow in a loop | `N0400`, status 2 | `N0400`, status 2 |
| recursion past the stack | `N0408`, status 2 | `N0408`, status 2 |
| stack used ≤ bound, `-O0` | 176 ≤ 176 bytes | 152 ≤ 160 bytes |
| stack used ≤ bound, `-O2` | 32 ≤ 48 bytes | 32 ≤ 48 bytes |
| `fib(20)`, recursive (no bound stated), used `-O0` / `-O2` | 1,696 / 688 bytes | 1,344 / 688 bytes |

Found on the way, and fixed before these numbers: at `-O2` the RISC-V unit carries an `.eh_frame`
section the linker script did not name, which `ld.lld` placed at the load address ahead of `_start`,
so the machine started in data; the script now discards unwind tables and names RISC-V's small-data
sections. The AArch64 bound at `-O0` is met exactly: the bound is clang's frames along the deepest
path, and the run took that path. No timing is claimed: an emulator's speed says nothing about a
board's.

### FFI v3 — N85, measured 2026-10-04

**Hypothesis:** what crosses costs what §7.86 states, and nothing more. A foreign call now also
captures `errno` (one runtime call and a thread-local store); a C struct crosses as a `malloc`'d copy
freed after the call; a `Str` result is a `strlen` and a copy. **Workloads:** a loop of 10,000,000
iterations whose body is one foreign call: `c_add(t, i)` (scalars), `c_psum(P(x: i, flag: true, y:
1))` (a three-field C struct), `str_len(c_hi(i))` (a five-byte C string copied and dropped).
**Method:** debug `nazm`, `--opt-level 2`, clang `-O2` C fixture, best of five wall-clock runs
including process start; an empty program measures 32.3 ms the same way. Apple M1 Pro, macOS 27.2.

| Loop of 10,000,000 | LLVM | Cranelift |
| --- | ---: | ---: |
| scalar call, `errno` captured | 73.0 ms | 77.7 ms |
| C struct by borrowed copy | 198.7 ms | 250.2 ms |
| `Str` result copied | 328.1 ms | 335.3 ms |

Less the floor, a scalar call with its capture is about 4–5 ns an iteration; the struct copy adds
about 13–17 ns (an allocation and a free), the string copy about 30 ns (an allocation, a `strlen`, a
copy, a release). Not isolated: the capture's own cost against an N84 build of the same loop — N42's
56.6 ms for the scalar loop was measured by another method and is not a comparator. A program that
calls no C is unchanged: it reaches no `errno` part and links no `errno` unit under LLVM.

### Build time across Gate 2 — measured 2026-10-09

**Hypothesis:** Gate 2's runtime and language additions cost a program that uses none of them
little or nothing to build, and nothing to run.

**What flagged it.** `cargo xtask contained bench` (one CPU, Linux aarch64) against the baseline
re-saved at N106: `arith`, `channels` and `sequences` built 25–39 % slower at `-O0` or `-O2`, in two
runs. **Attributed** by building the tree before Gate 2 (`b5f7506`, Gate 1-C1D) and running the same
contained bench on it, and on `0f60b4b` (measured as `a9dc706`, its id before G2-C1 rewrote the
unpushed Gate 2 history; the tree is the same), both in one session, min of the bench's runs:

| | before Gate 2 | after (`0f60b4b`) | N106's baseline |
| --- | ---: | ---: | ---: |
| `arith` build `-O0` | 102.7 ms | 109.1 ms | 87.5 ms |
| `calls` build `-O0` | 105.2 | 110.8 | — |
| `floor` build `-O0` | 101.7 | 108.6 | — |
| `sequences` build `-O0` | 104.8 | 112.0 | 91.2 |
| `strings` build `-O2` | 143.5 | 160.8 | — |
| `compiler/check` | 178.6 | 186.5 | — |
| every `native-O2` run | equal within 0.2 ms | | |

Most of the distance to the baseline — about 17 points of the 25 — was already there before Gate 2:
the session's machine and image, not a milestone (the tree before Gate 2 is under the threshold
against the same baseline). Gate 2's own share is a near-constant **6–7 ms per Linux build**: about
1.4 ms is linking `-lm`, which every Linux link now names for the float built-ins (an empty `main`
linked 15 times in the same container: 13.2 ms without it, 14.6 with); about 0.8 ms is checking
(the larger prelude and built-in tables: `arith/check` 2.8 → 3.7 ms); the rest is clang reading the
larger runtime and entry declarations. `strings` pays more at `-O2` (+12 %): its runtime unit grew by
a third with the text built-ins it reaches. On the host (Apple M1 Pro, best of seven,
`--no-cache`) the same two compilers differ by 0.5–1.4 % on five programs and 6.3 % on `strings -O2`.
Running time is unchanged, and the interpreter is 10–15 % faster on the loops (`arith/interpret`
2,694 → 2,294 ms). **Accepted** as the cost of numbers, handles and the rest in every build; linking
`-lm` only when the float built-ins are reached is a possible 1.4 ms, not taken.

**Held from now on:** `bench/baseline-linux-aarch64.json` is re-saved at Gate 2's tree, so the
contained bench flags any build growing again by more than 25 % and 5 ms.

### The standard library 1.0 — N84, measured 2026-10-04

**Workloads:** `ints_sort` of 100,000 pseudo-random integers; 10,000 `map_set`s of distinct keys in a
scrambled order; `json_parse` then `json_encode` of a 128 KB array of 2,000 small objects, five times.
**Method:** release build, LLVM `-O2`, five runs, median. Apple M1 Pro, macOS 27.2.

| Operation | Median |
| --- | ---: |
| `ints_sort`, 100,000 | 19.6 ms |
| `map_set` × 10,000 | 390.6 ms |
| JSON parse + encode, 128 KB × 5 | 69.8 ms |

The map is a sorted array: an insertion moves every entry after it, so building one of `n` keys is
quadratic; at 10,000 keys that is the cost above. A hash map needs hashing in the library, and is not
in 1.0. Sorting is a merge sort through `vec_sort_by`, its comparison an indirect call.

### The default scheduler and the two regressions — N106, measured 2026-10-05

**Hypothesis:** the pool, now the default, keeps N83's advantage over threads; and the two
regressions N92 recorded have causes inside the milestones that introduced them, which can be named,
and — where they are not the price of a feature — removed.

**The scheduler.** `cargo test --release -p nazm-cli --test cli_s_z -- --ignored --nocapture
scheduler_default::what_the_default_scheduler_costs`: each program built at `-O2`, five runs, median, resident set from
`/usr/bin/time`; Apple M1 Pro, macOS 27.2, page size 16 KiB. Per operation, process start included:

| | Pool (the default, 4 workers) | Threads (`NAZM_SCHEDULER=threads`) |
| --- | ---: | ---: |
| Spawn and join one task (50,000) | 6.66 µs | 26.07 µs |
| Round trip `main` ↔ a task over two `Chan`s (50,000) | 4.51 µs | 4.24 µs |
| A blocked receive woken, scope and channel made each time (20,000) | 7.75 µs | 24.63 µs |
| 1,000 tasks alive at once | 19.8 MB, 17.8 KB per task, 41 ms | 20.4 MB, 18.4 KB per task, 816 ms |
| 10,000 tasks alive at once | 179.9 MB, 17.8 KB per task, 387 ms; **4 OS threads** | not run: 10,000 OS threads |

Logical tasks against OS threads: the pool's report line says `workers=4 peak=10000` for the last
row — ten thousand tasks on four threads. A round trip with `main` still crosses threads (`main`
is not a pool task), so it is no cheaper on the pool; starting a task and waking a parked one are
about three times cheaper. Memory per task is the stack page it touches and its record, as N83
found: the pool saves threads and start-up, not bytes. Not measured: Linux, where the suite runs on
the pool by default but nothing here was timed.

**The regressions, attributed.** Release builds of each milestone's commit on the host, and
samples of the phase harness (`core_ir.rs`'s `what_each_phase_costs_on_the_compiler`) with symbols.

*`channels` builds, 13–31 % slower:* N83. The commit before the pool (`eb6bc1a`) builds `channels.nz`
as N75 does — 149 and 200 ms at `-O0` and `-O2` (`--no-cache`, eleven runs, median), against N75's
151 and 203 — and the pool's commit (`1bc5b02`) in 181 and 261: the runtime unit grew from 38,322 to
62,537 bytes of LLVM text (clang `-O2` on it alone: 69 → 102 ms) and a `switch` unit joined it. It is
the pool's code, which is now the default runtime's: **accepted**, and paid once — the runtime's
object is reused by every warm build, keyed by its digest.

*Checking the compiler written in Nazm, 54 % slower:* N76 and N80, as N92 located, and now inside
them. Of the time `analyse_parsed` spends on `compiler/emit.nz` and what it imports, the lossless
tree (N76) is about a third — `cst::Builder::leaf`, interning each leaf's text, `finish_node`, the
lossless lexer — and provenance (N80) about a fifth (`provenance::solve`). Two parts of that were not
the features' necessary cost and were removed: a comparison sort ordering node openings (a tenth of
a parse; a counting pass gives the same order in linear time), and SipHash in the interner and in
the resolver's span-keyed tables (about a tenth of a check; the multiply-rotate hash rustc's tables
use, `nazm_span::fast`). The fixed-input program — a 3,001-function chain, the same text at every
milestone — parsed in 15.1 ms at N75, 19.0 before N106 and 15.5 after; checked in 14.5, 17.0 and
15.5. **Contained** (`cargo xtask contained bench`, one CPU, Linux aarch64, at N105 and at N106's
tree): `compiler/check` 213.7 → 180.2 ms, every other measurement within noise. The compiler's own
source grew by 31 % since N92 (609 → 797 KB), which is the rest of the distance from N92's 165.6 ms:
per kilobyte of source, 0.177 ms at N75, 0.272 at N92, 0.226 at N106. What remains above N75 is the
lossless tree and provenance — **accepted** as the cost of the formatter, the language service and
information-flow checking, and stated.

**Held from now on:** `bench/baseline-linux-aarch64.json` is re-saved at N106's tree, so
`cargo xtask contained bench` flags either cost growing again by more than 25 % and 5 ms.

### The task pool — N83, measured 2026-10-04

**Hypothesis:** tasks on a bounded pool start faster than threads, wait as cheaply, and let far more
of them be alive at once. **Workloads:** `spawns.nz` (start and join one empty task, 50,000 times),
`pingpong.nz` (50,000 round trips between `main` and a task over two `Chan`s), `many.nz` (N tasks
each waiting for one job, all alive before the first is sent). **Method:** release build, `-O2`; five
runs each, median; resident set size from `/usr/bin/time -l`. Apple M1 Pro, macOS 27.2, page size
16 KiB.

| Model | Spawn + join | Round trip |
| --- | ---: | ---: |
| One thread per task | 25.44 µs | 6.74 µs |
| Pool, 1 / 2 / 4 workers | 7.43 / 7.38 / 7.40 µs | 4.98 / 4.99 / 4.97 µs |

| Tasks alive at once | Pool (4 workers), resident | Threads, resident |
| ---: | ---: | ---: |
| 1,000 | 19.9 MB | 20.3 MB |
| 4,000 | — | 75.5 MB |
| 10,000 | 179.8 MB | did not finish 6,000 within 40 s |
| 50,000 | 891.1 MB | — |

About 17.8 KB per pooled task (one 16 KiB page of stack touched, and the record), against about
18.4 KB per thread: the pool does not save memory per task here, it saves OS threads, starts faster,
and keeps going where threads stop. The switch is 22 instructions each way; a round trip with `main`
still crosses threads, so it is not a pure switch cost. Not measured: work stealing (there is none),
Linux.

### The runtime artifact — N82, measured 2026-10-03

**Hypothesis:** a prebuilt runtime saves the runtime's compile on every build that does not already
hold that exact text. **Workload:** the program in `runtime_artifact.rs` that reaches every runtime
service, built with `--no-cache` so every unit is compiled. **Method:** release build, the two
configurations interleaved, 11 runs each, median (minimum–maximum). Apple M1 Pro, macOS 27.2,
Apple clang 21.0.0.

| Backend | Generated runtime | `--runtime` artifact |
| --- | ---: | ---: |
| LLVM | 146 ms (144–151) | 112 ms (111–116) |
| Cranelift | 119 ms (117–122) | 85 ms (84–88) |

About 34 ms a build, the runtime's clang compile at `-O2`; a build whose project store already held the
runtime's object saw none of that cost before. The executable is the same program: its output,
ending and memory report are identical (tested), though its bytes need not be, since the artifact is
the runtime with every service.

### Provenance v3 — N80, measured 2026-10-03

**Hypothesis:** container cells, indirect targets and local shapes cost the checker a bounded,
measurable amount, and nothing at runtime. **Changed path:** `nazm check --no-cache`, whose
provenance walk and solve changed; nothing below the checker did. **Workload:** the two largest
compiler sources and one small example, checked cold. **Method:** release builds of N79's head
(`8daf107`, in a worktree) and of N80, the two run interleaved in one Python loop, 21 to 31 runs
each, the median with its minimum and maximum. Apple M1 Pro, macOS 27.2, rustc 1.98.1.

| File | N79 | N80 | Ratio |
| --- | ---: | ---: | ---: |
| `compiler/emit.nz` | 71.1 ms (69.7–83.5) | 80.0 ms (78.3–83.1) | 1.125 |
| `compiler/analyse.nz` | 41.6 ms (40.4–43.0) | 45.2 ms (43.9–46.9) | 1.085 |
| `examples/pipeline.nz` | 5.5 ms (5.0–7.7) | 5.5 ms (5.1–7.0) | 0.99 |

A regression of about 9 ms on the largest file, accepted and recorded. Instrumented, the solve on
`emit.nz` takes four rounds as cells grow, about 7.7 ms in all. Three changes brought it down from a
first build at 1.19×: an index of call sites per body (a container call's cell was a linear search),
receive edges evaluated once per round, and later rounds starting from the previous one's summaries
and re-solving only functions that read a grown cell. Further work would be incremental values and
receives inside a round. Peak memory was not measured. The runtime is unchanged: provenance is
erased before Core IR, and `flow_v3.rs` runs an affected program interpreted and natively.

## Chunked HTTP bodies: memory and work (2026-12-31)

`@std/http` rebuilt a chunked body's text on every read and kept every byte of the stream. Client,
`http_get` of a body from a local server, Apple M1 Pro, `--opt-level 2`, one run each; instructions and
peak memory from `/usr/bin/time -l` (the machine was not quiet, so no times are claimed):

| Body | Chunks of | Instructions before → after | Peak memory before → after |
| --- | --- | --- | --- |
| 15 MiB | 1 KiB | 5,965 M → 120 M | 983 → 48 MiB |
| 15 MiB | 16 KiB | 5,941 M → 110 M | 983 → 57 MiB |
| 15 MiB | 64 KiB | 1,511 M → 94 M | 883 → 40 MiB |
| 15 MiB | 1 MiB | 170 M → 99 M | 162 → 47 MiB |
| 15 MiB | `content-length` | 88 M → 88 M | 43 → 41 MiB |

A server sent 60 MB of one-byte chunks with 4,000-byte extensions (15,000 bytes of body): peak 126 → 9 MiB.
Old and new servers were given 4,189 random exchanges (random chunk sizes, cuts, trailers, pipelining, damage):
every reply the same. Test: `xtask/tests/std_http.rs`.

## Mutation harness v2 — what a mutant costs (N12.2, 2026-09-24/25)

Tooling, not language performance, recorded here because this is where measured cost lives.
Contained, one CPU, one Cargo job, one test thread, nothing else running.

**Where the legacy runner's time went, per mutant:** a workspace rebuild of 11–15 s for a Rust
file and 0.1 s for a `compiler/*.nz` one, then the workspace suite, **228 s**. Per session, a
cold build of 92 s and the baseline suite. The suite, run for every mutant, was the cost.

| | legacy (N12.1 batches) | v2, profiles only | v2, verified killers |
| --- | --- | --- | --- |
| the 27 N12.1 mutants, wall | 10,782 s productive, 13,870 s with no-verdict reruns | 1,807 s | **523 s** (20.6× less) |
| per mutant, median / p90 | ≈ 240 s | 52 s / 84 s | **1.4 s / 13.8 s** |
| workspace suites run | 27, plus baselines | 0 | 0 |

The 523 s is 331 s of cold build and baseline, 131 s of workspace builds — kept, because
UNUSABLE is decided on the whole tree — and 44 s of killers.

**The whole catalogue, targeted:** 233 mutants in 10,686 s over five sessions (1,770 s of it
cold builds and baselines), median 22 s and p90 84 s per mutant; 2,116 s of workspace
builds, 6,694 s of tests. Six workspace suites were run and 227 avoided. The legacy shape
would have run 233 suites at about 245 s each — about sixteen hours, never measured, because
no session could hold it.

**What remains:** the selfhost profile. The 71 `compiler/*.nz` entries are 45 % of per-mutant
time, and the 51 without a killer each pay most of the selfhost binary (≈ 80–100 s) at tier 2.
A killer takes such an entry to a few seconds. Compilation is the second cost (24 %), and it
is the build UNUSABLE depends on.

## The warm mutation session — N32-H, measured 2026-09-28/29

N32's killer verification was running at **246–291 s per killer** (18 finished, median 266 s) — 32
of them would have taken about 2 h 20 min before its campaign had started. One of them,
profiled phase by phase at P1: container start 1.4 s; copy and `xtask` build about 16 s; **the
pristine `cargo build --workspace --tests`, cold, 190.3 s — 68%**; killer listing 5.3 s; the
mutant build 31.8 s; the restored build 31.5 s; the killer itself, three runs, about 2 s. Every
killer paid a fresh container and a cold target.

A session is now one warm worker (`runbook.md`, *The warm-worker law*): one pristine build on the
image's warmed dependency cache — 92 s instead of 190 s — one baseline, and killer verification
inside the campaign's loop, around each mutant's one injection. Still P1: one CPU, one job, one
thread, one mutant at a time.

| N32 MILESTONE gate, 2026-09-28/29, M1 Pro | Seconds |
| --- | ---: |
| warm session: 31 mutations, 34 killers verified, targeted campaign — setup 806 s once (pristine build, baseline suite, listing), 31 mutants 662 s, median 21.0 s, p95 40.1 s | 1,478 |
| contained workspace suite, P4T4 | 439 |
| lifecycle suite, P1 | 171 |
| selfhost, P4T4 | 57 |
| bootstrap, P1 | 62 |
| N32 benchmark and binary sizes, P1 | 196 |
| `cargo xtask check` and the doc-claim tests | 3 |
| **the gate, wall clock** | **2,406 — 40.1 min** |

The five-mutant checkpoint before it: setup 793 s, first mutant 13.1 s, then 27.8, 27.1, 32.6 and
53.2 s. No second worker was built: the gate was under an hour without one. The setup is now
dominated by the baseline workspace suite at one CPU, which the campaign needs to be green before
any mutant is judged; it is the next stage to look at, and it was not weakened to get here.

## Verification harness V3 — N32-H3, measured 2026-09-29

From the gate's own summary (`target/n32h3/v3/summary.json`, harness evidence, not a schema):
one authoritative harness-changing gate — 45 mutations (N32's seventeen, the twelve MCP entries,
all sixteen harness entries), 48 killers, the scheduled workspace suite at P4W2T4, the full
lifecycle suite, selfhost, bootstrap, the docs and MCP benchmark, the gates.

| Stage, seconds | V1 | V2 warm | V3 |
| --- | ---: | ---: | ---: |
| mutation session (V3: setup 93, 45 mutants 738, median 13.4, p95 34.9) | 1,478 | 770 | 840 |
| — of which the mutants' workspace builds | not recorded | 497 | 529 |
| workspace suite | 439 | 418 (P4T4) | **257** (P4W2T4) |
| lifecycle suite, full | 171 | 183 | 189 |
| selfhost | 57 | 46 | 46 |
| bootstrap | 62 | 37 | 37 |
| benchmark | 196 | 199 | 224 (first fill of the bench cache) |
| gates | 3 | 2 | 2 |
| **the gate** | **2,406** | **1,655** | **1,595 — 26.6 min** |

V3 decided 45 mutations where V2 decided 38. **The workspace suite fell 39%** against the P4T4
run measured the same morning (424 s): 83 binaries over two workers of four threads, 250.7 s of
running led by `nazm-service test:context` 80.5 s, `test:incomplete` 76.7 s and `nazm-cli
test:selfhost` 60.5 s — the same 1,728 passed, 19 ignored, 95 result lines, each binary's counts
identical to the plain run's, at a container peak of 1.63 GB against P4T4's 2.07 GB.

**The gate is over the 25-minute closure line, and the largest stage is at a floor.** The mutation
session's builds are `cargo build --workspace --tests` after each injection, the check that
separates UNUSABLE from CAUGHT: a `nazm-docs` mutant compiles 40 dependent units in 24–31 s, an
MCP one 2 in about 5.5 s, a harness one 2 to 4 in about 2 s — the order was already grouped by
package, so bucketing measured no saving. The remaining 86 s is the restored killers' rebuild,
which the restoration law requires. Neither is removed. The benchmark's 224 s included its
cache's first fill.

Two P4W* profiles were not run: `p4w2t2` was stopped before it started, and `p4w4t1`, `p4w3t2` and
`p4w1t4` were not run — dominated by the model (serialising the slow few-test binaries, more
oversubscription, `cargo test`'s own order). The scheduler's correctness is its unit tests,
including a real-concurrency stress test repeated ten times, not repeated suite runs.

## The mutation baseline and the persistent cache — N32-H2, measured 2026-09-29

V1's session paid 806 s of setup before its first mutant. V1 did not record its parts; V2's cold
gate did, for everything V1 also did: the pristine build 125.7 s and the killer listing 58.0 s.
The remaining ~620 s of V1's setup was the workspace suite run as the baseline at one CPU — work
no Tier-1 verdict needs, and which the MILESTONE gate's own P4T4 workspace stage repeats anyway.
V2 runs each unique declared killer once on the pristine tree instead (35 of them, 10.9 s), runs
the whole suite only when a mutant needs a later tier (none did), reads each mutant's
verification from the very run its verdict came from, and keeps build state between sessions in
two harness-owned volumes.

| Stage, seconds | V1 (N32 gate) | V2 cold (cache cleared) | V2 warm |
| --- | ---: | ---: | ---: |
| mutation setup | 806 | 195 | **86** |
| — pristine build / listing / pristine killers / baseline suite | not recorded | 125.7 / 58.0 / 10.9 / — | 62.5 / 12.3 / 10.9 / — |
| mutants decided (median, p95) | 662 (21.0, 40.1) | 684 (13.6, 36.1) | 679 (13.4, 35.3) |
| mutation session, contained | 1,478 | 896 | **770** |
| workspace suite, P4T4 | 439 | 452 | 418 |
| lifecycle suite, full | 171 | 183 | 183 |
| selfhost | 57 | 57 | 46 |
| bootstrap | 62 | 38 | 37 |
| N32 benchmark | 196 | 206 | 199 |
| gates | 3 | 8 | 2 |
| **the gate** | **2,406** | **1,841** | **1,655 — 27.6 min** |

V2 decided 38 mutations and verified 41 killers where V1 decided 31 and verified 34: the seven
harness mutations N32-H2 added are in both V2 columns. The warm gate is **31% faster than V1**
(−751 s) and passes the ≤ 30-minute MILESTONE target; the 25-minute stretch was not reached.
The cold gate, 30.7 min, missed the target by 41 s, which is why the warm one was run; its
lifecycle stage also failed, on a test that had assumed macOS's recovery route (below), so it is
a timing and not an acceptance. What is left is the workspace suite — 418 s, of which about 410 s
is test execution, led by five binaries of 20–76 s each — the mutants' own builds (497 s of the
770), and the full lifecycle suite this harness-changing round needs; a milestone that does not
change the harness runs only the lifecycle suite's invariants (`runbook.md`).

One CPU, one job and one thread throughout the mutation session: no memory kill in any stage, and
the benchmark's MCP server settled at 10.9 MB and held 11.1 MB after 1,000 more calls.

Two findings, both kept as tests. **A mutation copy and the checkout must not share a target**:
the first cold gate's workspace suite ran a `nazm` a mutation session had built, because Cargo
copies a binary out under its bare name and does not copy a fresh unit again — the two now have
separate volumes, and a mutation guards it. **A damaged target is recovered, not trusted**: on
macOS rustc's incremental cache reuses damaged object files whose source is unchanged and the
build fails, so a harness-owned target is cleaned and rebuilt once; on Linux Cargo rebuilds them
itself. Neither route ever produced a verdict.

## Development and evidence pipeline parallelism — N14.1, measured 2026-09-25

Tooling, not language performance. The question: how much of the machine may **one**
contained workload use inside the same ceilings — 4 GiB memory with swap equal, 512 pids,
8 GiB storage, the same deadlines — without changing a verdict or approaching a limit.

**The machine.** Apple M1 Pro, 10 cores (8 performance, 2 efficiency), 32 GiB; Docker
Desktop VM with 10 CPUs and 7.75 GiB, kernel 7.0.12-linuxkit, aarch64, `nazm-contained:1.98.1`.
Nothing else heavy ran during any cell; cells alternated profiles so thermal drift could
not line up with one of them.

**The gates, frozen before any profile was chosen.** Total cgroup peak (`memory.peak`) at or
below 85 % of the limit, 3,482 MiB; anonymous memory at or below 70 %, 2,867 MiB; zero
`memory.events` max, oom and oom_kill; no swap. Total, anonymous and page-cache peaks are
reported separately because they mean different things (the first round's build cells
recorded only the total; anonymous and page-cache figures come from the later rounds): anonymous memory is what the
workload needs, page cache is what the kernel kept of the files it wrote.

**Semantics did not move.** Every cell of every profile gave the same answer: the workspace
suite 1,317 passed / 0 failed / 13 ignored in 67 binaries, selfhost 38 of 38, every mutant
the same verdict and tier. No cell anywhere had an OOM kill, a limit event or swap.

| Workload (median of n) | P1 | P4T4 | P6 (6 CPUs, 6 jobs, 4 threads) |
| --- | --- | --- | --- |
| cold workspace build | 97.5 s (4) | **26.9 s (3), 3.6×** | 19.2 s (4) |
| incremental rebuild, one `nazm-core` file | 16.0 s (4) | **4.7 s (3), 3.4×** | 3.3 s (4) |
| worst total / anonymous peak, build | 3,328 / 375 MiB | 3,311 / 1,050 MiB | **3,658** / 1,302 MiB |
| workspace suite | 294.4 s (3) | **97.0 s (3), 3.03×** | 96.9 s (3) |
| worst total / anonymous peak, suite | 2,704 / 354 MiB | 2,857 / 359 MiB | 2,944 / 362 MiB |
| selfhost suite | 131.2 s (2) | **38.1 s (2), 3.44×** | 38.0 s (2) |
| worst total / anonymous peak, selfhost | 764 / 100 MiB | 1,076 / 303 MiB | 1,102 / 287 MiB |

**What decided it.** The suites scale with *test threads*, not with the CPU quota: P4 with
two threads ran the suite in 146.6 s and P6 with two in 146.7 s, P4 with one thread in
270.2 s. P6's extra quota helps compilation only, and its incremental rebuild crossed the
total gate in all four measurements (3,506–3,658 MiB) — six concurrent `rustc` processes'
anonymous memory on top of 2.3 GiB of page cache. P1's own worst build total, 3,328 MiB, is
above P4T4's: the total is mostly page cache, which is why anonymous memory is reported
beside it. Where P4T4 and P6 tie, the rule was the lower-resource profile. P2 (1.9×) and the one- and two-thread P4 variants were measured in
the first round and dropped.

**Mutation stays P1.** One fast tier-1 mutant, `n13-a-vec-has-equality`:

| | wall | verdict | total / anonymous / page cache |
| --- | --- | --- | --- |
| P1 | 374.9 s | caught, tier 1 | 2,998 / 373 / 2,630 MiB |
| P4T4 | 130.8 s | caught, tier 1 | **3,623** / 868 / 2,642 MiB |
| 4 CPUs, 2 jobs, 4 threads | 156.7 s | caught, tier 1 | **3,853** / 619 / 3,292 MiB |

Both parallel profiles crossed the total gate. The total is dominated by page cache — a
campaign holds a tree copy, a target directory and every test binary it built — and it is
not monotonic in parallelism: halving the jobs lowered anonymous memory by 250 MiB and the
total *rose* by 230 MiB. The gate was not changed after this evidence appeared, so the
default did not move and **N14.1 claims no mutation speedup.** Accelerating mutation needs
its own experiment on how page cache and the container's memory limit interact, not a
looser gate.

**The defaults.** `contained tests` and `contained selfhost` take P4T4; `mutate`,
`bootstrap`, `release` and `run` stay P1; `bench` is P1 permanently. `--profile p1`
reproduces any older result. All build-cell and mutation numbers above are direct paired
measurements on the current tree; the per-workload speedups are measured, not derived.

**The final runs, on the frozen tree that was then committed unchanged, each under its
adopted default:** the workspace suite at P4T4 in 116 s of container time (1,321 passed,
the four new tests included), selfhost at P4T4 in 45 s, the xtask lifecycle suite 13 of
13, a frozen seven-mutant P1 sample with every verdict and tier as established (five at
tier 1, two at tier 2, no timeout, every source restored to its digest), and the bootstrap
at P1 in 52 s with `0e1a40e6…` unchanged.

## The CPU provider's SIMD path, measured (Gate 3H, 2026-10-11)

`nazm accel --provider cpu`, 8,000,000 elements, `--no-check`, the median `run_ms` of seven runs
— the pool's work alone, not the build or the files — with LLVM's vectoriser (the default) and
without it (`--scalar`). Apple M1 Pro, 10 cores, 10 threads; Apple clang 21.0.0; the commit that
filed this section (Gate 3H). The kernels: `square` (`Int`, `x * x`, checked), `axpy` (`Float32`,
`2.5 * a + b`, a zip) and `poly` (`Float64`, a square root and a division).

| kernel | element | vectorised | scalar | what LLVM did with the loop |
| --- | --- | --- | --- | --- |
| `square` | `Int` | 8.55 ms | 8.96 ms | **not vectorised**: checked arithmetic leaves the element function early on overflow |
| `axpy` | `Float32` | 5.07 ms | 4.95 ms | vectorised, 4 lanes, interleaved 4 |
| `poly` | `Float64` | 6.20 ms | 7.13 ms | vectorised, 2 lanes, interleaved 4 |

The two builds are within each other's spread (minimum to maximum over the seven runs: 6.4–12.8,
4.1–6.8, 5.8–11.8 ms). Ten threads over 64 to 128 MB of elements are bound by memory bandwidth,
not arithmetic, so the lanes LLVM made have nothing to win here. **No SIMD speed-up is claimed**;
what is shown is that the path exists — the float loops vectorise and agree with the interpreter
bit for bit either way (`accel_providers.rs`) — and that this workload does not profit from it.
A compute-bound kernel, or one thread, would be the next measurement.

## Gate 4 light: a small cross-language set, measured (2026-10-11)

What Gate 4 light set out to measure, and why so little: three programs already in
`bench/programs/`, each against references written **statement for statement** in the other languages
(`bench/reference/`), because a different algorithm would measure the algorithm. `floor` does nothing
and measures what a process costs to start; `sieve` is the program this file already compared with C
and Python; `channels` hands 50,000 integers through a channel of capacity one from one task to
another — the synchronisation the concurrency model rests on, and the one shape a Go service lives on.
Chosen for the C, Rust, Go and Python rows of `v1-competitor-map.md`; Zig and Julia are **unmeasured**,
not installed here.

`python3 bench/cross.py NAZM OUT` (in the tree; results in `target/gates/v1/bench/cross.json`). Apple M1
Pro, 10 cores, macOS (Darwin 27.2); `nazm` 1.0.0 built `--release` from the compiler of `734443e`;
Apple clang 21.0.0; rustc 1.98.1; go 1.27.1; Python 3.14.8. Every executable printed the program's
`.expected` answer before it was timed. Three unmeasured warm-up runs, then 21 runs, each the wall
clock around a whole process; the median, the extremes and the interquartile range. Build time is
measured apart from run time, five builds each. Not controlled: thermal state, other processes,
frequency scaling.

| program | variant | arithmetic | run, median | min–max | IQR | peak RSS | build, median |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| floor | Nazm, LLVM `-O2` | checked | 3.86 ms | 3.29–8.81 | 0.98 | 1.7 MiB | 151 ms cold |
| floor | Nazm, Cranelift | checked | 3.87 ms | 3.65–5.23 | 0.46 | 1.7 MiB | 262 ms cold |
| sieve | Nazm, LLVM `-O2` | checked, bounds-checked | 5.82 ms | 5.36–7.33 | 0.54 | 6.9 MiB | 178 ms cold, 84 ms warm |
| sieve | Nazm, Cranelift | checked, bounds-checked | 7.78 ms | 7.20–8.82 | 0.53 | 6.9 MiB | 265 ms cold |
| sieve | C, `clang -O2` | unchecked | 4.81 ms | 4.34–6.30 | 0.58 | 4.8 MiB | 81 ms |
| sieve | Rust, `rustc -O -C overflow-checks=on` | checked, bounds-checked | 5.65 ms | 5.17–8.04 | 0.41 | 7.0 MiB | 173 ms |
| sieve | Go, `go build` | wrapping, bounds-checked | 8.48 ms | 7.64–9.72 | 0.73 | 16.9 MiB | 64 ms warm |
| sieve | Python 3.14 | unbounded | 78.1 ms | 75.2–85.5 | 3.80 | 19.1 MiB | — |
| sieve | Nazm, interpreter | checked | 274 ms | 268–284 | 8.94 | 11.5 MiB | — |
| channels | Nazm, LLVM `-O2` | checked | 233 ms | 226–260 | 17.0 | 1.9 MiB | 302 ms cold, 81 ms warm |
| channels | Nazm, Cranelift | checked | 238 ms | 234–358 | 8.47 | 1.9 MiB | 258 ms cold |
| channels | Go, `go build` | wrapping | 11.0 ms | 9.82–13.5 | 1.49 | 4.3 MiB | 63 ms warm |
| channels | Python 3.14, threads | unbounded | 407 ms | 391–519 | 32.4 | 14.5 MiB | — |
| channels | Nazm, interpreter | checked | 266 ms | 256–285 | 9.95 | 6.5 MiB | — |

**What it shows.**

- **The sieve is not a compute comparison.** Every native variant finishes within about 1 to 5 ms
  of a process that does nothing (Nazm's `floor`, 3.9 ms), so the column is mostly process start-up.
  It says only that on this program the natively compiled variants land within a few milliseconds of
  one another and an order of magnitude ahead of CPython. It does **not** say Nazm matches Rust or C,
  or beats Go: a larger input is the measurement that would.
- **Nazm's channel hand-off is about 21 times slower than Go's here** — 233 ms against 11 ms for
  50,000 hand-offs, about 4.6 µs each against 0.2 µs, on this workload. The interpreter is within 15 %
  of the native builds, which **suggests** the cost is the runtime's hand-off — each send and receive a
  wait and a wake on the pool — rather than the code generated around it; that is a hypothesis, not
  profiled. It is a measured weakness of this workload under the 1.0 runtime, stated as one.
  CPython's threads are slower again, at 407 ms.
- **Builds.** A cold Nazm build (`--no-cache`, the runtime compiled with the program) took 150 to 300
  ms; with its object cache warm, 81 to 84 ms — beside `clang`'s 81 ms, `rustc`'s 173 ms, both from
  source, and Go's 63 ms with its build cache warm. Like with like is the warm rows with Go's.
- **Memory.** Nazm's native programs held 1.7 to 6.9 MiB at peak, in the range of C's and Rust's and
  below Go's and CPython's on these programs.

**What it does not show.** Nothing about a language as a whole, nothing about a larger input or
another machine, and nothing about server throughput, latency under load, task scalability, numeric
kernels or memory over time — each its own measurement, none taken. A result inside `cargo xtask
bench`'s 25 % regression threshold is a statement about Nazm against its own baseline, never about a
competitor. No aggregate score is derived.

## The optimisation pass, and what it was based on

One pass, chosen from a profile rather than from intuition. `sample` on the release
binary running `bench/programs/arith.nz` — a loop doing nothing but arithmetic on five
locals — attributed **81 of 277 samples on the evaluation thread (29%)** to looking up
variable names:

| | samples |
| --- | ---: |
| `RandomState::hash_one::<String>` | 43 |
| SipHash `Hasher::write` | 23 |
| `memcmp` (hash-map key comparison) | 15 |
| `Interpreter::eval` (the dispatch itself) | 122 |
| `Interpreter::block` | 26 |
| `drop_glue::<Value>` | 20 |
| `Interpreter::binary` | 15 |

The environment was `Vec<HashMap<String, Value>>`, so every variable read hashed a
string. A frame holds a handful of bindings and the checker refuses two of one name in
one scope, so the map was replaced with a short association list scanned linearly.

Measured against the recorded baseline, same machine, minutes apart:

| Program | before | after | |
| --- | ---: | ---: | ---: |
| `arith/interpret` | 876.7 ms | 423.3 ms | **2.07×** |
| `calls/interpret` | 908.8 ms | 647.3 ms | **1.40×** |
| `sieve/interpret` | 467.0 ms | 294.2 ms | **1.59×** |
| `sequences/interpret` | 290.0 ms | 228.0 ms | 1.27× |

Larger than the 29% the profile accounted for, because removing the hashing also removes
the per-lookup setup and touches less memory. Nothing measured got slower.

Re-profiling afterwards: SipHash is absent, and the remaining time is the `eval` dispatch
itself (65 of 119 non-idle samples), `block` (15), `memcmp` from the linear scan (15),
`binary` (11) and dropping `Value` (10). **The next pass would have to attack the
dispatch**, which means resolving names to slot indices at check time — a much larger
change, and not one to start without a reason beyond "it is next in the profile".

---

## The claim, stated so a hostile reader can check it

> Nazm compiles through LLVM for release builds, so on scalar single-threaded code it
> targets **parity with C, Rust, and Zig — not a win**.
>
> Where Nazm is designed to win:
> - **Layout-bound workloads**, measured against **both idiomatic Rust and hand-written SoA
>   Rust**. Beating only idiomatic Rust measures a different representation, not a better
>   compiler.
> - **Allocation-heavy workloads vs Go**: throughput and p99.9 latency, no GC.
> - **Scripts vs Python**.
>
> Nazm does not claim to beat C on scalar code.

**All numeric targets are provisional until baselines are measured.** An earlier draft
asserted "geomean within 1.05× of Rust and 1.10× of C" and "any loss beyond 1.2× is a
tracked bug". Those are removed rather than left standing: there is no measured
distribution to set them against, so they were decoration.

## Where the headroom actually is

Ranked by expected payoff. Only the first is a genuine differentiator.

| Lever | Expected payoff | Against | Confidence |
| --- | --- | --- | --- |
| Data-oriented layout selection (auto SoA, field reorder, hot/cold split) | large on layout-bound code | C, Rust, Zig, Go | the one real unlock — and unproven |
| Escape analysis + region/arena inference, no GC | large on allocation-heavy code; p99.9 latency | Go, Java, Python | high |
| Comptime + whole-program specialisation | moderate | Go interfaces, C++ vtables | medium-high |
| No-alias from the ownership model | small | C | medium — Rust has this and has struggled to cash it |
| Runtime quality (scheduler, allocator, no false sharing) | tail latency, not throughput | Go | medium |
| PGO / JIT respecialisation | moderate, branchy code | everyone | expensive, stage late |
| Auto-vectorisation | ~zero as a differentiator | nobody | **do not market this.** LLVM already does it; wins attributed to it are usually the layout lever giving the vectoriser something it can use |

Avoiding LLVM's compile-time cost is a **compile-time** lever. It does not belong in a
runtime performance claim, and Cranelift output is meaningfully slower than LLVM `-O2`.

## What will make Nazm slower than C for a long time

The standard library. A young `HashMap` loses to `hashbrown`, and library quality compounds
across a whole program.

An earlier draft said "real programs are 80% library calls" and predicted a three-year
disadvantage. Both are removed — the percentage was unsupported and the duration was a
guess presented as a forecast.

## Measurement rules

1. **Layout wins are measured against hand-written SoA Rust**, not only idiomatic Rust.
2. **Compile time and runtime are reported separately.** They trade against each other.
3. **Agent development efficiency is reported separately from both**, under
   [`evaluation.md`](research/evaluation.md). Go is a runtime reference there, not an arm.
4. **The task-memory benchmark states its terms**: task states distinguished (created /
   parked / runnable / running), stack allocation strategy, lazy commit, **RSS measured
   rather than virtual reservation**, page size recorded per platform.
5. Every published figure carries the machine, toolchain version, and commit hash.
6. **An external comparator must do equivalent work and produce the same result**, and is
   not timed at all if its answer differs from the Nazm program's. `xtask/src/bench.rs`
   enforces this rather than trusting it: a reference program has to reproduce the case's
   `.expected` output before a single measurement is taken. *(Absorbed 2026-09-21 from the
   Era-1 contract §12, which is otherwise retired.)*

## R1, 5b.10: the cross-language comparison

What it measures: three small programs, each written once per language in `bench/compare/<lang>/`,
idiomatically and as short as is natural there, not statement for statement. `hello` prints one
line and measures what a process costs to start; `fib` is recursive `fib(35)`, call overhead and
integer arithmetic; `words` reads a 13 MB file of 2,000,000 words (`bench/compare/gen_words.py`, a
fixed-seed xorshift generator, so the file is the same on every Python), counts them with the
language's standard hash map and prints the number of distinct words and the ten most frequent.
Every program must print the expected output (`bench/compare/words.expected` for `words`) before
it is timed; one that does not is recorded as not measured, and an absent toolchain as absent.
Each language is built with its usual release flags, recorded in the output. C has no standard
hash map, so its `words` carries a short open-addressing table of its own. It is re-run for each
publication.

`python3 bench/compare/compare.py NAZM OUT_DIR` writes `OUT_DIR/compare.json` and
`OUT_DIR/compare.md` and nothing outside `OUT_DIR`. Run time is `hyperfine --warmup 2 --runs 10
--shell=none` (3 runs for a program whose checking run took over 2 s); peak memory is the maximum
resident set size of one run from `/usr/bin/time -l`; build time is the median of three builds after
one unmeasured build, so each toolchain's caches of its own standard library are warm — Nazm builds
with `--no-cache`, every unit and the runtime compiled each time, and Go's build cache may reuse the
package itself; LOC counts non-blank lines that are not wholly a comment. *Since R1.5 (1.2)* Nazm's
build is two rows: `nazm build --opt-level 2` with `--no-cache` as above, and `(user cache warm)`,
whose user cache (D12) the unmeasured build fills and whose project store is emptied before every
build, so the program's own units are compiled each time and the runtime's and `@std`'s are reused —
what a new project costs once Nazm has built anything on the machine. Both caches are under
`OUT_DIR/work`; the tables below predate the second row, which *R1.5 1.2* measures.

Measured 2026-10-15 on an Apple M1 Pro, 10 cores, 32 GiB, macOS 27.2, with `nazm` 0.10.0 — the
release binary, built `--release` from `403aa68d` — and Apple clang 21.0.0, go 1.27.1, rustc 1.98.1,
Zig 0.17.0, OpenJDK 27, .NET SDK 10.0.402 (installed by `dotnet-install.sh` in `~/.dotnet`, which
the script finds), Python 3.14.8, Ruby 4.0.7, Node 24.13.0, Bun 1.3.10, Swift 6.4, Free Pascal
3.2.2, GNAT 16.1.0, hyperfine 2.0.0. Every program printed the expected output before it was timed.
The host is not controlled: thermal state and frequency scaling reach every number.

**hello**

| language | variant | LOC | run median (ms) | run min–max (ms) | peak RSS (KiB) | binary (KiB) | build median (ms) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Nazm | nazm build --opt-level 2 | 1 | 2.3 | 2.1–2.5 | 1744 | 35 | 176 |
| Nazm | nazm run (interpreter) | 1 | 4.1 | 4.1–4.7 | 6480 | — | — |
| C | clang -O2 | 5 | 2.2 | 1.8–2.5 | 1744 | 33 | 70 |
| C++ | clang++ -O2 | 4 | 1.9 | 1.9–2.5 | 1728 | 35 | 533 |
| Go | go build | 5 | 2.9 | 2.8–3.0 | 4400 | 2373 | 62 |
| Rust | rustc -C opt-level=3 | 3 | 2.2 | 2.1–2.3 | 1872 | 458 | 136 |
| Zig | zig build-exe -O ReleaseFast | 4 | 2.5 | 2.4–2.5 | 1872 | 388 | 7338 |
| Java | javac + java | 5 | 29.8 | 29.2–30.3 | 39088 | — | 288 |
| C# | dotnet build -c Release | 1 | 32.4 | 32.2–32.8 | 41808 | 122 | 768 |
| Python | python3 | 1 | 25.0 | 24.8–25.4 | 14256 | — | — |
| Ruby | ruby | 1 | 42.2 | 41.6–43.1 | 17872 | — | — |
| JavaScript | node | 1 | 30.5 | 30.3–31.6 | 45056 | — | — |
| TypeScript | bun | 1 | 11.2 | 11.0–11.4 | 20880 | — | — |
| Swift | swiftc -O | 1 | 2.0 | 1.9–2.0 | 1968 | 49 | 239 |
| Pascal | fpc -O3 | 4 | 2.1 | 2.1–2.2 | 2000 | 424 | 101 |
| Ada | gnatmake -O2 | 5 | 2.7 | 2.6–2.7 | 1920 | 424 | 966 |

**fib**

| language | variant | LOC | run median (ms) | run min–max (ms) | peak RSS (KiB) | binary (KiB) | build median (ms) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Nazm | nazm build --opt-level 2 | 6 | 55.3 | 55.2–55.4 | 1744 | 35 | 207 |
| Nazm | nazm run (interpreter) | 6 | 5201.6 | 5186.2–5268.6 | 6864 | — | — |
| C | clang -O2 | 6 | 35.2 | 35.2–35.6 | 1712 | 33 | 69 |
| C++ | clang++ -O2 | 5 | 35.3 | 35.2–35.8 | 1728 | 35 | 514 |
| Go | go build | 11 | 39.6 | 39.4–40.0 | 4416 | 2373 | 61 |
| Rust | rustc -C opt-level=3 | 6 | 35.7 | 35.5–36.3 | 1888 | 459 | 142 |
| Zig | zig build-exe -O ReleaseFast | 10 | 35.9 | 35.9–36.1 | 1920 | 388 | 7344 |
| Java | javac + java | 8 | 59.9 | 59.6–60.9 | 39248 | — | 292 |
| C# | dotnet build -c Release | 2 | 79.9 | 79.7–81.7 | 41808 | 122 | 772 |
| Python | python3 | 3 | 1217.6 | 1215.7–1226.8 | 14272 | — | — |
| Ruby | ruby | 4 | 981.8 | 975.0–985.8 | 17792 | — | — |
| JavaScript | node | 4 | 135.8 | 135.4–137.4 | 48816 | — | — |
| TypeScript | bun | 4 | 66.9 | 66.7–67.6 | 26896 | — | — |
| Swift | swiftc -O | 4 | 44.7 | 44.6–45.1 | 2080 | 49 | 250 |
| Pascal | fpc -O3 | 8 | 74.3 | 74.2–74.8 | 2016 | 424 | 108 |
| Ada | gnatmake -O2 | 9 | 13.3 | 13.2–13.3 | 1952 | 473 | 1015 |

**words**

| language | variant | LOC | run median (ms) | run min–max (ms) | peak RSS (KiB) | binary (KiB) | build median (ms) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Nazm | nazm build --opt-level 2 | 19 | 188.0 | 187.1–190.0 | 19696 | 103 | 1097 |
| Nazm | nazm run (interpreter) | 19 | 25868.2 | 25742.9–25901.6 | 35312 | — | — |
| C | clang -O2 | 41 | 73.9 | 73.6–74.2 | 15648 | 33 | 78 |
| C++ | clang++ -O2 | 18 | 159.5 | 157.9–160.7 | 2336 | 57 | 792 |
| Go | go build | 26 | 89.0 | 88.2–92.6 | 62768 | 2408 | 62 |
| Rust | rustc -C opt-level=3 | 15 | 65.0 | 64.7–65.8 | 15216 | 483 | 315 |
| Zig | zig build-exe -O ReleaseFast | 24 | 47.6 | 47.5–47.8 | 15280 | 404 | 8435 |
| Java | javac + java | 18 | 388.3 | 386.5–392.6 | 221808 | — | 361 |
| C# | dotnet build -c Release | 10 | 272.4 | 270.7–282.6 | 197296 | 122 | 766 |
| Python | python3 | 6 | 250.2 | 248.6–252.9 | 157328 | — | — |
| Ruby | ruby | 3 | 349.6 | 348.5–354.4 | 139712 | — | — |
| JavaScript | node | 8 | 377.0 | 373.8–387.4 | 304464 | — | — |
| TypeScript | bun | 8 | 292.2 | 289.6–296.9 | 243248 | — | — |
| Swift | swiftc -O | 11 | 484.3 | 481.9–486.6 | 183040 | 58 | 795 |
| Pascal | fpc -O3 | 31 | 590.9 | 589.5–592.7 | 38592 | 2558 | 2482 |
| Ada | gnatmake -O2 | 56 | 248.6 | 246.7–251.2 | 3040 | 696 | 3439 |

Toolchains:

- nazm: nazm 0.10.0
- clang: Apple clang version 21.0.0 (clang-2100.3.34.2)
- go: go version go1.27.1 darwin/arm64
- rustc: rustc 1.98.1 (48a229cea 2026-09-01)
- zig: 0.17.0
- java: openjdk version "27" 2026-09-15
- dotnet: 10.0.402
- python3: Python 3.14.8
- ruby: ruby 4.0.7 (2026-09-15 revision 229531a6cf) +PRISM [arm64-darwin27]
- node: v24.13.0
- bun: 1.3.10
- swiftc: Apple Swift version 6.4 (swiftlang-6.4.0.34.1 clang-2100.3.34.1)
- fpc: 3.2.2
- gnat: GNATMAKE 16.1.0
- hyperfine: hyperfine 2.0.0

**What it shows.**

- **`hello`**: every natively compiled program, Nazm's included, starts and exits in 1.9 to 2.9 ms;
  the runtimes with a virtual machine or interpreter take 11 to 42 ms. Nazm's native binary is
  35 KiB, beside C's 33 KiB and Go's 2.3 MiB.
- **`fib`**: Nazm's `-O2` build took 55.3 ms against 35.2 to 35.9 ms for C, C++, Rust and Zig,
  39.6 ms for Go, 44.7 ms for Swift, 59.9 ms for Java and 79.9 ms for C# — about 1.6 times C's time
  on this program (1.9 times before 5b.8: 67.0 ms in the 2026-10-14 run). Nazm's arithmetic is
  checked and every call checks the stack; C's, C++'s, Zig's (`ReleaseFast`) and Go's arithmetic is
  not checked. 5b.8 returns a function's failure in a register beside its result and lays the
  failure paths out cold (`docs/internal/architecture.md` §7.106, *The failure bit*); C's 35 ms also comes
  from clang turning one of the two recursive calls into a loop, which a checked `+` cannot allow.
  Ada's 13.3 ms is below C's, most likely because GCC transforms this recursion further (not
  inspected). The interpreter took 5.2 s, about four times CPython's 1.2 s.
- **`words`**: Nazm's `-O2` build took 188.0 ms (531 ms before 5b.9's work: `text_split` and
  `text_lines` without a slice per byte, the map remembering the entry `m[k]` found, its vectors
  read once a probe, a field read as an operand borrowed): faster than Ada (249 ms), Python
  (250 ms), C# (272 ms), TypeScript (292 ms), Ruby, JavaScript, Java, Swift and Pascal; about 2.5
  times C's 74 ms and 2.9 times Rust's 65 ms, slower than Zig (48 ms), Go (89 ms) and C++ (160 ms).
  It held 19 MiB at peak. The interpreter took 26 s and needs `--max-iterations` raised: under the
  default limit it stops with `N0402`.
- **Lines of code**: Nazm's three programs are 1, 6 and 19 lines — the same order as Rust's (3, 6,
  15) and C++'s (4, 5, 18), longer than Python's and Ruby's (`words` in 6 and 3), shorter than C's
  41 and Ada's 56 for `words`.

**What it does not show.** Nothing about a language as a whole, another machine or a larger input;
three programs are not a suite, and no aggregate score is derived. Idiomatic programs differ in
algorithm and library: the `words` column compares each language's ordinary way of writing the
task, not one algorithm.

## R1.5, D11: `nazm run` compiles — measured 2026-10-15

`nazm run` builds with Cranelift (`--opt-level 2`'s `speed`) and runs the executable; `nazm run
--interpret` is the interpreter that `nazm run` was until this change, unchanged. Measured on
`bench/compare/nazm/fib.nz` (`fib(35)`) with a release build of the change, on the Apple M1 Pro
above, `hyperfine 2.0.0 -N`, five runs after one warm-up:

| command | mean | min–max |
| --- | ---: | ---: |
| `nazm run --interpret fib.nz` (before: what `nazm run` did) | 5.239 s | 5.232–5.243 s |
| `nazm run fib.nz`, the project's object store warm | 0.173 s | 0.169–0.184 s |
| `nazm run fib.nz`, `.nazm/` removed before each run | 0.741 s | 0.729–0.755 s |

Of the warm 173 ms, the executable itself takes 85 ms and the build — load, check, lower, Cranelift,
link — about 88 ms; a warm `nazm build --backend cranelift` of the same file takes 85 ms at
`--opt-level 0` and at `2`, so the faster code costs nothing in the build here. The cold row compiles
the runtime with `clang` each time; caching that per user (R1.5, D12) is what it waits for. Peak
memory rises from 6.7 MiB to 38 MiB: the compiler's, not the program's.

## R1.5 D14: dead-stripping, measured (2026-10-15)

What changed (`docs/internal/architecture.md` §7.114): a hosted executable is linked with `-dead_strip` on
macOS and iOS, and with `--gc-sections` over `-ffunction-sections -fdata-sections` objects on Linux
and Android, so what nothing reachable from the entry calls — an `@std` function the program never
names, a runtime part only another service uses — is left out.

The executables of `bench/compare/nazm/*.nz`, built `--no-cache` with the release binary before
(`dd362e77`) and after the change, on an Apple M1 Pro, macOS 27.2, Apple clang 21.0.0; bytes:

| program | backend | `-O0` before | `-O0` after | `-O2` before | `-O2` after |
| --- | --- | ---: | ---: | ---: | ---: |
| hello | LLVM | 35,472 | 34,432 | 35,648 | 34,400 |
| hello | Cranelift | 116,304 | 34,768 | 116,304 | 34,768 |
| fib | LLVM | 36,296 | 34,920 | 36,328 | 34,904 |
| fib | Cranelift | 116,432 | 35,344 | 116,416 | 35,312 |
| words | LLVM | 125,056 | 70,720 | 105,728 | 61,184 |
| words | Cranelift | 197,232 | 75,168 | 197,216 | 74,816 |

`words`, which imports four standard modules, lost 42% at `-O2`; a Cranelift build, which links
every runtime part, lost 62 to 70%; `hello` and `fib` are now within 1 KiB of each other under both
backends, the rest being the Mach-O headers and page alignment. Every program printed the expected
output. Linux (`--gc-sections`) was not measured on this host: its arguments are covered by
`backend::tests`, and its sizes are for the contained gate to record.

## R1.5 1.2: Nazm's build, uncached and from a warm user cache, measured (2026-10-15)

`fib.nz` and `words.nz` from `bench/compare/nazm/`, `--opt-level 2`, with the release binary of
`efde17f9`, `hyperfine -N --runs 15 --warmup 2`, interleaved per program, the project store emptied
before every run (`--prepare`). Four builds: `--no-cache` (the comparison's first row); a fresh
project with the user cache off (`NAZM_USER_CACHE_DIR=`, what every new project paid before D12); a
fresh project with the user cache warm (the comparison's second row, after D12); and, for
reference, a rebuild with both stores warm. Medians, in ms:

| program | `--no-cache` | fresh project, before D12 | fresh project, user cache warm | both stores warm |
| --- | ---: | ---: | ---: | ---: |
| fib | 237.5 | 292.3 | 209.3 | 109.3 |
| words | 1562.6 | 1691.3 | 950.4 | 107.6 |

A new project's `words` now builds in 56% of the time it took before D12 (39% less than
`--no-cache`), since its four `@std` modules and the runtime are no longer compiled; `fib`, whose
only shared unit is the runtime, saves 83 ms against the fresh build and 28 ms against
`--no-cache`, the rest of its time being its own unit, the entry, the link and the `clang -###`
probe a cached build makes. The host was loaded by other work throughout (load average 8 to 20 on
10 cores), so the absolute numbers are above the 0.10.0 run's 207 and 1097 ms for `--no-cache`; the
columns were measured interleaved, so their ratios are the result. `python3 bench/compare/compare.py`
on the same host and hour gave the two Nazm rows as 297 and 219 ms (`fib`) and 1564 and 1289 ms
(`words`), median of three each; its output was checked for both.

## R1.5 3.3: word frequency without a split list, measured (2026-10-15)

What changed: `for w in s.split(sep)` builds no list — it is lowered through `text_split_end` and
`text_split_next`, which find each piece as `text_split` does (`8e871bb7`) — and a one-byte
separator has its own loop, whose only check each step is the bound (`R1.5 3.3`, the commit after
it). Before that change, a profile over twenty million words put 20% of the time in allocating and
freeing each line's list (`openspec/changes/performance-leadership/design.md`).

`bench/compare/nazm/words.nz` on the comparison's input (`gen_words.py`), built `--opt-level 2`
(LLVM) by release binaries of each tree, `hyperfine -N --warmup 3 --runs 15`, interleaved, on an
Apple M1 Pro, macOS 27.2, Apple clang 21.0.0, with other work running; every run printed
`words.expected`:

| tree | mean | ± σ | peak memory |
| --- | ---: | ---: | ---: |
| before (`c86f2f81`) | 189.0 ms | 1.9 ms | 19.4 MiB |
| no list (`8e871bb7`) | 151.0 ms | 3.3 ms | 19.2 MiB |
| and the one-byte loop | 143.1 ms | 1.6 ms | 19.2 MiB |

24% less time; memory unchanged, since each word was already a view of its line. Linking every
unit with LTO (`clang -flto`) was tried and gave 3.4% more, so the remaining cost is in the
operations — the byte scan, the map's probe and update, the string comparison — not in the calls
between modules. C (73.9 ms) and Rust (65.0 ms) from the 0.10.0 run are 1.9× and 2.2× ahead.

## R1.5: the comparison re-run, measured (2026-10-15)

`python3 bench/compare/compare.py` with the release binary of `71858468` (R1.5 D1–D12, D14 and 3.3),
on a quiet host — no other build, test or agent running — with `DOTNET_ROOT` set so C# is measured.
`bench/compare/nazm/words.nz` is now ten lines: no `use` (D9) and `counts.top(10)` (D10) in place of
sorting every key, which is also faster (140 → 132 ms). Where Nazm stands: first or tied on
`hello`'s run time, lines and (with C) size; `fib` behind C, C++, Rust, Zig, Go, Swift and Ada
(Ada's GCC build takes 13 ms, an outlier worth studying); word frequency behind Zig, Rust, C and
Go, ahead of C++, C#, Java, Swift, Python, Ruby, JavaScript, TypeScript, Pascal and Ada, and the
shortest compiled program. The target (`openspec/changes/performance-leadership`) is not met.

Host: Apple M1 Pro, 10 CPUs, 32 GiB, macOS 27.2 (Darwin 27.2.0, arm64); 2026-10-15. Not controlled.

#### hello

| language | variant | LOC | run median (ms) | run min–max (ms) | peak RSS (KiB) | binary (KiB) | build median (ms) | status |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| Nazm | nazm build --opt-level 2 | 1 | 2.0 | 1.9–2.2 | 1744 | 34 | 177 | measured; output checked |
| Nazm | nazm build --opt-level 2 (user cache warm) | 1 | 1.9 | 1.8–1.9 | 1744 | 34 | 158 | measured; output checked |
| Nazm | nazm run (interpreter) | 1 | 7.1 | 6.9–7.5 | 8768 | — | — | measured; output checked |
| C | clang -O2 | 5 | 1.9 | 1.8–1.9 | 1760 | 33 | 67 | measured; output checked |
| C++ | clang++ -O2 | 4 | 2.2 | 2.0–2.3 | 1744 | 35 | 526 | measured; output checked |
| Go | go build | 5 | 2.9 | 2.9–3.1 | 4336 | 2373 | 62 | measured; output checked |
| Rust | rustc -C opt-level=3 | 3 | 2.2 | 2.1–2.3 | 1936 | 432 | 111 | measured; output checked |
| Zig | zig build-exe -O ReleaseFast | 4 | 2.4 | 2.4–2.6 | 1904 | 388 | 7318 | measured; output checked |
| Java | javac + java | 5 | 30.3 | 29.9–34.4 | 39072 | — | 285 | measured; output checked |
| C# | dotnet build -c Release | 1 | 32.6 | 32.3–32.7 | 41808 | 122 | 735 | measured; output checked |
| Python | python3 | 1 | 25.1 | 24.6–25.7 | 14304 | — | — | measured; output checked |
| Ruby | ruby | 1 | 42.2 | 41.9–42.3 | 17936 | — | — | measured; output checked |
| JavaScript | node | 1 | 30.4 | 30.3–31.6 | 44960 | — | — | measured; output checked |
| TypeScript | bun | 1 | 11.1 | 10.9–11.5 | 20912 | — | — | measured; output checked |
| Swift | swiftc -O | 1 | 1.9 | 1.9–2.0 | 1968 | 49 | 240 | measured; output checked |
| Pascal | fpc -O3 | 4 | 2.1 | 2.1–2.1 | 2032 | 424 | 102 | measured; output checked |
| Ada | gnatmake -O2 | 5 | 2.9 | 2.7–3.2 | 1936 | 424 | 979 | measured; output checked |

#### fib

| language | variant | LOC | run median (ms) | run min–max (ms) | peak RSS (KiB) | binary (KiB) | build median (ms) | status |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| Nazm | nazm build --opt-level 2 | 6 | 55.4 | 55.2–55.9 | 1760 | 34 | 208 | measured; output checked |
| Nazm | nazm build --opt-level 2 (user cache warm) | 6 | 55.5 | 55.3–56.1 | 1776 | 34 | 161 | measured; output checked |
| Nazm | nazm run (interpreter) | 6 | 5247.1 | 5246.8–5266.8 | 8992 | — | — | measured; output checked |
| C | clang -O2 | 6 | 35.2 | 35.1–35.3 | 1744 | 33 | 68 | measured; output checked |
| C++ | clang++ -O2 | 5 | 35.4 | 35.2–35.8 | 1744 | 35 | 524 | measured; output checked |
| Go | go build | 11 | 39.7 | 39.5–40.2 | 4368 | 2373 | 62 | measured; output checked |
| Rust | rustc -C opt-level=3 | 6 | 35.6 | 35.5–35.7 | 1936 | 433 | 115 | measured; output checked |
| Zig | zig build-exe -O ReleaseFast | 10 | 36.2 | 35.9–37.0 | 1952 | 388 | 7310 | measured; output checked |
| Java | javac + java | 8 | 60.7 | 60.0–64.4 | 39136 | — | 294 | measured; output checked |
| C# | dotnet build -c Release | 2 | 80.0 | 79.8–81.2 | 41904 | 122 | 743 | measured; output checked |
| Python | python3 | 3 | 1219.1 | 1214.7–1231.1 | 14336 | — | — | measured; output checked |
| Ruby | ruby | 4 | 979.7 | 976.8–994.2 | 17904 | — | — | measured; output checked |
| JavaScript | node | 4 | 136.0 | 135.7–137.5 | 48800 | — | — | measured; output checked |
| TypeScript | bun | 4 | 67.0 | 66.6–67.2 | 26880 | — | — | measured; output checked |
| Swift | swiftc -O | 4 | 44.7 | 44.6–45.4 | 2080 | 49 | 254 | measured; output checked |
| Pascal | fpc -O3 | 8 | 74.6 | 74.3–74.8 | 2048 | 424 | 103 | measured; output checked |
| Ada | gnatmake -O2 | 9 | 13.2 | 13.2–13.3 | 1968 | 473 | 1022 | measured; output checked |

#### words

| language | variant | LOC | run median (ms) | run min–max (ms) | peak RSS (KiB) | binary (KiB) | build median (ms) | status |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| Nazm | nazm build --opt-level 2 | 10 | 132.5 | 132.2–134.7 | 19520 | 60 | 883 | measured; output checked |
| Nazm | nazm build --opt-level 2 (user cache warm) | 10 | 132.4 | 132.1–134.0 | 19520 | 60 | 644 | measured; output checked |
| Nazm | nazm run (interpreter) | 10 | 25110.1 | 24918.8–25373.7 | 36448 | — | — | measured; output checked |
| C | clang -O2 | 41 | 74.0 | 73.8–75.4 | 15664 | 33 | 78 | measured; output checked |
| C++ | clang++ -O2 | 18 | 159.5 | 158.4–160.9 | 2352 | 57 | 796 | measured; output checked |
| Go | go build | 26 | 89.0 | 88.4–90.9 | 62288 | 2408 | 64 | measured; output checked |
| Rust | rustc -C opt-level=3 | 15 | 66.2 | 65.7–66.8 | 15232 | 455 | 236 | measured; output checked |
| Zig | zig build-exe -O ReleaseFast | 24 | 47.8 | 47.6–48.3 | 15280 | 404 | 8173 | measured; output checked |
| Java | javac + java | 18 | 388.4 | 387.2–397.1 | 222048 | — | 353 | measured; output checked |
| C# | dotnet build -c Release | 10 | 273.8 | 272.2–277.3 | 197408 | 122 | 741 | measured; output checked |
| Python | python3 | 6 | 252.2 | 251.3–255.7 | 156992 | — | — | measured; output checked |
| Ruby | ruby | 3 | 351.3 | 350.4–354.8 | 139760 | — | — | measured; output checked |
| JavaScript | node | 8 | 380.7 | 373.9–383.8 | 304656 | — | — | measured; output checked |
| TypeScript | bun | 8 | 293.3 | 290.4–298.3 | 243792 | — | — | measured; output checked |
| Swift | swiftc -O | 11 | 486.7 | 483.1–490.3 | 183056 | 58 | 805 | measured; output checked |
| Pascal | fpc -O3 | 31 | 592.2 | 588.9–601.6 | 38624 | 2558 | 940 | measured; output checked |
| Ada | gnatmake -O2 | 56 | 248.3 | 245.6–250.2 | 3056 | 696 | 3021 | measured; output checked |

Toolchains:

- nazm: nazm 0.10.0
- clang: Apple clang version 21.0.0 (clang-2100.3.34.2)
- go: go version go1.27.1 darwin/arm64
- rustc: rustc 1.98.1 (48a229cea 2026-09-01)
- zig: 0.17.0
- java: openjdk version "27" 2026-09-15
- dotnet: 10.0.402
- python3: Python 3.14.8
- ruby: ruby 4.0.7 (2026-09-15 revision 229531a6cf) +PRISM [arm64-darwin27]
- node: v24.13.0
- bun: 1.3.10
- swiftc: Apple Swift version 6.4 (swiftlang-6.4.0.34.1 clang-2100.3.34.1)
- fpc: 3.2.2
- gnat: GNATMAKE 16.1.0
- hyperfine: hyperfine 2.0.0

## R1.5 3.1: the small-block heap, measured (2026-10-16)

What changed (`docs/internal/architecture.md` §7.119, runtime ABI 39): a hosted executable that calls no C
allocates through the runtime's small-block heap — per-thread lists of freed blocks of up to 512
bytes, at most 64 per size class — in place of C's `malloc` and `free`.

Three programs, each built `--opt-level 2` (LLVM) by release binaries of `24c09da6` (before) and
this change (after), `hyperfine -N --warmup 3 --runs 15`, interleaved, on an Apple M1 Pro, macOS
27.2, Apple clang 21.0.0, load average 4 to 7 from other agents; every pair printed the same
output, and `words` printed `words.expected`:

| program | before | after | peak memory before → after |
| --- | ---: | ---: | ---: |
| a loop building a string and a one-element list 5,000,000 times, one thread | 284.7 ± 4.5 ms | 115.4 ± 1.4 ms (2.5× faster) | 1.8 → 1.7 MiB |
| the same loop, Cranelift (`--backend cranelift`), ten runs | 393.3 ± 7.4 ms | 306.0 ± 1.6 ms (−22%) | — |
| four tasks each building 1,000,000 strings (thread-local lists) | 465.6 ± 58.7 ms | 390.1 ± 23.2 ms (−16%, noisy) | 2.1 → 2.0 MiB |
| `bench/compare/nazm/words.nz` | 118.7 ± 4.6 ms | 117.3 ± 2.3 ms (no change) | 19.2 → 19.2 MiB |

A profile of the first loop before the change put about 95% of its samples in `malloc` and `free`.
A program of tasks gains less because its lists are `thread_local`, whose every access on macOS is
a call through the thread-local descriptor (a plain-global prototype of the same loop measured
118 ms, a thread-local one 208 ms). Word frequency does not allocate in its loop since 3.3 —
each word is a view of its line — so the allocator cannot speed it; its remaining time is the
byte scan, the hash and the map's probe (3.2, 3.4). Memory: each small block carries a 16-byte
header, and a thread keeps at most 64 freed blocks per class (at most about 270 KiB a thread);
a test holds a producer and a consumer on two threads to about 2 MiB, where an unbounded list
reached 51 MiB. The x86_64 macOS build (under Rosetta) printed what the arm64 build printed, and the
Windows build links with MinGW-w64; the Windows host was down, so no Windows run is claimed.

## R1.5 3.4: whole-program optimisation, measured (2026-10-16)

What changed (`docs/internal/architecture.md` §7.120): an `-O2` LLVM build for macOS compiles every unit to
bitcode and links with ThinLTO, so the runtime and the standard library are optimised with the
program; the link keeps ThinLTO's cache in the project's `.nazm/lto`.

`bench/compare/nazm/*.nz` and the allocation loop of *R1.5 3.1*, built `--no-cache --opt-level 2`
by release binaries of `0deab3ef` (before, with 3.1) and this change (after), `hyperfine -N
--warmup 3 --runs 15`, interleaved, on an Apple M1 Pro, macOS 27.2, Apple clang 21.0.0, load
average about 8 from other agents; every pair printed the same output, `words` printed
`words.expected`:

| program | before | after | binary before → after |
| --- | ---: | ---: | ---: |
| `hello` | 2.1 ± 0.1 ms | 2.1 ± 0.1 ms | 51,312 → 34,648 B |
| `fib` | 44.8 ± 0.1 ms | 44.7 ± 0.1 ms | 51,976 → 35,208 B |
| `words` | 114.1 ± 0.3 ms | 103.6 ± 0.4 ms (−9.2%) | 76,880 → 86,728 B |
| `primes 1` | 171.7 ± 0.2 ms | 173.0 ± 0.2 ms (+0.7%) | 72,208 → 71,040 B |
| the allocation loop | 114.2 ± 0.1 ms | 81.0 ± 2.6 ms (−29%) | 51,600 → 34,776 B |

The build, `hyperfine -N --runs 10`: `--no-cache` `fib` 251.8 → 234.7 ms and `words` 960.7 →
840.2 ms (a bitcode object is cheaper to make than a machine object, and the link does the code
generation once); a rebuild with the project store warm, `fib` 86.6 → 88.2 ms and `words` 110.3 →
116.6 ms (+5.7%), the link's ThinLTO cache answering what it optimised before. A first attempt with
full LTO (`-flto=full`, no cache) measured `words` −5.5% and a warm rebuild 2.4× slower, which is why
it is ThinLTO with a cache. `fib` and `primes` are one unit's work and do not change; `words` is
now 1.6× C's 74 ms of the 0.10.0 run, from 1.8×. Not measured: Windows, which keeps per-unit
optimisation (MinGW's linker reads no bitcode). Two builds of the same program differ in their
`LC_UUID` and signature, before this change as after it (`ld64` hashes the temporary directory's
path into the UUID): byte-for-byte reproducibility is 7.2's to settle.

## Multicore: the parallel workload and the pool's default, measured (2026-10-15)

The comparison's first parallel program (`bench/compare/{nazm,c,go,rust}/primes.*`, performance
leadership's multicore focus): the primes below 3,000,000 counted by trial division, printing
216816, on W workers — Nazm tasks in a `scope` sending their counts on a channel, C pthreads, Go
goroutines on a buffered channel, Rust `std::thread::scope`. The numbers are dealt in blocks of
1,000, block b to worker b mod W. The first draft dealt single numbers (n ≡ w mod W); with W even
that gives every odd number, so every prime but 2, to the odd workers, and half the workers have
nothing to do in every language — so it measured the workload, not the languages.

**What was wrong in Nazm.** A first quick run of that draft showed Nazm at W = 8 using about two
processors (197% CPU). Two causes, one the draft's and one the runtime's: the draft left four of
eight tasks idle; and the pool started **four workers on every machine** (`NAZM_WORKERS`'s default
in `nz.pool_start`), where `architecture.md` §7.84 wrote the processors online. Tasks are placed
round robin and pinned (§7.84: no stealing, no preemption), so the four busy tasks of W = 8 fell
on two of the four workers. `spawn` itself never blocks: it queues the task on its worker and
returns, `main` is not a task, and a channel or join wait parks the task and frees its worker —
none of these was a cause. The fix (runtime ABI 35): the default is the processors online
(`nz.os_cpus`, from each target's `stack` unit), at most 64, four only where the system will not
say; `NAZM_WORKERS` still overrides it. Placement, pinning, and every output, ending and memory
report are unchanged (the scheduler, select, memory, runtime and FFI tests pass).

**Measured.** Apple M1 Pro (8 performance and 2 efficiency cores), 32 GiB, macOS 27.2; Apple clang
21.0.0 `-O2`, Go 1.27.2, rustc 1.98.1 `-C opt-level=3`, Nazm release from `8870ec9c` and this change,
`--opt-level 2`. The host was shared with other agents' builds and tests throughout — load averages
between 17 and 81 on ten processors — so only **relative** scaling is reported, each language
against its own W = 1, and the languages were run interleaved.

Three interleaved rounds (each W, each language, `hyperfine -N --warmup 3 --runs 15`; the median of
the three rounds' medians, and in brackets the median CPU use over wall time — at W = 1 the load
left each process 81–86% of a processor):

| language | W=1 | W=2 | W=4 | W=8 | W=10 | W=16 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| C (pthreads) | 1.00× | 1.74× | 3.45× | 4.09× | 5.51× (489%) | 5.35× |
| Rust (std threads) | 1.00× | 1.63× | 3.24× | 4.38× | 5.04× (493%) | 5.67× |
| Go (goroutines) | 1.00× | 1.93× | 3.10× | 3.67× | 4.73× (430%) | 4.52× |
| Nazm (the pool, default workers) | 1.00× | 1.94× | 3.19× | 4.37× | 4.89× (461%) | 4.91× |
| Nazm, `NAZM_WORKERS=4` (the old default) | 1.00× | 1.84× | 2.90× | 3.47× | 3.27× (280%) | 3.68× |
| Nazm, n ≡ w mod W and four workers (the first quick run) | 1.00× | 0.92× | 1.89× | 2.15× | 2.09× (167%) | 2.13× |

Then `python3 bench/compare/compare.py NAZM OUT --runs 10 --only primes`, at a lower load (17–23):

| language | lines | W=1 | W=2 | W=4 | W=8 | W=10 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Nazm `--opt-level 2` | 43 | 173.1 ms | 1.91× | 3.81× | 5.15× | 4.90× |
| C `clang -O2` | 33 | 176.7 ms | 1.96× | 3.83× | 4.93× | 5.33× |
| Go | 46 | 144.6 ms | 1.94× | 3.70× | 4.69× | 4.70× |
| Rust `-C opt-level=3` | 31 | 194.6 ms | 2.00× | 3.89× | 4.98× | 5.25× |

Read with the load in mind: no language reached the eight performance cores' 8×, since other work
held the processors; within that, Nazm's tasks now scale with C's, Rust's and Go's threads (all four
within the rounds' spread of each other at every W), where the old default capped it near 3.5×
whatever W. Nazm's one-worker time is C's (173 against 177 ms): the checked arithmetic costs little
in a loop of divisions. Not claimed: any lead — the spread between rounds is larger than the
differences between languages — nor anything at W above the processors, where a pinned task cannot
move to an idle worker (no stealing, §7.84's non-goal) and the blocks dealt round robin are what
keeps the workers even.

## Concurrency: the baseline against Go's goroutines, measured (performance leadership 6.1, 2026-10-16)

Where Nazm's tasks stand against Go's goroutines before any scheduler work (6.2–6.5). Measurement
only: no scheduler, channel or stack code changed. Each workload is written once in Nazm and once in
Go, idiomatically, under `bench/compare/{nazm,go}/`: `spawn` (1,000,000 tasks in one `scope`, each
adding 1 to a shared atomic, against goroutines and a `sync.WaitGroup`), `pingpong` (100,000 round
trips between two tasks over two channels of capacity 1), `fanin` (8 producers each sending 125,000
integers into one channel of capacity 1,024, one consumer summing), `idle` (100,000 tasks blocked on
one channel at once; peak resident memory against the same program at 1,000), and `httpd` (an
HTTP/1.1 server answering every `GET /` with `200 hello` — `@std/http`'s `http_serve_conn` in a task
per connection, against `net/http`) under one shared load generator, `go/httpload.go` (`wrk` and
`hey` are not installed: 64 keep-alive connections, one second's warm-up, 10 s counted).
`bench/compare/concurrency.sh NAZM OUT --wait` builds both, checks they print the same answers
(`spawn` 1000000, `pingpong` 5000050000, `fanin` 499999500000, `primes` 216816), waits until the
1-minute load is below 2 with no cargo, nextest or rustc running, then measures.

**Host and builds.** Apple M1 Pro (8 performance and 2 efficiency cores), 32 GiB, macOS 27.2; Go
1.27.2 `go build`; Nazm release from `b98b2f73`, `--opt-level 2` (LLVM), the default scheduler — the
pool, one worker per processor, 256 KiB guarded task stacks (architecture §7.84, N106).
`hyperfine -N --warmup 2`, 5 runs for `spawn` and 10 for the rest, Go and Nazm in one invocation.
Two runs, each begun below load 2 with no other agent's build or suite running (the second at
1.89, and no cargo, nextest or rustc at its end); the later loads in the table are the benchmark's
own threads — ten processors busy in `spawn`, the HTTP server and its 64 clients — not other work.
In the first run another agent's suite started during the second HTTP round, so that run's later
rounds and its `primes` are not used; the second run supplies them. Where the two runs agree within
their spread one figure is given; otherwise both, first; second.

| workload | Go | Nazm | Nazm against Go | load before |
| --- | ---: | ---: | ---: | ---: |
| spawn 1,000,000 tasks, wall | 275 ± 28 ms; 265 ± 15 ms | 3,645 ± 15 ms; 3,691 ± 48 ms | 13.2×; 14.0× slower | 1.94; 1.89 |
| spawn 1,000,000 tasks, peak RSS | 12.5 MiB | 244 MiB | 19.5× more | |
| ping-pong, per round trip | 0.32 µs | 4.37 µs | 13.9× slower | 2.94; 3.30 |
| fan-in, 1,000,000 values from 8 producers | 68.1 ± 1.1 ms; 67.6 ± 0.9 ms | 445 ± 7 ms; 455 ± 10 ms | 6.5×; 6.7× slower | 2.87; 3.35 |
| memory per blocked task (100,000 against 1,000) | 2.7 KiB | 17.4 KiB | 6.5× more | 3.44; 3.41 |
| HTTP/1.1, 64 connections, 10 s rounds (first run's one; second run's three) | 93,630; 96,529–97,155 requests/s | 80,735; 80,848–81,626 requests/s | 0.86×; 0.84× | 3.4–14.7 |
| HTTP server RSS under that load | 21.7 MiB | 11.1 MiB | 0.51× | |
| primes, W = 1 (second run) | 144.3 ± 0.3 ms | 171.6 ± 0.3 ms | 1.19× slower | 15.3 |
| primes, W = 10 (second run) | 26.4 ± 1.4 ms | 29.5 ± 2.5 ms | 1.12× slower | 14.3 |
| peak RSS of a small concurrent program (`pingpong`, `fanin`) | 4.3–4.9 MiB | 1.9–2.1 MiB | 0.44× | |

**What the numbers say.**
- **Starting a task is the largest gap, 13×,** and the same cause is the memory: each task `mmap`s
  its 256 KiB stack and guard page at `spawn` and `munmap`s it when it ends (§7.84) — system time
  dominates a run (on an earlier, loaded trial 10.4 s of system against 3.7 s of user time) — where a
  goroutine starts on a small stack from Go's own allocator. A blocked task holds 17.4 KiB resident,
  a goroutine 2.7 KiB. This is 6.2's subject: growable or stackless task frames.
- **A channel hand-off between tasks costs 4.4 µs, Go's 0.3 µs.** A wait parks the task under the
  channel's lock and the sender's wake broadcasts to every waiter (§7.84); tasks are pinned round
  robin with no stealing, so ping-pong's two tasks sit on two workers and every hand-off crosses
  threads. Fan-in, 6.5×, is the same cost with eight producers on one lock. 6.3 and 6.4's subject:
  work stealing, and lock-free channels.
- **HTTP is near Go: 0.84–0.86× its requests per second at half its memory.** Here a request is
  parsing and writing within one connection's task, not hand-offs between tasks. The load generator
  shared the ten processors with the server, as `wrk` would.
- **Parallel CPU work scales like Go's:** one task's arithmetic is 19% slower (the checked
  overflow of the inner loop), ten tasks 12% (*R1.5 5.1* has the job against C and Rust as well).
- **A small concurrent program's memory is Nazm's:** 2 MiB against Go's 4–5 MiB.

**What each side guarantees — the two sides do not pay for the same thing.**

| | Nazm | Go |
| --- | --- | --- |
| Data races | refused at compile time: nothing shared and mutable unsynchronised reaches a task (`N0321`) | allowed; found at run time only under `-race`, and only when the race happens |
| A task outliving its parent | refused at compile time: every task is joined by its `scope` (`N0320`) | allowed: a goroutine no one waits for leaks silently |
| Authority | a task reaches only the capabilities passed to it | any goroutine may open files, sockets and processes |
| Integer overflow | fails the program | wraps silently |
| Preemption | none: a task computing without waiting holds its worker (§7.84) | asynchronous since Go 1.14 |
| Work stealing | none: tasks pinned round robin | yes |
| `select` | `chan_select_of` over channels of one element type | over any channels |
| Deadlock | not detected | detected at run time when every goroutine is asleep |

Not claimed: any lead in concurrency. On this baseline Go leads task start-up and every hand-off by
an order of magnitude; Nazm leads memory for small programs and for an HTTP server, and is within
16% of Go's HTTP throughput and 12–19% of its parallel CPU time, with two compile-time
guarantees Go does not give.

## R1.5 5.1: the comparison with safety-equivalent rows and a checks column, measured (2026-10-16)

`python3 bench/compare/compare.py NAZM OUT` (10 runs, hyperfine), now with a second build of each
compiled language that can carry Nazm's checks — Rust `-C overflow-checks=on`, Zig `ReleaseSafe`,
C and C++ with `-fsanitize=address,undefined` — and a `checks` column saying what each row checks
and when (`SAFETY` in `compare.py`). Same host as the concurrency baseline; Nazm release from
`b98b2f73` (3.5's streaming `file_lines` in `words.nz`); started at load 2.11 with no other
agent's build or suite running, and none ran during it (sampled every 15 s); the load stayed
between 2.1 and 4.1, the comparison's own builds and parallel runs. Medians, in milliseconds; the
full tables are in the run's `compare.md`.

| workload | Nazm (always checked) | Rust, overflow checks | Zig ReleaseSafe | C, ASan + UBSan | Swift `-O` | C `-O2`, unchecked | Rust `-O3` | Go |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| hello | 1.9 | 2.1 | 2.4 | 14.4 | 1.9 | 1.8 | 2.2 | 2.9 |
| fib(35) | 44.1 | 44.6 | 44.7 | 56.9 | 44.9 | 35.2 | 35.6 | 39.5 |
| words, time | 115.6 | 66.8 | 53.6 | 112.2 | 479.3 | 73.6 | 66.0 | 88.6 |
| words, peak RSS (MiB) | 8.7 | 14.9 | 14.9 | 32.1 | 178.8 | 15.3 | 14.9 | 61.5 |
| primes, W = 1 | 171.7 | 166.9 | — | 198.1 | — | 176.1 | 191.2 | 144.3 |
| primes, W = 8 (speed-up) | 23.8 (7.21×) | 23.3 (7.16×) | — | 38.3 (5.17×) | — | 24.5 (7.20×) | 26.3 (7.28×) | 21.4 (6.73×) |

**Read with the checks column.** Against the languages that check what Nazm checks, Nazm is
first or tied on `hello` and `fib` (44.1 ms against 44.6, 44.7 and 44.9 — within the runs' spread, so
tied with Rust, Zig and Swift, and 22% ahead of sanitized C), and the unchecked rows' lead on `fib`
— C 35.2, Rust 35.6 — is the cost of the overflow checks, as the checked Rust and Zig rows show.
On `words` it is behind checked Rust (1.7×) and Zig (2.2×) and 3% behind sanitized C, while using
the least memory of any compiled row but C++ and Ada (8.7 MiB; 19.1 MiB before 3.5's streaming
`file_lines`). On the parallel job, Nazm's one-task time is between checked Rust's and C's, and it
scales with them (7.2× at eight workers). Not claimed: a lead where the spread overlaps; any lead
on `words` time.

## The compilers' growth, phase by phase, measured (performance leadership 7.1–7.2, 2026-10-17)

Both compilers, every phase each exposes, on generated programs of n, 2n, 4n and 8n
(`bench/complexity/gen.py`, timed by `bench/complexity/measure.py`): **lines** (functions of ten
lines — a loop, a branch, a call — n = 2,000 lines, so 2,104 to 16,104), **nest** (one function of
`if`s nested 25 to 200 deep; the parser refuses more than 512 levels, `N0102`), **chain** (one
expression of 60 to 480 terms joined by `+`, ten to a line) and **modules** (10 to 80 modules of
ten functions, `main` importing each). Phases: the Rust `nazm` — lexing and parsing through
`toolchain/frontend-tests/refdump` (`tokens`, `tree`), `check --no-cache` and `check` with its
cache warm, `core-ir`, `mir`, `lir` (each runs the phases before it), and `build --timings` (load,
front end, MIR, LIR, IR generation, native compile, link) uncached, warm (the object cache) and at
`--opt-level 2`; the Nazm-written compiler — `compiler/tokens.nz`, `tree.nz` and `diagnose.nz`
(`--syntax`, the whole check, `--core`) built as `toolchain/frontend-tests/run.sh` builds them,
`toolchain/pipeline` (`mir`, `lir`, reading `nazm core-ir --json --with-sources`) and
`toolchain/codegen`'s `nzcg` (reading `nazm lir --ops`), built as their `run.sh` build them.
Resolution and checking are one pass in both compilers and no option times them apart.

**Host and method.** Apple M1 Pro (8 performance and 2 efficiency cores), 32 GiB, macOS 27.2, Apple
clang 21.0.0; release `nazm` from `e9d9fa40`, the drivers built by it. Each point is the median of 5
runs after one warm-up (σ under 2% of the median almost everywhere), peak memory the largest
`maximum resident set size` of `/usr/bin/time -l` over the runs; every measurement waited for a
1-minute load below 2 with no cargo, rustc or nextest running: 360 measurements, begun at load
1.12–1.91 (2.46 at most after one). The growth exponent is log2(t(8n)/t(4n)) after subtracting the
same phase on a program of a few lines; above 1.25 is flagged. A phase whose whole range lies
within 3 ms is reported as flat (below resolution).

| phase | lines 2,104 → 16,104 | exp. | nest 25 → 200 | exp. | chain 60 → 480 | exp. | modules 10 → 80 | exp. |
| --- | --- | ---: | --- | ---: | --- | ---: | --- | ---: |
| **Rust** `check --no-cache` | 20.0 → 82.8 ms, 15 → 69 MiB | 1.03 | 11.4 → 14.5 ms | 1.17 | flat (11.7 → 12.7 ms) | — | 17.0 → 57.5 ms | 1.06 |
| Rust `check`, cache warm | 20.2 → 85.6 ms | 1.05 | 11.6 → 14.8 ms | 1.53 | flat | — | 17.3 → 58.2 ms | 1.05 |
| Rust `core-ir` | 31.1 → 168.0 ms, 21 → 117 MiB | 1.01 | 11.8 → 23.0 ms, 10 → 25 MiB | **1.53** | 12.1 → 19.7 ms, 9 → 19 MiB | 1.21 | 22.5 → 100.0 ms | 1.02 |
| Rust `mir` | 25.8 → 126.2 ms | 1.02 | 11.6 → 15.5 ms | 1.25 | 12.2 → 46.6 ms, **11 → 97 MiB** | **1.78** | 20.2 → 79.6 ms | 1.01 |
| Rust `lir` | 44.8 → 253.8 ms | 1.00 | 12.2 → 18.4 ms | 1.18 | 14.4 → 56.5 ms, 12 → 100 MiB | **1.49** | 28.5 → 142.0 ms | 1.02 |
| Rust `build --no-cache` (LLVM, `-O0`) | 295 → 976 ms, 41 → 162 MiB | 0.97 | 181 → 199 ms | 1.23 | 190 → 265 ms, 38 → 103 MiB | **1.31** | 522 → 2,985 ms | 1.01 |
| Rust `build`, warm | 127 → 371 ms | 0.99 | 89 → 98 ms | flat | 89 → 136 ms | **1.61** | 114 → 252 ms | 1.01 |
| Rust `build --opt-level 2 --no-cache` | 942 → 4,908 ms | 1.16 | 199 → 214 ms | 1.34 | 204 → 269 ms | **1.39** | 649 → 3,715 ms | 0.99 |
| **Nazm** lexer (`tokens.nz`) | 16.4 → 82.8 ms, 10 → 50 MiB | 0.98 | flat | — | flat | — | flat (`main.nz` only) | — |
| Nazm parser (`tree.nz`, with its dump) | 41.9 → 270.5 ms, 26 → 162 MiB | 0.97 | 7.6 → 23.3 ms, 4 → 24 MiB | **1.50** | 9.2 → 18.8 ms, 4 → 18 MiB | 1.13 (memory 1.52) | flat | — |
| Nazm `diagnose --syntax` | 23.3 → 130.0 ms | 0.94 | 6.9 → 11.9 ms | 1.14 | flat | — | flat | — |
| Nazm check (`diagnose`) | 85.3 → 598.8 ms, 15 → 84 MiB | 1.13 | 22.0 → 44.1 ms, 8 → 18 MiB | **1.41** | 22.8 → 32.8 ms | 0.99 | 51.5 → 280.2 ms | 1.06 |
| Nazm Core IR (`diagnose --core`) | 362 → 2,640 ms, **71 → 471 MiB** | 1.02 | 30.9 → 167.3 ms, 12 → 126 MiB | **1.49** | 31.5 → 143.0 ms, **15 → 123 MiB** | **1.34** | 180 → 1,306 ms, 37 → 241 MiB | 1.03 |
| Nazm MIR (`pipeline mir`) | 275 → 2,018 ms, 21 → 137 MiB | 1.00 | refused from 100 deep | — | refused at 480 terms | — | 131 → 1,003 ms | 1.02 |
| Nazm LIR (`pipeline lir`) | **579 → 12,943 ms** | **1.69** | refused from 100 deep | — | refused at 480 terms | — | 180 → 1,405 ms | 1.03 |
| Nazm code generator (`nzcg`) | 108 → 780 ms, 14 → 79 MiB | 1.18 | **8.9 → 233.9 ms** | **2.67** | 12.8 → 159.1 ms, 4 → 21 MiB | **1.70** | 49 → 337 ms | 1.04 |

Where the Rust build's time goes (`--timings`, medians; lines 16,104 / modules 80): load 37.3 / 26.5
ms, front end 43.4 / 28.9, MIR 11.9 / 6.8, LIR 0.6 / 0.5, IR generation 144.8 / 68.5, native
compile 646.5 / 2,778.5 uncached and 37.9 / 53.6 warm, link 55.6 / 63.5. On a program of a few
lines: load 3.3, front end 0.5, native compile 116.8 (uncached; the runtime's units) or 24.6 (warm),
link 49.5 — **a warm build of a small program is 78 ms, of which 74 ms is the native compile's
cache and the link.** Many modules cost far more native compile than one large module (2.8 s for
80 modules of 100 lines against 0.65 s for one of 16,000: a clang process per module), linearly.
`check` with its cache warm costs what an uncached check costs on these single-package programs.

**Flagged: worse than n log n, with the input that shows it.**
1. **The Nazm pipeline's LIR, quadratic in a module's size** (exponent 1.69, 0.58 → 12.9 s on the
   lines program, where its MIR is linear, 2.0 s). A sample at 16,104 lines puts 2,374 of about
   2,900 samples in `toolchain/pipeline/ops.nz`'s `line_col`, which finds a position's line and
   column by scanning the source from its first byte for every position asked — positions × file
   size. A table of line starts searched by halving makes it n log n. The Rust LIR on the same
   input is linear (254 ms).
2. **The Nazm code generator, quadratic or worse in a function's blocks** (2.67 on `nest`, 1.70 on
   `chain`): `toolchain/codegen/common.nz`'s `allocate` keeps live-in and live-out as dense bit sets
   of every name for every block and iterates them to a fixed point — B × N / 32 words a pass, and
   more passes the deeper the nesting (a sample of a 250-deep function: `allocate` 172 of about
   200 samples).
3. **The Rust MIR, quadratic in an expression chain's length** (1.78: 480 terms, 31.9 ms of MIR in a
   build against 0.6 ms at 60 terms, and peak memory 11 → 97 MiB for a 54-line program); the warm
   build follows it (1.61), and Rust's `core-ir` grows 1.53 with nesting (25 MiB at 200 deep).
4. **The Nazm Core IR lowering's memory**: 123 MiB for the 54-line chain and 126 MiB for the
   200-deep function (exponents 1.3–1.5 in time and memory); on ordinary code it is linear but
   heavy — 471 MiB, about 29 KiB a line, at 16,104 lines, where the Rust `core-ir` peaks at 117 MiB.
5. **The Nazm checker and parser grow 1.4–1.5 with nesting** (check 22 → 44 ms, parser memory
   4 → 24 MiB at 200 deep); small in absolute terms below the parser's 512-level limit.

Not compiler findings: `refdump tree`'s time on `nest` and `chain` grows as n³ (47 ms → 18.6 s at
200 deep) because its `{:#?}` dump indents every line by the depth (840 KB of output at 50 deep, 3.1
MB at 100); the Rust parser itself is inside `check`, 14.5 ms there. **Two limits found:** a flat
chain of `+` counts each operator as a level, so a sum of 512 terms is refused by the Rust parser
(`N0102`) — ordinary in generated code; and **the Nazm pipeline refuses Core IR nested deeper than
256 JSON levels** (`pipeline: not JSON: nesting deeper than 256`) — on a 100-deep `if` nest and a
480-term chain the Rust compiler builds — so the Nazm pipeline refuses programs the Rust compiler
accepts until the reader's limit follows the parser's (or the interchange stops being JSON).

**Constant factors, Nazm-written against Rust (lines, 16,104).** Lexing 4.8 against 2.4 µs a line
(the Rust figure includes `refdump`'s printing); the whole check 359 against 45 µs a function (8×);
Core IR 1.6 ms a function and 4× the memory; MIR 1.25 ms a function in the pipeline, most of it
reading the Core IR's JSON, against 7.4 µs in the Rust build (`--timings`); code generation by
`nzcg` 480 µs a function, against 90 µs for the Rust compiler's LLVM IR text and 330 µs for clang's
`-O0` compile of it.

**Latency budgets proposed (7.2), from these figures** — today's value, and what a test should hold:

| what | today (Rust `nazm`) | budget now | target |
| --- | ---: | ---: | ---: |
| `nazm check` of a program of ≤ 100 lines | 10.5 ms wall (load 3.3 + front end 0.5 ms in process) | ≤ 15 ms wall, ≤ 5 ms in process | ≤ 1 ms in process |
| warm `nazm build` of a small program | 78 ms (object cache 24.6 + link 49.5) | ≤ 100 ms | ≤ 25 ms (no relink when nothing changed) |
| front end, per function of ten lines | 27 µs (45 µs as `check`) | ≤ 40 µs | ≤ 10 µs |
| MIR, per function | 7.4 µs | ≤ 10 µs | ≤ 2 µs |
| LIR, per function | 370 ns | ≤ 1 µs | ≤ 500 ns |
| IR generation, per function | 90 µs | ≤ 120 µs | the own code generator's |
| Nazm-written check, per function | 359 µs | ≤ 450 µs | ≤ 2× the Rust compiler's |
| growth of every phase on `lines`, `nest`, `chain`, `modules` | five phases above 1.25 | exponent ≤ 1.25 | ≤ 1.1 |

Not done here: the budgets are proposed, not yet enforced as tests (7.2's tests, 7.4's growth
guards), and nothing found is fixed (7.3).

## Preemption's cost on hot loops, measured (performance leadership 6.3, 2026-10-17)

**More than the 1–2% the design allows: a hot loop with no call pays 8–9%, word frequency 9–10%.**
`bench/compare/preempt_cost.sh BASE NEW OUT --wait`: BASE a release `nazm` of `a4ac8e9f` (runtime ABI
42, before preemption, built in its own target directory), NEW one of `e9d9fa40` (ABI 43, a poll of
one process-wide flag at every loop back edge); `fib`, `words` and `primes` of `bench/compare/nazm/`
and the script's tight arithmetic loop, each built `--opt-level 2`; `hyperfine -N --warmup 2 --runs
15`. Apple M1 Pro, macOS 27.2, Apple clang 21.0.0. The script's run began at load 1.58; its later
pairs started at 2.6–2.9, the 1-minute average still carrying its own 1.7-second loops (nothing else
ran: no cargo, rustc or nextest), so the pairs that moved were run again on their own, each begun
below load 2 (1.72–1.85), once with NEW first and once with BASE first:

| program | BASE (no poll) | NEW (poll at back edges) | cost | load before |
| --- | ---: | ---: | ---: | ---: |
| tight loop, no call (400,000,000 iterations) | 1.656 ± 0.002 s | 1.803 ± 0.001 s; 1.807 ± 0.002 s | **+8.9%; +9.1%** | 1.58; 1.80 |
| `words` (the comparison's input) | 105.0 ± 0.4 ms; 105.1 ± 0.4; 105.0 ± 0.6 | 115.2 ± 0.2 ms; 115.6 ± 0.5; 115.7 ± 0.5 | **+9.7%; +10.0%; +10.2%** | 2.92; 1.85; 1.78 |
| `fib(35)` | 44.3 ± 0.2 ms; 44.7 ± 0.2 | 44.4 ± 0.2 ms; 44.8 ± 0.2 | +0.1%; +0.2% | 2.92; 1.72 |
| `primes`, one worker | 173.3 ± 0.3 ms | 173.1 ± 0.3 ms | −0.1% | 2.77 |
| `primes`, ten workers | 28.7 ± 2.9 ms | 29.4 ± 3.5 ms | within the spread | 2.63 |

Peak memory is unchanged throughout. `fib` has no loop, and `primes`' inner loop is dominated by a
division, which hides a load and a branch; the cost shows where a loop's body is a few instructions:
the tight loop, and `words`' byte scan and hash. With one worker the poll is still compiled in (the
flag is never set), so a single-threaded program pays it too. **This reopens the design (design.md,
6.3: "more than 1-2% reopens the design").** Candidates, not measured here: poll once per N
iterations (a counter in a register), leave the poll out of a program that starts no task, hoist
the flag's address out of the loop, or a signal-based preemption that puts nothing in the loop at
all, as Go 1.14 does.

## Eighteen languages on every parameter the comparison measures, measured (2026-10-17)

`python3 bench/compare/compare.py NAZM OUT --runs 10`, Nazm release from `e9d9fa40`, now with three
more languages — **Fortran** (`gfortran -O2`, and `-fcheck=all -ftrapv` for Nazm's checks), **COBOL**
(GnuCOBOL `cobc -x -free -O2`) and **hand-written aarch64 assembly** (`bench/compare/{fortran,cobol,asm}/`)
— and three more columns: the run time's σ, the program's **characters** (of the counted lines,
without indentation), and the **cold build** (the run's first, its work directory's caches empty)
beside the warm median. `primes` gained C++, Java and C# programs (written for the concurrency
section below). Not written: `words` in COBOL and assembly (neither has a hash map, and a faithful
one is a program of its own), `primes` in the interpreted languages (the harness times the parallel
job on compiled builds only) and in Zig, Swift, Pascal, Fortran, COBOL, assembly and Ada; Erlang,
Elixir, Kotlin, Haskell, OCaml, Nim, Crystal, D and Odin are not installed on this Mac (nothing was
installed for this). The COBOL `fib` returned its result through `RETURN-CODE`, which became the
process's exit status (201), so the harness refused it; fixed (`MOVE 0 TO RETURN-CODE`) and timed
by hand with the harness's method for slow programs (`hyperfine -N --warmup 1 --runs 3`).

**Host.** Apple M1 Pro (8 performance and 2 efficiency cores), 32 GiB, macOS 27.2; Apple clang 21.0.0,
Go 1.27.2, rustc 1.98.1, Zig 0.17.0, OpenJDK 27, .NET 10.0.402, Swift 6.4, Python 3.15.0, Ruby
4.0.7, Node 24.13.0, Bun 1.3.10, Free Pascal 3.2.2, GNAT 16.1.0, GNU Fortran 16.2.0, GnuCOBOL 3.2.0,
hyperfine 2.0.0. Begun at load 1.96 with no cargo, rustc or nextest running; the loads before
`hello`, `fib`, `words` and `primes` W = 1 were 1.96, 1.68, 1.42 and 1.81; the parallel rows' later
loads (2.0–4.2) are their own workers, nothing else.

**Nazm's rank on each parameter**, among the languages (each language's best measured row; Nazm's
figures from its `--no-cache` row, its warm build from its user-cache row; lower is better
everywhere; the interpreter row left out):

| workload | run time | peak RSS | binary | build cold | build warm | lines | characters | run time among rows checking overflow and bounds |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| hello (start-up) | 2.0 ms, **#3** of 18 (assembly 1.85, C 1.9) | 1.7 MiB, **#1** of 18 (tied with C, C++, assembly) | 34.6 KB, #5 of 13 (C 33.4) | 194 ms, #7 of 14 (assembly 65) | 164 ms, #8 of 14 (Go 62) | 1, **#1** of 18 | 38, #6 of 18 (Ruby 20) | **#1** of 8 (Swift 1.97, Rust 2.27) |
| fib(35) | 44.8 ms, #9 of 17 (Fortran 3.8, Ada 13.5, C 35.2) | 1.7 MiB, #4 of 17 | 35.2 KB, #4 of 12 | 231 ms, #7 of 13 | 172 ms, #7 of 13 | 6, #8 of 17 | 99, #7 of 17 | #4 of 8 (Fortran 3.9, Ada 13.5, Rust 44.4) |
| words | 115.4 ms, #6 of 16 (Zig 47.5, Rust 65.7, C 73.9, Fortran 85.5, Go 88.2) | 8.6 MiB, **#3** of 16 (C++ 2.3, Ada 3.0) | 87.9 KB, #5 of 11 | 1,166 ms, #10 of 12 | 718 ms, #7 of 12 | 11, #6 of 16 | 242, **#3** of 16 (Ruby 131, Python 195) | #4 of 8 (Zig 53.7, Rust 66.5, C sanitized 111.8) |
| primes, W = 1 | 173.6 ms, **#3** of 7 (Go 145.1, Rust checked 167.9) | 2.0 MiB, #4 of 7 | 71.0 KB, #3 of 6 | 464 ms, #5 of 7 | 276 ms, #4 of 7 | 43, #6 of 7 | 734, #6 of 7 | **#2** of 4 (Rust checked 167.9) |
| primes, W = 8 | 24.3 ms (7.14×), **#3** of 7 (Go 23.4, Rust checked 24.0) | 2.1 MiB, #4 of 7 | | | | | | **#2** of 4 |
| primes, W = 10 | 31.8 ms (5.46×), #4 of 7 (Go 27.5) | 2.2 MiB, #4 of 7 | | | | | | #2 of 4 |

Every row, medians in milliseconds (σ under 2% of the median except where given), peak RSS in MiB,
build cold / warm in milliseconds:

| language, build | checks | hello | fib | words | words RSS | primes W=1 | build cold / warm (words) | lines / chars (words) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Nazm** `--opt-level 2` | overflow, bounds, memory; races refused | 2.0 | 44.8 | 115.4 | 8.6 | 173.6 | 1,166 / 718 (user cache) | 11 / 242 |
| C `clang -O2` | none | 1.9 | 35.2 | 73.9 | 15.3 | 176.7 | 79 / 79 | 41 / 1,219 |
| C, ASan + UBSan | overflow, bounds, memory | 14.6 | 56.8 | 111.8 | 32.1 | 198.9 | 91 / 91 | |
| C++ `clang++ -O2` | none | 2.1 | 35.3 | 158.9 | 2.3 | 177.9 | 814 / 804 | 18 / 589 |
| C++, ASan + UBSan | overflow, bounds, memory | 15.7 | 57.4 | 484.8 | 18.3 | 199.9 | 1,269 / 1,276 | |
| Rust `-C opt-level=3` | bounds, memory, races; overflow wraps | 2.4 | 35.9 | 65.7 | 14.9 | 192.0 | 324 / 236 | 15 / 438 |
| Rust, overflow checks | overflow, bounds, memory, races | 2.3 | 44.4 | 66.5 | 14.9 | 167.9 | 236 / 236 | |
| Zig `ReleaseFast` | none | 2.6 | 36.8 | 47.5 | 14.9 | — | 8,238 / 8,273 | 24 / 1,105 |
| Zig `ReleaseSafe` | overflow, bounds | 2.5 | 45.9 | 53.7 | 14.9 | — | 9,271 / 9,223 | |
| Go | bounds, memory; overflow wraps | 3.3 | 40.1 | 88.2 | 61.2 | 145.1 | 207 / 62 | 26 / 478 |
| Swift `-O` | overflow, bounds, memory | 2.0 | 45.4 | 482.9 | 178.8 | — | 1,043 / 813 | 11 / 381 |
| Fortran `gfortran -O2` | none | 3.6 | 3.8 ¹ | 85.5 | 15.9 | — | 163 / 164 | 63 / 1,490 |
| Fortran, `-fcheck=all -ftrapv` | overflow, bounds | 3.7 | 3.9 ¹ | 150.6 | 15.9 | — | 190 / 191 | |
| Ada `gnatmake -O2` | overflow, bounds | 2.8 | 13.5 ¹ | 249.9 | 3.0 | — | 3,137 / 3,063 | 56 / 1,476 |
| Pascal `fpc -O3` | none | 2.1 | 74.9 | 592.9 | 37.7 | — | 994 / 934 | 31 / 842 |
| COBOL `cobc -O2` | none | 7.5 | 7,684 | — | — | — | — | — |
| Assembly, by hand | none | 1.85 | 44.3 | — | — | — | 65 / 65 (`fib`) | 39 / 757 (`fib`) |
| Java (OpenJDK 27) | bounds, memory; overflow wraps | 30.7 | 63.4 | 387.2 | 216.7 | 208.3 | 361 / 357 | 18 / 640 |
| C# (.NET 10) | bounds, memory; overflow wraps | 33.1 | 81.1 | 266.9 | 192.7 | 213.0 | 843 / 711 | 10 / 458 |
| TypeScript (Bun) | bounds, memory | 11.4 | 67.5 | 294.8 | 237.9 | — | — | 8 / 362 |
| JavaScript (Node) | bounds, memory | 30.7 | 136.3 | 380.5 | 297.3 | — | — | 8 / 340 |
| Python 3 | bounds, memory; no overflow | 25.5 | 1,163 | 229.6 | 153.9 | — | — | 6 / 195 |
| Ruby | bounds, memory; no overflow | 42.8 | 986 | 350.7 | 136.6 | — | — | 3 / 131 |
| Nazm, interpreter | as Nazm | 7.3 | 5,233 | 25,709 | 21.2 | — | — | 11 / 242 |

¹ GCC's optimiser (Fortran and Ada are both GCC) turns the doubly recursive `fib` into far fewer
calls; the source is the same algorithm, so the row stands, but it measures GCC's recursion
transformations rather than a call's cost. The hand-written assembly `fib` (44.3 ms, a plain
recursive call per call) is the honest floor for a call-per-call `fib` on this core.

**What changed since *R1.5 5.1*.** `words` 115.6 → 115.4 ms (no change: 3.4's gain is spent by
preemption's poll, *Preemption's cost on hot loops*); `fib` 44.1 → 44.8; `primes` W = 8 23.8 → 24.3;
the Nazm cold build of `words` 1,166 ms against the cached 718 ms. **Where Nazm leads:** start-up
among checked languages (2.0 ms, first of eight), peak memory (first on `hello`, third of sixteen on
`words`, with C++ and Ada), the shortest `hello`, the third-shortest `words` by characters, and the
parallel job among checked rows (second only to checked Rust, within its spread at W = 8). **Where it
is behind:** `words` time (Zig 2.4×, Rust 1.7×, C 1.6×, Go 1.3× faster), `fib` against unchecked
C/C++/Rust/Zig (the overflow checks: checked Rust is 44.4), and build time (a cold `words` build is
15× C's and 5× Rust's; warm, 718 ms against Go's 62 ms and C's 79 ms).

## Build speed: `nazm check` and `nazm build`, cold and warm, beside every compiled language, measured (2026-10-17)

`hyperfine -N` (10 runs, 5 for the cold builds) of the release `nazm` from `e9d9fa40` on three
programs: `hello`, `words` (`bench/compare/nazm/`) and a large one, the Nazm-written front end
`compiler/diagnose.nz` with the `compiler/` modules it imports (`compiler/` holds 50,315 lines).
Cold is `--no-cache` (every unit and the runtime compiled); warm is the same build again with the
user cache and the project store filled and nothing changed. Each measurement begun below load 2
(1.43–1.98) with no cargo, rustc or nextest running; user and project caches in the run's own
directory. Apple M1 Pro, macOS 27.2.

| program | `check --no-cache` | `check`, cache warm | build cold `-O0` | build warm `-O0` | build cold `-O2` | build warm `-O2` | binary `-O0` / `-O2` | peak RSS of the build (cold `-O2`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `hello` | 7.4 ± 0.2 ms | 7.5 ± 0.3 ms | 177.5 ± 0.9 ms | 88.5 ± 7.8 ms | 192.4 ± 2.6 ms | 85.5 ± 2.3 ms | 51,336 / 34,648 B | 56 MiB |
| `words` | 18.7 ± 0.1 ms | 20.2 ± 0.2 ms | 861.7 ± 4.7 ms | 124.5 ± 1.0 ms | 1,156 ± 5 ms | 131.3 ± 1.3 ms | 106,280 / 87,880 B | 78 MiB |
| `compiler/diagnose.nz` | 297.8 ± 3.0 ms | 331.5 ± 1.8 ms | 4.135 ± 0.011 s | 1.024 ± 0.002 s | **26.65 ± 0.14 s** | 1.114 ± 0.003 s | 5.45 / 5.03 MB | **724 MiB** |

Start-up: the `-O2` `hello` runs in 2.0 ± 0.1 ms at 1.7 MiB.

**Against every compiled language** (the comparison's run, *Eighteen languages*; each language's
own release build; cold is the run's first build, its caches empty; warm is the median of three
later builds; Nazm's warm is its user-cache row, the program's own units compiled each time):

| | Nazm | C | C++ | Rust | Go | Zig | Swift | Fortran | Ada | Pascal | COBOL | Java (`javac`) | C# (`dotnet build`) | assembly | Nazm's rank |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `hello`, cold | 194 | 68 | 540 | 109 | 2,233 | 10,085 | 240 | 125 | 1,005 | 101 | 141 | 293 | 852 | 65 | 7 of 14 |
| `hello`, warm | 164 | 67 | 528 | 110 | 62 | 7,416 | 244 | 125 | 984 | 102 | 140 | 293 | 724 | 65 | 8 of 14 |
| `words`, cold | 1,166 | 79 | 814 | 324 | 207 | 8,238 | 1,043 | 163 | 3,137 | 994 | — | 361 | 843 | — | 10 of 12 |
| `words`, warm | 718 | 79 | 804 | 236 | 62 | 8,273 | 813 | 164 | 3,063 | 934 | — | 357 | 711 | — | 7 of 12 |

In milliseconds, medians. **Findings.** (1) `check` with its cache warm is *slower* than
`--no-cache` — 20.2 against 18.7 ms on `words`, 331.5 against 297.8 ms on the front end (+11%): on
one package the cache is read and checked and saves nothing. (2) A cold `-O2` build of the front end
takes 26.6 s and 724 MiB (`-O0`: 4.1 s, 300 MiB); a warm one 1.1 s, which is the link and the
cache's lookups. (3) Nazm's builds are behind C, Rust, Go and Fortran on both programs; a warm
rebuild of an unchanged `words` (`nazm build`, 125–131 ms with the project store filled) is the
fair figure against Go's 62 ms, and 7.2's budget (≤ 100 ms) is not met there. On `words` a cold
Nazm build is ahead only of Ada and Zig; with the user cache warm it is also ahead of C++, Swift and
Pascal.

## Preemption by interrupt: the cost on hot loops, re-measured (quiet window, 2026-10-19)

**No measurable cost: 0.0% on the tight loop, `fib` and `primes`, and `words` is 0.9% faster, where
the poll at every back edge had cost 8–10%.** `bench/compare/preempt_cost.sh BASE NEW OUT --wait`:
BASE a release `nazm` of `a4ac8e9f` (runtime ABI 42, no preemption; its own target directory), NEW one of
`0a52becf` (preemption by interrupt, ABI 44: nothing in any loop, commit `442c9b2e`, and Cranelift's and
nzcg's code too, `ef21fcc9`); `fib`, `words` and `primes` of `bench/compare/nazm/` and the script's
tight arithmetic loop, each built `--opt-level 2`; `hyperfine -N --warmup 2 --runs 15`. Apple M1 Pro,
10 processors, 32 GiB, macOS 27.2. Nothing else ran: no cargo, rustc or nextest (checked with
`pgrep -x` before the script and after), no other agent; the 1-minute load is the figure at the start of
each pair, the later ones still carrying the script's own loops.

| program | BASE (no preemption) | NEW (interrupt) | cost | load before |
| --- | ---: | ---: | ---: | ---: |
| tight loop, no call (400,000,000 iterations) | 1.653 ± 0.001 s | 1.653 ± 0.002 s | 0.0% | 1.96 |
| tight loop, run again, NEW first, then BASE first | 1.653 ± 0.001 s | 1.653 ± 0.001 s; 1.651 ± 0.002 s | 0.0%; −0.1% | 1.45; 1.45 |
| `words` (the comparison's input) | 104.9 ± 0.5 ms | 103.9 ± 0.4 ms | −0.9% | 1.47 |
| `fib(35)` | 44.4 ± 0.3 ms | 44.4 ± 0.3 ms | 0.0% | 1.47 |
| `primes`, one worker | 173.5 ± 0.3 ms | 173.4 ± 0.4 ms | −0.1% | 1.43 |
| `primes`, ten workers | 30.8 ± 3.9 ms | 29.3 ± 2.9 ms | within the spread | 1.40 |

Peak memory is unchanged throughout (the largest difference, `fib`, 0.9%, is the process's own noise:
1.7 MiB). Against the poll's measurement (*Preemption's cost on hot loops*, 8.9–9.1% on the tight loop and
9.7–10.2% on `words`) the interrupt removes the whole cost: the 1–2% the design allows is met, with room.
Not measured here: the latency of a preemption itself (how long a task computing without waiting holds
its worker before another runs).

## Concurrency against every installed language with a concurrency model, measured (quiet window, 2026-10-19)

Nazm's tasks, after 6.2's growable stacks, 6.3's preemption by interrupt and 6.4's channels, beside
eight other languages on the same six workloads (the baseline above compared Go alone). The programs
are `bench/compare/<lang>/{spawn,pingpong,fanin,idle,httpd}` with each language's existing `primes`
for the parallel job; Go's and Nazm's are the baseline's pair; the rest are new, written in the idiom
of the language's concurrency model: **Rust** `std::thread` and `sync_channel`; **C** pthreads with a
mutex-and-condvar channel (`c/chan.h`); **C++** `std::thread` with the same channel (`cpp/chan.h`);
**Java** virtual threads with `ArrayBlockingQueue` and `com.sun.net.httpserver`; **C#** `Task.Run`,
`System.Threading.Channels` and `HttpListener`; **Node** async functions on the one event loop with a
promise channel (`javascript/chan.js`) and `node:http`; **Python** `asyncio` tasks and queues and
`ThreadingHTTPServer` (threads for `primes`, which the interpreter lock serialises).
`bench/compare/concurrency_all.sh NAZM OUT --wait` builds them all, checks every pair of answers
against the others' (`spawn` 1000000, `pingpong` N(N+1)/2, `fanin` 499999500000, `idle` N, `primes`
216816), waits before each measurement until the 1-minute load is below 2 with no cargo, rustc or
nextest running, and records that load beside the number.

**Host and builds.** Apple M1 Pro (8 performance and 2 efficiency cores), 32 GiB, macOS 27.2; Nazm
release from `0a52becf`, `--opt-level 2`; Go 1.27.2; rustc 1.98.1 `-O`; Apple clang 21.0.0 `-O2`
(C++20); OpenJDK 27; .NET 10.0.402 (`dotnet build -c Release`, workstation GC); Node 24.13.0; Python
3.15.0. `hyperfine -N --warmup 1`, 5 runs for `spawn`, 10 for the rest. **Load:** every number
began below load 2 (1.28–1.99) except where marked; the 1-minute average carries the previous
measurement's own threads, and a macOS background daemon (`knowledgeconstructiond`) held about 0.8 of
a processor throughout. Five rows began above 2 (C, C++, Java and C# `spawn` at 2.55, 2.22, 3.56 and 2.53,
and C#'s third HTTP round at 2.60) and were run again alone below 2; the table gives the re-runs and
the third C# round is left out. Two complete runs agree to within their spreads wherever a row
was measured twice.

**Skipped, with the reason:** Erlang, Elixir, Kotlin and Haskell (not installed); Rust's `tokio` (no
offline crate cache); HTTP for C, C++ and Rust (no HTTP in their standard libraries: a hand-written parser
would measure the parser).
Thread-per-task languages cannot hold a million live threads: C, C++ and Rust `spawn` 1,000,000
threads, 1,000 at a time, each joined (so it measures thread creation), and their `idle` is 4,000
threads against 1,000, not 100,000.

| workload | Nazm | Go | best | Nazm's rank | against the baseline |
| --- | ---: | ---: | --- | --- | --- |
| spawn 1,000,000 tasks, wall | 1,501 ± 31 ms | 271 ± 11 ms | Node 183 ms | **5 of 9** (Node 183, Go 271, C# 493, Java 590, **Nazm 1,501**, Python 4,880, C 13,361, C++ 13,622, Rust 16,640) | 3,645 → 1,501 ms (2.4× faster); 13–14× Go → 5.5× |
| ping-pong, 100,000 round trips | 60.0 ± 23.0 ms (0.60 µs a trip; fastest run 40.8 ms) | 31.4 ± 0.2 ms | Go | **2 of 9** (Go 31, **Nazm 60**, Node 93, C# 294, Rust 329, C++ 390, C 407, Java 469, Python 3,017) | 437 → 60 ms (7.3× faster); 13.9× Go → 1.9× |
| fan-in, 1,000,000 values, 8 producers | 845 ± 213 ms (fastest run 639) | 67.3 ± 0.7 ms | Go | **8 of 9** (Go 67, Rust 146, Java 167, Node 277, C 366, C++ 463, Python 825, **Nazm 845**, C# 934) | 445 → 845 ms: **slower**, and bimodal (below) |
| memory per blocked task | 1,215 B | 2,744 B | C# 331 B | **3 of 9** (C# 331, Node 944, **Nazm 1,215**, Python 1,459, Java 2,012, Go 2,744, C 16,198, C++ 16,515, Rust 19,300) | 17.4 KiB → 1.2 KiB (14×); 6.5× Go → 0.44× |
| HTTP/1.1 requests/s, 64 connections, 10 s | 81,778; 82,164; 82,407 | 91,523; 91,602; 91,595 | Java 93,799; 93,590; 95,338 | **3 of 6** (Java ~94 k, Go ~91.6 k, **Nazm ~82.1 k**, C# 73.4–76.1 k, Node ~51.5 k, Python ~17.2 k) | 0.84–0.86× Go → 0.90× |
| HTTP server RSS under that load | 9.6 MiB | 22 MiB | Nazm | **1 of 6** (Nazm 9.6, Go 22, Python 23, Node 79, C# 83, Java 233) | 11.1 → 9.6 MiB |
| primes, W = 1 | 173.4 ± 0.3 ms | 144.3 ± 0.2 ms | Go | **2 of 8** (Go 144, **Nazm 173**, C 176, C++ 177, Rust 190, Java 208, C# 213, Python 6,488) | 171.6 → 173.4 ms; 1.19× → 1.20× Go |
| primes, W = 10 | 29.7 ± 3.0 ms | 27.8 ± 1.6 ms | Go | **3 of 8**, tied with Rust (Go 27.8, C 28.0, **Nazm 29.7**, Rust 29.7, C++ 30.2, C# 71, Java 73, Python 6,521) | 29.5 → 29.7 ms; 1.12× → 1.07× Go |

**What the numbers say.**
- **Task start-up is 2.4× faster than the baseline and still the largest gap to the lightweight
  models.** 1.5 µs a task; Go 0.27 µs, Node 0.18 µs, C# 0.49 µs, Java 0.59 µs. The OS-thread
  languages (C, C++, Rust) pay 13–17 µs a task and Nazm is ten times ahead of them; only Python's
  asyncio is behind among the task models.
- **A channel hand-off is 7× faster and within 1.9× of Go's, second of nine.** 0.6 µs a round trip
  against Go's 0.31 µs; every OS-thread implementation is 5–7× slower than Nazm, Java's virtual
  threads 8×, Python's asyncio 50×.
- **Fan-in is the one regression and the one place Nazm is near the bottom.** 845 ms against a
  baseline 445 ms and Go's 67 ms (12.5×). It is not noise in the host: with the same program built by
  the baseline's `a4ac8e9f` and by `a6f0fff2` (before this track) and run in the same window below load 2,
  the older compilers gave 490 ± 138 ms and 482 ± 7 ms, `0a52becf` 660 ± 85 and 750 ± 230 ms
  (rows run alone, begun at load 1.93–1.99), and the new runs are bimodal — 231 ms in the
  best, 800 ms and more in the worst. Eight producers on one capacity-1,024 channel after the lock-free
  hand-off of 6.4 is the first thing to look at.
- **Memory per blocked task is 1.2 KiB, third of nine** behind only the stackless models (C# async
  state machines, Node's promises), and under Go's 2.7 KiB; Java's virtual threads 2.0 KiB.
  The three OS-thread languages hold 16–19 KiB a thread, as Nazm did before 6.2.
- **HTTP is within 10% of Go's requests per second at 0.44× its memory** (a loopback load
  generator that shares the ten processors with the server, as before); Java's `httpserver` on virtual
  threads is ahead of both and 24× Nazm's memory.
- **The parallel CPU job is unchanged and as close to Go's as before** (the 20% on one worker is the
  checked overflow of the inner loop); with ten workers Nazm ties Rust and is within 7% of Go.

Not claimed: any lead in concurrency over Go. What the table supports: second of nine on hand-off
latency, third of nine on memory per task, first on HTTP server memory, ahead of every OS-thread
language on spawn, hand-off and memory; behind on fan-in, and behind Go, Node, C# and Java on spawn.
Python's `primes` rows serialise on the interpreter lock (W = 10 costs what W = 1 does).

## R1.5 3.1 (the small-block heap) and 3.4 (ThinLTO) re-measured, on a quiet host (2026-10-19)

The two sections above were measured at load 4–8 from other agents. Four release `nazm` builds on
the same six programs, each program built `--no-cache --opt-level 2` by each: **v0** `b0c57c59`
(before 3.1: C's `malloc`; the commit before `0b7f8749`), **v1** `65ddcd60` (3.1's heap, per-unit
optimisation; `764997dd~2`), **v2** `a6f0fff2` (3.4's ThinLTO) and **v3** `0a52becf`, today's tree. The
builds of v0–v2 are the release binaries left from the earlier quiet-window runs
(`~/.cache/nazm-target-quiet-<commit>`); v3 was built for this one. `hyperfine -N --warmup 3 --runs 15`,
the four builds in one invocation, each invocation begun below load 2 (1.76–1.99) with no cargo, rustc or
nextest running; Apple M1 Pro, macOS 27.2, Apple clang 21.0.0. Every build printed the same answers
(`fib` 9227465, `primes` 216816, `words` byte for byte `words.expected`). The allocation loops
are new files (`bench/compare/nazm/alloc.nz`, `alloc4.nz`), written from 3.1's prose — the section
gave no source — so they reproduce its shape, not its exact program; `words` is the source of its
day (`read_file(..).lines()`, from `b0c57c59`) in the second table, since the current one
(`file_lines`, 3.5) does not compile on the old builds.

| program | v0 (before 3.1) | v1 (3.1) | v2 (3.4) | v3 (today) | 3.1 | 3.4 | v0 → v3 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| string and one-element list, 5,000,000 times | 322.7 ± 20.7 ms | 149.7 ± 0.2 ms | 104.8 ± 2.6 ms | 104.7 ± 0.1 ms | 2.2× faster | −30% | 3.1× faster |
| the same, Cranelift (`--backend cranelift`) | 464.3 ± 4.1 ms | 305.3 ± 3.6 ms | 304.1 ± 3.2 ms | 304.6 ± 2.2 ms | −34% | 0 | −34% |
| four tasks, 1,000,000 strings each | 256.0 ± 6.8 ms | 202.9 ± 5.4 ms | 228.9 ± 17.1 ms | 228.6 ± 4.7 ms | −21% | +13%, noisy | −11% |
| `words`, current source (3.5's `file_lines`) | — | — | — | 103.7 ± 0.2 ms | | | |
| `words`, 3.3's source | 114.1 ± 0.5 ms | 113.6 ± 0.3 ms | 104.0 ± 0.7 ms | 103.4 ± 0.2 ms | −0.4% | −8.4% | −9.4% |
| `fib(35)` | 44.2 ± 0.1 ms | 44.3 ± 0.2 ms | 44.3 ± 0.2 ms | 44.2 ± 0.2 ms | 0 | 0 | 0 |
| `primes`, one worker | 172.0 ± 0.2 ms | 172.0 ± 0.2 ms | 173.2 ± 0.3 ms | 173.3 ± 0.3 ms | 0 | +0.7% | +0.8% |
| `hello` start-up | 1.9 ± 0.0 ms | 1.9 ± 0.0 ms | 1.9 ± 0.0 ms | 1.9 ± 0.0 ms | 0 | 0 | 0 |

Binary sizes (bytes), v0 / v1 / v2 / v3: `hello` 51,208 / 51,304 / 34,648 / 34,632; `fib` 51,880 /
51,976 / 35,208 / 35,096; `words` (3.3's source) 76,728 / 76,872 / 86,728 / 86,872 and v3's current
`words` 87,880; the allocation loop 51,528 / 51,672 / 34,824 / 34,808. Peak memory: both allocation loops
1.7–2.1 MiB on every build; 3.3's `words` 19.9 MiB on every build, the current `words` 8.6 MiB (`file_lines`
reads a chunk at a time, 3.5).

**What this confirms.** 3.1's heap: **2.2× on the string-and-list loop** (3.1 recorded 2.5×) and
−34% on Cranelift's (−22% recorded); four tasks −21% (−16% recorded, noisy there too). 3.4: **`words`
−8.4%** (−9.2% recorded), `fib` and `primes` unchanged, binaries 16,500 bytes smaller for the tiny
programs, 10,000 bytes larger for `words`. **What it does not:** 3.4's recorded 81.0 ms on the allocation
loop (−29%) is 104.8 ms here (−30% of this loop's 149.7 — the ratio holds, the absolute does not,
because the loop is a reconstruction); four tasks got 13% slower with 3.4 (202.9 → 228.9 ms, σ 17 on v2, 5 on v1
and v3; v3 agrees with v2, 228.6 against 228.9, so the slowdown has held since 3.4: the
cause is not profiled here). The heap's cost on
`words` is none: it allocates nothing in its loop.

Builds with `NAZM_CACHE_DIR` private to each, `hyperfine -N --runs 10`, `-O2`, begun at load
1.60–1.96 (`bench/compare/nazm/fib.nz`; `words` in 3.3's source so every build compiles it):

| build | v0 | v1 | v2 | v3 | v2 → v3 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `fib`, cold (`--no-cache`) | 209.1 ± 0.9 ms | 241.7 ± 0.8 ms | 223.5 ± 1.0 ms | 113.7 ± 0.7 ms | 2.0× faster |
| `fib`, warm | 81.5 ± 0.5 ms | 82.1 ± 1.0 ms | 83.0 ± 0.9 ms | 30.7 ± 0.2 ms | 2.7× faster |
| `words`, cold | 884.2 ± 1.3 ms | 918.8 ± 1.5 ms | 796.7 ± 2.5 ms | 241.5 ± 3.0 ms | 3.3× faster |
| `words`, warm | 103.5 ± 0.6 ms | 106.0 ± 0.7 ms | 110.8 ± 1.1 ms | 47.1 ± 0.4 ms | 2.4× faster |

3.4's own build numbers reproduce on v1 → v2: `words` cold 918.8 → 796.7 ms (−13%; recorded 960.7 → 840.2),
warm 106.0 → 110.8 ms (+4.5%; recorded +5.7%). The step from v2 to v3 is the compiler-speed track
(units generated and compiled side by side, no relink of an unchanged program, two quadratic loops
removed): a warm `words` build is 47 ms, inside 7.2's 100 ms budget, where the *Build speed*
section measured 125 ms.

## The compilers' growth, phase by phase, re-measured (quiet window, 2026-10-19)

The 7.1–7.2 audit run again on `0a52becf` (the tree after the compiler-speed track and the quadratic
loops found by that audit), with the same programs and method: `bench/complexity/gen.py` shapes
**lines** (n = 2,000, so 2,104 to 16,104 lines), **nest** (25 to 200 `if`s deep), **chain** (60 to 480
terms) and **modules** (10 to 80), timed by `bench/complexity/measure.py`, the median of 5 runs after one
warm-up, peak memory the largest `maximum resident set size` of `/usr/bin/time -l`, every measurement
waiting for a 1-minute load below 2 with no cargo, rustc or nextest running: 360 measurements, begun at load
1.29–2.16 (three above 2: 2.16, 2.01 and 2.08, none a point a finding rests on). Release `nazm`
from `0a52becf`, the Nazm-written drivers `tokens`, `tree`, `diagnose`, `pipeline` and `nzcg` built by it
as `toolchain/*/tests/run.sh` build them, `refdump` release. Apple M1 Pro, macOS 27.2. Exponent: log2(t(8n)/t(4n)),
the empty program's time subtracted, **bold** above 1.25; "flat" is a range within 3 ms.

| phase | lines 2,104 → 16,104 | exp. | nest 25 → 200 | exp. | chain 60 → 480 | exp. | modules 10 → 80 | exp. |
| --- | --- | ---: | --- | ---: | --- | ---: | --- | ---: |
| **Rust** `check --no-cache` | 12.1 → 42.3 ms, 13 → 54 MiB | 1.01 | flat (8.4 → 9.8 ms) | — | flat (8.3 → 9.1 ms) | — | 12.1 → 38.6 ms | 1.03 |
| Rust `check`, cache warm | 11.7 → 38.4 ms | 1.01 | flat | — | flat | — | 11.5 → 35.4 ms | 1.06 |
| Rust `core-ir` | 24.2 → 131.4 ms, 20 → 103 MiB | 1.01 | 8.9 → 18.7 ms | **1.54** | 9.1 → 16.4 ms | **1.61** | 17.6 → 82.3 ms | 0.99 |
| Rust `mir` | 18.4 → 87.0 ms, 17 → 73 MiB | 1.00 | flat (8.5 → 10.9 ms) | — | flat (8.5 → 11.0 ms) | — | 15.5 → 61.3 ms | 1.04 |
| Rust `lir` | 37.2 → 212.0 ms, 22 → 105 MiB | 0.97 | 9.3 → 13.7 ms | 1.06 | 10.5 → 21.4 ms | 0.98 | 23.3 → 121.9 ms | 1.02 |
| Rust `build --no-cache` (LLVM, `-O0`) | 198 → 809 ms, 41 → 141 MiB | 0.97 | 97 → 110 ms | **1.51** | 100 → 132 ms | 1.09 | 154 → 535 ms | 1.04 |
| Rust `build`, warm | 68 → 263 ms | 0.97 | flat (35.6 → 41.2 ms) | — | 36.4 → 46.5 ms | 0.85 | 50 → 132 ms | 1.07 |
| Rust `build --opt-level 2 --no-cache` | 748 → 4,363 ms | 1.19 | 111 → 117 ms | 0.65 | 113 → 133 ms | **1.43** | 219 → 791 ms | 1.01 |
| **Nazm** lexer (`tokens.nz`) | 16.5 → 83.2 ms, 10 → 50 MiB | 0.97 | 6.4 → 9.8 ms | **1.49** | flat (6.5 → 8.1 ms) | — | flat | — |
| Nazm parser (`tree.nz`, with its dump) | 42.0 → 274.3 ms, 26 → 162 MiB | 0.97 | 7.6 → 23.6 ms, 4 → 24 MiB | **1.46** | 7.4 → 19.1 ms, 4 → 18 MiB | **1.40** | flat | — |
| Nazm `diagnose --syntax` | 23.2 → 128.8 ms | 0.95 | 7.0 → 11.7 ms | 1.14 | flat | — | flat | — |
| Nazm check (`diagnose`) | 84.3 → 592.7 ms, 15 → 83 MiB | 1.13 | 22.2 → 44.0 ms | **1.46** | 21.7 → 32.1 ms | 0.99 | 50.6 → 275.4 ms | 1.06 |
| Nazm Core IR (`diagnose --core`) | 341 → 2,516 ms, **55 → 352 MiB** | 1.02 | 29.3 → 103.9 ms, 10 → 46 MiB | 1.24 | 30.1 → 95.6 ms, 13 → 64 MiB | 1.11 | 171 → 1,237 ms, 30 → 179 MiB | 1.03 |
| Nazm MIR (`pipeline mir`) | 276 → 2,028 ms, 22 → 137 MiB | 1.00 | refused from 100 deep | — | refused at 480 terms | — | 131 → 1,005 ms | 1.02 |
| Nazm LIR (`pipeline lir`) | 371 → 2,715 ms, 28 → 193 MiB | **1.00** | refused from 100 deep | — | refused at 480 terms | — | 175 → 1,364 ms | 1.03 |
| Nazm code generator (`nzcg`) | 86.9 → 708.8 ms, 13 → 78 MiB | 1.22 | 8.0 → 16.6 ms | **1.02** | 10.4 → 36.6 ms | **0.99** | 43.6 → 301.6 ms | 1.02 |

**What the 7.1 findings did.**
1. *The Nazm pipeline's LIR was quadratic in a module's size* (1.69, 579 → 12,943 ms): **fixed**, 1.00, 371 →
   2,715 ms (4.8× faster at 16,104 lines).
2. *The Nazm code generator was quadratic in a function's blocks* (2.67 on `nest`, 1.70 on `chain`): **fixed**,
   1.02 and 0.99: the 200-deep function 233.9 → 16.6 ms, the 480-term chain 159.1 → 36.6 ms.
3. *The Rust MIR was quadratic in an expression chain's length* (1.78, 12.2 → 46.6 ms and 11 → 97 MiB):
   **fixed**: 8.5 → 11.0 ms, memory flat; the warm build's 1.61 is 0.85 and the `-O0` build's 1.31 is 1.09.
4. *The Nazm Core IR lowering's memory* (123 MiB for the 54-line chain, 126 MiB for the 200-deep function,
   471 MiB at 16,104 lines): **halved, not gone** — 64, 46 and 352 MiB; the time exponents on `chain` and
   `nest` fall from 1.34 and 1.49 to 1.11 and 1.24.
5. *The Nazm checker and parser grow 1.4–1.5 with nesting*: **unchanged** (check 1.41 → 1.46, parser 1.50 → 1.46,
   22 → 44 ms and 4 → 24 MiB at 200 deep); the lexer joins them at 1.49 on `nest` (6.4 → 9.8 ms, a 3.4 ms range).
   Rust's `core-ir` still grows 1.54 and 1.61 on `nest` and `chain` (9 → 19 ms and 9 → 16 ms: small in
   absolute terms; its memory 7 → 21 MiB at 200 deep), and the Rust `-O0` build 1.51 on `nest`
   (97 → 110 ms).

Cells above 1.25: eight, at 7.1 fourteen, among them four quadratic loops. All eight are ranges of 3–25 ms
on the nesting and chain programs; none is a loop that costs on ordinary code. The two limits found stand: a sum
of 512 terms is refused by the Rust parser, and the Nazm pipeline refuses Core IR nested deeper than 256 JSON
levels (a 100-deep `if` nest, a 480-term chain).

**Where the Rust build's time goes** (`--timings`, medians; lines 16,104 / modules 80), against 7.1's in
parentheses: load 16.6 / 19.3 ms (37.3 / 26.5), front end 23.5 / 18.0 (43.4 / 28.9), MIR 11.5 / 6.4 (11.9 / 6.8), LIR
0.7 / 0.5, IR generation 142.9 / 18.1 (144.8 / 68.5), native compile 530.5 / 388.8 uncached (646.5 / 2,778.5) and 37.6 /
55.2 warm (37.9 / 53.6), link 57.2 / 64.2 (55.6 / 63.5). **Many modules cost 7× less to compile** (the 80-module
program's native compile 2.78 s → 0.39 s: the units are compiled side by side now). On a program of a few lines:
load 0.4 (3.3), front end 0.4 (0.5), native compile 35.2 uncached or 23.7 warm (116.8; 24.6), link 50.4 uncached and
**0.8 warm** (49.5): **a warm build of a small program is 26.3 ms in `--timings`, from 78 ms** (an unchanged program
is not linked again).

**Constant factors, Nazm-written against Rust (lines, 16,104).** Lexing 5.2 against 2.8 µs a line (4.8 against 2.4 at
7.1); the whole check 368 against 26 µs a function (14×, from 8×: Rust's check got 1.7× faster, Nazm's did not); Core
IR 1.56 ms a function; MIR 1.26 ms a function in the pipeline; LIR 1.69 ms in the pipeline (reading the Core IR's
JSON, as before); code generation by `nzcg` 440 µs a function (480).

**7.2's latency budgets against today** (Rust `nazm`): `nazm check` of a small program 4.2 ms wall, from 10.5 (budget
≤ 15 ms, met; target ≤ 1 ms in process); a warm `nazm build` of a small program 26.3 ms in `--timings` and 30.5 ms wall
for `hello` (budget ≤ 100 ms, met; target ≤ 25 ms, nearly); front end per function 26 µs as `check` (≤ 40 µs, met);
MIR per function 7.1 µs (≤ 10 µs, met); LIR per function 0.4 µs (≤ 1 µs, met); IR generation per function 89 µs (≤ 120,
met); Nazm-written check per function 368 µs (≤ 450, met; target ≤ 2× the Rust compiler's: 14×, not met); growth: eight
cells above 1.25 (budget: none).

## Build speed re-measured: `nazm check` and `nazm build`, cold and warm (quiet window, 2026-10-19)

`hyperfine -N` (10 runs; 5 for the cold `-O0` builds and for `compiler/diagnose.nz`; 3 for its cold `-O2`) of the
release `nazm` of `0a52becf`, on the same three programs as *Build speed* above: `hello`, `words`
(`bench/compare/nazm/`) and `compiler/diagnose.nz` with the `compiler/` modules it imports (`compiler/` now holds
51,063 lines in 23 files, from 50,315). Cold is `--no-cache`; warm is the same build again with the user cache and
the project store filled. Each measurement begun below load 2 (1.85–1.99) with no cargo, rustc or nextest running;
caches in the run's own directory. Apple M1 Pro, macOS 27.2.

| program | `check --no-cache` | `check`, warm | build cold `-O0` | build warm `-O0` | build cold `-O2` | build warm `-O2` | binary `-O0` / `-O2` | peak RSS, cold `-O0` / `-O2` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `hello` | 4.2 ± 0.1 ms (7.4) | 4.2 ± 0.1 ms (7.5) | 92.1 ± 1.4 ms (177.5) | 30.5 ± 0.3 ms (88.5) | 104.3 ± 1.6 ms (192.4) | 30.8 ± 0.2 ms (85.5) | 51,336 / 34,632 B | 37 / 56 MiB (56) |
| `words` | 11.5 ± 0.1 ms (18.7) | 10.4 ± 0.1 ms (20.2) | 201.3 ± 1.2 ms (861.7) | 57.6 ± 0.5 ms (124.5) | 361.2 ± 4.6 ms (1,156) | 58.0 ± 0.4 ms (131.3) | 106,200 / 87,880 B | 38 / 78 MiB (78) |
| `compiler/diagnose.nz` | 166.7 ± 1.1 ms (297.8) | 152.9 ± 0.7 ms (331.5) | 1.689 ± 0.002 s (4.135) | 0.593 ± 0.002 s (1.024) | **20.32 ± 0.05 s** (26.65) | 0.597 ± 0.002 s (1.114) | 5.43 / 5.04 MB | 339 / **736 MiB** (724) |

The figure in parentheses is *Build speed*'s, 2026-10-17. Start-up of the `-O2` `hello`: 1.9 ± 0.0 ms.

**What changed.** A warm build of an unchanged program is 1.7–2.9× faster (`hello` 88.5 → 30.5 ms, `words` 124.5 →
57.6 ms, the front end 1.024 → 0.593 s): 7.2's 100 ms budget is met by `words` at 58 ms, and the ≤ 25 ms target is
within 6 ms for `hello`. Cold builds are 1.8–4.3× faster on the small programs (`words` `-O0` 862 → 201 ms: the
runtime's units and the program's compile side by side) and 1.3–2.4× on the large one (`-O0` 4.1 → 1.7 s; `-O2`
26.7 → 20.3 s). `check` is 1.6–1.8× faster, and **with its cache warm is now faster than `--no-cache`** (10.4 against
11.5 ms on `words`, 152.9 against 166.7 ms on the front end), where it was 8–11% slower. What did not change: a cold
`-O2` build of the front end takes 20.3 s and 736 MiB (`-O0`: 1.7 s and 339 MiB): the memory is LLVM's, on one unit of
51,000 lines. The comparison with the other compiled languages' build times is in the run below (*Eighteen
languages, re-run*).

## Eighteen languages on every parameter, re-run and measured (quiet window, 2026-10-19)

`python3 bench/compare/compare.py NAZM OUT --runs 10`, Nazm release from `0a52becf`, against the same
eighteen languages and toolchains as *Eighteen languages on every parameter the comparison measures* (Apple clang
21.0.0, Go 1.27.2, rustc 1.98.1, Zig 0.17.0, OpenJDK 27, .NET 10.0.402, Swift 6.4, Python 3.15.0, Ruby 4.0.7, Node 24.13.0,
Bun 1.3.10, Free Pascal 3.2.2, GNAT 16.1.0, GNU Fortran 16.2.0, GnuCOBOL 3.2.0, hyperfine 2.0.0; Erlang, Elixir, Kotlin,
Haskell, OCaml, Nim, Crystal, D and Odin are not installed). The checks column and every program are those of
that run; COBOL's `fib` is now measured by the harness (its exit status was fixed). Begun at load 1.56 with no
cargo, rustc or nextest running and nothing else running (a macOS background daemon held about 0.8 of a
processor); the loads before `hello`, `fib`, `words` and `primes` W = 1 were 1.56, 2.32, 1.81 and 1.93 (`compare.py`
does not wait between programs), so `fib` was run again alone at load 1.55 (`--only fib`) and the table gives that run
(44.2 ms; the first run's 44.3 ms agrees); the `primes` W = 10 row began at 2.44, the 1-minute average carrying W = 8's
own workers, and the quiet-window concurrency run's W = 10 (below) agrees with it.

**Nazm's rank on each parameter**, among the languages (each language's best measured row; Nazm's figures from its
`--no-cache` row, its warm build from its user-cache row; lower is better everywhere; the interpreter row left out;
in parentheses the previous run's, *Eighteen languages …*, 2026-10-17):

| workload | run time | peak RSS | binary | build cold | build warm | lines | characters | run time among rows checking overflow and bounds |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| hello (start-up) | 1.93 ms, **#4** of 18 (Assembly 1.86, C 1.90, C++ 1.91: within 0.07 ms) (#3) | 1.7 MiB, **#1** of 18 (tied with assembly, C, C++) | 34.6 KB, #5 of 13 | **107 ms, #3 of 14** (assembly 63, C 67; was 194, #7) | 130 ms, #7 of 14 (Go 61; was 164, #8) | 1, **#1** of 18 | 38, #6 of 18 | **#1** of 10 (Swift 1.99, Rust 2.23) |
| fib(35) | 44.2 ms, #9 of 18 (Fortran 3.7, Ada 13.3, C 35.3) (#9 of 17) | 1.7 MiB, #4 of 18 | 35.1 KB, #4 of 13 | 115 ms, #5 of 14 (was 231, #7) | 137 ms, #6 of 14 (was 172, #7) | 6, #8 of 18 | 99, #7 of 18 | #3 of 10 (Fortran 3.9, Ada 13.3, Rust 44.5) |
| words | 103.8 ms, #6 of 16 (Zig 47.8, Rust 65.7, C 73.6, Fortran 85.3, Go 88.2) (115.4, #6) | 8.6 MiB, **#3** of 16 (C++ 2.3, Ada 3.0) | 87.9 KB, #5 of 11 | **352 ms, #6 of 12** (C 77, Fortran 171, Go 217, Rust 236; was 1,166, #10) | 370 ms, #6 of 12 (Go 62, C 78, Fortran 161, Rust 235; was 718, #7) | 11, #6 of 16 | 242, **#3** of 16 | #3 of 10 (Zig 53.8, Rust 66.7) |
| primes, W = 1 | 173.3 ms, **#3** of 7 (Go 144.5, Rust checked 167.0) (173.6, #3) | 2.0 MiB, #4 of 7 | 71.8 KB, #3 of 6 | 241 ms, #4 of 7 (was 464, #5) | 226 ms, **#3** of 7 (was 276, #4) | 43, #6 of 7 | 734, #6 of 7 | **#2** of 4 (Rust checked 167.0) |
| primes, W = 8 | 23.9 ms (7.27×), **#3** of 7 (Go 21.3, Rust checked 23.3) (24.3, 7.14×) | 2.1 MiB, #4 of 7 | | | | | | **#2** of 4 |
| primes, W = 10 | 27.4 ms (6.32×), **#3** of 7, tied with Rust and C within 0.4 ms (Go 26.2) (31.8, 5.46×, #4) | 2.2 MiB, #4 of 7 | | | | | | #2 of 4 |

Every row, medians in milliseconds (σ under 2% of the median except where given), peak RSS in MiB, build cold / warm in
milliseconds (`fib` from the second run):

| language, build | checks | hello | fib | words | words RSS | primes W=1 | build cold / warm (words) | lines / chars (words) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Nazm** `--opt-level 2` | overflow, bounds, memory; races refused | 1.9 | 44.2 | 103.8 | 8.6 | 173.3 | 352 / 370 (user cache) | 11 / 242 |
| C `clang -O2` | none | 1.9 | 35.3 | 73.6 | 15.3 | 176.3 | 77 / 78 | 41 / 1,219 |
| C, ASan + UBSan | overflow, bounds, memory | 14.3 | 56.8 | 111.8 | 31.9 | 198.3 | 89 / 90 | |
| C++ `clang++ -O2` | none | 1.9 | 35.3 | 158.1 | 2.3 | 176.7 | 795 / 788 | 18 / 589 |
| C++, ASan + UBSan | overflow, bounds, memory | 14.3 | 56.7 | 482.4 | 18.0 | 199.6 | 1,245 / 1,244 | |
| Rust `-C opt-level=3` | bounds, memory, races; overflow wraps | 2.2 | 35.7 | 65.7 | 14.9 | 191.5 | 322 / 235 | 15 / 438 |
| Rust, overflow checks | overflow, bounds, memory, races | 2.2 | 44.5 | 66.7 | 14.9 | 167.0 | 236 / 236 | |
| Zig `ReleaseFast` | none | 2.5 | 36.0 | 47.8 | 14.9 | — | 8,140 / 8,210 | 24 / 1,105 |
| Zig `ReleaseSafe` | overflow, bounds | 2.5 | 44.7 | 53.8 | 14.9 | — | 9,091 / 9,068 | |
| Go | bounds, memory; overflow wraps | 2.9 | 39.5 | 88.2 | 61.2 | 144.5 | 217 / 62 | 26 / 478 |
| Swift `-O` | overflow, bounds, memory | 2.0 | 44.7 | 482.6 | 178.8 | — | 1,065 / 802 | 11 / 381 |
| Fortran `gfortran -O2` | none | 3.6 | 3.7 ¹ | 85.3 | 15.9 | — | 171 / 161 | 63 / 1,490 |
| Fortran, `-fcheck=all -ftrapv` | overflow, bounds | 3.7 | 3.9 ¹ | 149.1 | 15.9 | — | 191 / 190 | |
| Ada `gnatmake -O2` | overflow, bounds | 2.7 | 13.3 ¹ | 247.5 | 3.0 | — | 3,111 / 3,010 | 56 / 1,476 |
| Pascal `fpc -O3` | none | 2.1 | 74.4 | 590.1 | 37.7 | — | 1,004 / 939 | 31 / 842 |
| COBOL `cobc -O2` | none | 7.2 | 7,656.5 | — | — | — | — | — |
| Assembly, by hand | none | 1.9 | 44.1 | — | — | — | — | — |
| Java (OpenJDK 27) | bounds, memory; overflow wraps | 29.8 | 60.1 | 386.7 | 216.5 | 208.3 | 348 / 355 | 18 / 640 |
| C# (.NET 10) | bounds, memory; overflow wraps | 32.4 | 79.3 | 270.7 | 192.7 | 211.7 | 952 / 729 | 10 / 458 |
| TypeScript (Bun) | bounds, memory | 11.2 | 66.9 | 292.1 | 237.3 | — | — | 8 / 362 |
| JavaScript (Node) | bounds, memory | 30.5 | 135.7 | 377.5 | 297.3 | — | — | 8 / 340 |
| Python 3 | bounds, memory; no overflow | 25.1 | 1,160.2 | 234.1 | 154.0 | — | — | 6 / 195 |
| Ruby | bounds, memory; no overflow | 42.1 | 975.9 | 349.8 | 136.8 | — | — | 3 / 131 |
| Nazm, interpreter | as Nazm | 4.1 | 5,225.8 | 25,210.7 | 20.8 | — | — | 11 / 242 |

¹ GCC's optimiser (Fortran and Ada are both GCC) turns the doubly recursive `fib` into far fewer calls; the
hand-written assembly `fib` (44.1 ms, a plain recursive call per call) is the honest floor for a call-per-call `fib`
on this core.

**What changed since 2026-10-17.** `words` 115.4 → 103.8 ms (−10%: the preemption poll's cost is gone with
preemption by interrupt, and `file_lines` and ThinLTO are in); `fib` 44.8 → 44.2; `primes` W = 1 173.6 → 173.3 ms,
W = 8 24.3 → 23.9, W = 10 31.8 → 27.4 ms. **Builds are the largest move**: a cold `words` build 1,166 → 352 ms (rank #10 → #6 of 12: behind C, Fortran, Go, Rust and Java, whose 348 ms is within 1%, and ahead of C++, Pascal, Swift, C#, Ada and Zig); warm 718 → 370 ms; `hello` cold 194 → 107 ms (#7 → #3 of 14, behind only the assembly and C). **Where Nazm
leads:** start-up among checked languages (1.93 ms, first of ten rows), peak memory (first on `hello`, third of sixteen on
`words`), the shortest `hello`, the third-shortest `words` by characters, and the parallel job among checked rows
(second only to checked Rust, within 1–4%). **Where it is behind:** `words` time (Zig 2.2×, Rust 1.6×, C 1.4×,
Fortran 1.2×, Go 1.2× faster), `fib` against unchecked C/C++/Rust/Zig (1.26×: the overflow checks; checked Rust is 44.5),
and build time against C, Rust's cached build, Go and Fortran on `words` (a cold build is 4.6× C's; warm, 370 ms against Go's
62 ms and C's 78 ms).

## Fan-in and the four-task program after their fixes, measured (quiet window, 2026-10-19)

The two regressions of the quiet-window runs above, after `6b5d066e` (a channel waiter is counted out by
whoever takes it off a list, runtime ABI 50: woken waiters no longer hold every send and receive on the
locked path) and `26e5e64a` (a whole-program link generates for the target's baseline CPU, so ThinLTO's
atomics are single LSE instructions on arm64 rather than exclusive-load retry loops). The same sources built
`--no-cache --opt-level 2` by the release `nazm` of `0a52becf` and of `26e5e64a`, run side by side in one
`hyperfine -N --warmup 3` call (20 runs fan-in, 15 the four-task `alloc4.nz`), each begun below load 2 (1.82,
1.56) with no cargo, rustc or nextest running. Apple M1 Pro, macOS 27.2. Both fan-in builds print 499999500000.

| program | `0a52becf` median (min–max) | `26e5e64a` median (min–max) | change |
| --- | ---: | ---: | --- |
| fan-in, 1,000,000 values, 8 producers | 908.1 ms (68.0–1,490.3); CPU 4.89 s | **365.9 ms** (244.7–798.3); CPU 2.37 s | 2.5× faster; below the 445 ms baseline |
| four tasks (`bench/compare/nazm/alloc4.nz`) | 294.4 ms (261.0–436.8); CPU 1.14 s | **214.2 ms** (199.1–234.5); CPU 0.85 s | −27%; within 5% of v1's 203 ms |

Fan-in is still spread (σ about a third of the mean) and 5.4× Go's 67 ms: the remaining gap is the
many-producer path of the channel itself, not the regression.

## nbody and binary-trees in every language, measured (quiet window, 2026-10-19)

`python3 bench/compare/compare.py NAZM OUT --runs 10 --only nbody,bintrees` at `7963c0c9`, the release `nazm`
of `26e5e64a` (`--opt-level 2`), the toolchains of *Eighteen languages, re-run* above. nbody: the Benchmarks
Game's five bodies, 5,000,000 steps; binary-trees: depth 18. Every row printed the expected output. Nazm's
interpreter is not timed on these two (minutes a run, never ranked); COBOL and the hand-written assembly have
no source. nbody began at load 1.91 and binary-trees at 2.33 (`compare.py` does not wait between programs; the
1-minute average carried nbody's own runs), with no cargo, rustc or nextest running. Apple M1 Pro, macOS 27.2.

**Nazm's rank** among the languages (each language's best row; lower is better):

| program | run time | peak RSS | binary | build cold | build warm | lines | characters | among rows checking overflow and bounds |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| nbody | 228.5 ms, **#3** of 16 (Rust 154.1, Zig 160.3; C 287.6, Go 294.7, Fortran 305.2) | 1.70 MiB, **#1** of 16 | 50 KiB, #4 of 12 | 175 ms, **#3** of 12 (C 92, Pascal 165) | 172 ms, #5 of 12 (Go 61) | 79, #8 of 16 | 2,452, #4 of 16 | **#3** of 7 (Rust checked 154.1, Zig safe 160.6) |
| binary-trees | 3,804 ms, **#14** of 16 (Java 350, Bun 557, Node 676, Go 866, C 1,154, Rust 1,314) | 163 MiB, #15 of 16 (C 17.8 MiB) | 67 KiB, #5 of 12 | 203 ms, #5 of 12 (C 76) | 205 ms, #5 of 12 (Go 60) | 37, #14 of 16 | 973, #12 of 16 | #3 of 7 (Fortran checked 1,175, Ada 1,209; Zig safe 3,695) |

**What the numbers say.** nbody, floating point in a fixed array, is ahead of C, C++, Go and Fortran (1.26× C's
speed) and behind only Rust and Zig, with the least memory of all. binary-trees is the largest gap measured so
far: 3.3× C, 11× Java (a generational collector built for exactly this), and 9× C's memory — allocation and
release of many small boxed nodes (`enum Tree` with `Box[Tree]`) is the path to work on, and the program is
long beside the languages with classes. Not claimed: any lead on binary-trees.

## binary-trees after the box and free-list fixes, measured (quiet window, 2026-10-19)

`python3 bench/compare/compare.py NAZM OUT --runs 10 --only bintrees` at `95793836` (runtime ABI 51: a box holds one
element, a one-thread program keeps every freed small block, a release that is not the last is inlined), begun at
load 1.82 with no cargo, rustc or nextest running and Apple's `knowledgeconstructiond` stopped. Every row printed the
expected output; the other languages' rows agree with *nbody and binary-trees* above to within 3%.

| | before (`26e5e64a`) | after (`95793836`) | rank among 16 languages |
| --- | ---: | ---: | --- |
| run time, median | 3,804 ms | **1,971.7 ms** (1.93× faster) | #14 → **#13** (Java 355, Bun 568, Node 696, Go 898, C# 1,078, Fortran 1,116, C 1,158) |
| peak RSS | 163 MiB | **98.3 MiB** (−40%) | #15 → **#12** (C 17.8 MiB) |
| among the 7 rows checking overflow and bounds | | | **#4** (Fortran checked 1,182, Ada 1,222, Rust checked 1,384); the earlier section's "#3 of 7" should read #5 |

Against C: 1.7× the time and 5.5× the memory, from 3.3× and 9×. What remains is the box's representation (a header
block plus a data block where C has one node) and the retain/release pairs of a MIR without moves —
performance-leadership 8.2, for the optimisation stage after R8. Not claimed: any lead on binary-trees.

## Fan-in and start-up before their fixes: counters and call stacks, measured (quiet window, 2026-11-29)

`fan-in-and-start-up` 0.5 (FS0's profile), the record the fixes FS1–FS4 are chosen by. Step 2 of
`bench/compare/quiet-window-0-12-0.sh` (the copyright holder's decision H1: the macOS host, heap-limited builds
through `host-run`) and step 3, the concurrency round, in one window (2026-11-29 08:41–09:32 UTC, load 1.46 at its
start, 1.35 at its end, every program begun after the script's settle). Apple M1 Pro, 10 processors, 32 GiB,
macOS 27.2.1. The `nazm` was the macOS self-build's stage 3 of main `19796022` (runtime ABI 54, FS0's trace in it;
the script's checkout was `8ce39ef8`, which changes no runtime text); `bench/compare/nazm/spawn.nz` and `fanin.nz`
built `--opt-level 2 --heap-limit 2G`, each run through `cargo xtask host-run` (whose clock is read when the child
exits since `5e34573f`; the window before that fix, `qw-1`, had a 20 ms polling error and is not used). Every
profile run had `NAZM_SCHED_TRACE=1`, so its times include the trace's own counting (a thread-local look-up per
count; `nz.trace_count` and `_tlv_get_addr` are in the fan-in stacks): its times are for comparing the cells with
one another, and the round's untraced times stand beside other languages. One warm-up and five runs a cell;
median (min–max) in ms.

**Start-up**, 1,000,000 tasks spawned by `main` in one scope:

| `NAZM_WORKERS` | 1 | 2 | 4 | 10 |
| --- | ---: | ---: | ---: | ---: |
| wall, median (min–max) | 260.4 (258.4–289.0) | 334.2 (329.8–340.6) | 792.7 (788.7–809.4) | 1,631.8 (1,600.3–1,667.5) |
| signals to sleeping workers | 0 | 140–316 | 1,082–1,611 | 60,131–62,036 |
| steals (tasks stolen) | 0 | 50,136–53,752 (154,584–160,017) | 335,879–339,375 (419,709–423,386) | 509,717–513,221 (520,733–521,963) |
| spins that found work / went empty | 0 | 164,432–176,956 / 4–6 | 360,805–369,264 / 253–423 | 504,109–511,340 / 43,163–45,730 |
| workers gone to sleep | 1 | 4–6 | 253–415 | 42,428–44,953 |

It gets slower with every worker added. At 10 workers a steal takes about one task (520,733 stolen in 509,997
steals): idle workers spin, see a worker's unstarted count above one, lock that worker and take one. The call
stacks (`sample`, 5,000,000 tasks at the default 10 workers, 2,280 samples a thread at 1 ms) say where the time
goes. `main`, which spawns every task: 655 samples (29%) waiting for a worker's mutex in `nz.task_start` (577 in
`__psynch_mutexwait`), 547 (24%) in that mutex's unlock handing it to a waiter (`__psynch_mutexdrop`), 241 (11%)
signalling a sleeping worker (`pthread_cond_broadcast`), about 300 (13%) in `malloc` (the argument block and the
task record; under `--heap-limit` the system allocator, not the small-block heap), the rest its own code. A worker
(the first, typical of the ten): 981 (43%) reading the clock in `nz.pool_spin` (`clock_gettime` →
`mach_continuous_time`, once a round), about 560 (25%) waiting for a victim's mutex in `nz.pool_steal`, 253 (11%)
asleep, 84 (4%) relocking itself after a spin, 23 (1%) reading the clock in `nz.pool_timers` with no timer set.
Over all twelve threads, 40% of the samples are clock reads and 27% are mutex waits. Not in any stack: the four
process-wide counters per task (S4: `nz.pool_live`, `nz.pool_peak`, `nz.pool_next`, `nz.sched_spawned`) and the
join lock (S6: `join_wait` is 0 at 2 workers and more, 406–4,913 at one).

**Fan-in**, 1,000,000 values sent by P producer tasks into one channel of capacity 1,024, `main` receiving:

| producers \ `NAZM_WORKERS` | 1 | 2 | 4 | 10 |
| --- | ---: | ---: | ---: | ---: |
| 1 | 75.0 (74.7–75.3) | 75.2 (74.5–75.4) | 76.1 (75.2–80.5) | 75.2 (74.9–76.4) |
| 2 | 75.2 (75.0–75.3) | 86.9 (82.4–90.7) | 86.3 (83.6–88.5) | 89.5 (85.1–89.9) |
| 4 | 75.1 (74.9–75.3) | 84.5 (83.4–87.9) | 246.7 (103.9–250.5) | 261.5 (246.3–265.0) |
| 8 | 75.0 (74.7–75.2) | 81.9 (77.7–83.3) | 179.1 (170.3–274.8) | 350.3 (186.3–377.5) |
| 16 | 75.0 (74.9–75.3) | 86.5 (76.6–88.8) | 186.5 (177.2–219.8) | 366.5 (277.8–386.3) |

Failed compare-and-swaps claiming a position (`cas_failed`, a million values each run):

| producers \ `NAZM_WORKERS` | 1 | 2 | 4 | 10 |
| --- | ---: | ---: | ---: | ---: |
| 1 | 0 | 0 | 0 | 0 |
| 2 | 0 | 801,793–864,078 | 818,144–865,852 | 820,042–887,850 |
| 4 | 0 | 403,737–881,818 | 1,458,057–2,370,733 | 2,327,720–2,660,862 |
| 8 | 0 | 211,820–816,886 | 1,535,330–2,726,800 | 1,680,181–4,889,495 |
| 16 | 0 | 109,107–858,246 | 1,732,316–2,090,745 | 3,190,662–5,080,397 |

What the counters show. Over the 75 runs at two workers or more, the wall time follows the failed claims (Pearson
r = 0.97; about 70 ns a failure over a 53 ms floor) and not the parks (r = −0.23): the slow mode of the bimodal
cells is the one with more failed claims (8 producers at 10 workers: 1,680,181 failures in the 186 ms run,
4,265,473–4,889,495 in the 350–378 ms ones), so the bimodality is how many producers contend at once, which is C6
seen through C1 and C2. Parking is rare everywhere: at most 194 parks of senders and receivers together in a run,
at least 0.996 of each side's million operations without the lock (`send_free`, `recv_free`). With one worker the
producers take turns and nothing fails: 75 ms whatever the producer count, `main`'s receiving alone. The call
stacks (8 producers, 10 workers, 48 samples a thread): `main` spent 43 of 48 samples at `nz.chq_after_take` + 4
and + 8, the sequentially consistent load of `waiting` right after the slot's sequentially consistent freeing
store; the producers' samples are in `nz.chq_enq`'s claim loop and at `nz.chq_after_put` + 4, the same load after
the publishing store. `waiting` (offset 24) shares its cache line with `enqueue` (16), which every producer's claim
writes, and with `dequeue` (8).

**The concurrency round**, the same window, untraced (`bench/compare/concurrency_all.sh`, Nazm through `host-run`):

| program | Nazm | Go | Rust | Node | Java | C# |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `spawn` 1,000,000, ms | 1,530.8 ± 35.7 | 256.5 | 16,262.5 | 170.3 | 598.3 | 477.0 |
| `pingpong` 100,000, ms | 67.0 ± 22.7 | 31.2 | 309.6 | 90.4 | 458.0 | 307.8 |
| `fanin` 8, ms | 353.8 ± 61.4 (min 232.7) | 67.2 | 146.9 | 274.1 | 160.0 | 1,032.1 |
| `idle`, bytes a blocked task | 1,214 | 2,772 | 18,928 | 952 | 1,892 | 335 |

What this orders (`openspec/changes/fan-in-and-start-up/tasks.md`, decisions log 2026-11-29): FS4 first — start-up
is the larger gap (6.0× Go) and S1 (`main` locking a worker's mutex once per spawn against that worker and the
thieves) is two thirds of `main`'s samples, S2 (spinners reading the clock every round, stealing one task at a
time under the victim's lock) most of the workers'; then FS1 and FS2 together — the failed claims (C2) and the
shared line (C1) the consumer's stalls sit on, with the sequentially consistent accesses (C4) around them; FS3 is
dropped, since parking (C5) is at most 194 of a million operations and does not follow the time. Not shown, so not
done: S4's counters, S6's join lock. S3 (the allocation, 13% of `main`'s samples under `--heap-limit`) stays with
task 4.6's condition, to be measured without the counted heap.

## After the allocator and the fan-in fixes: binary-trees, the moves A/B, start-up and fan-in (quiet window, 2026-11-29)

`small-object-allocator` 4.1 and `fan-in-and-start-up` 5.2. `bench/compare/quiet-window-0-12-0.sh`, all four steps,
in one window (2026-11-29 11:56–14:13 UTC, load 1.47 at its start, 2.78 at its end, every program begun after the
script's settle). Apple M1 Pro, 10 processors, 32 GiB, macOS 27.2.1. The `nazm` was the macOS self-build's stage 3 of
`b9045b19` (`fan-in-fixes`, whose tree is main's `77b71fe1`: runtime ABI 58, the one-block box, the size-class
allocator, the move pass, `nazm build --no-moves`, FS4, FS1, FS2 and one signal per sleep); every Nazm program built
`--opt-level 2 --heap-limit 2G` and run through `cargo xtask host-run` (clock read at the child's exit). The other
languages as `compare.py` and `concurrency_all.sh` always ran them. Median (min–max) in ms unless stated.

**binary-trees, depth 18** (`compare.py --only bintrees --runs 10 --langs Nazm,C,Rust,Go --host-run`):

| | run, median (min–max) | peak RSS |
| --- | ---: | ---: |
| Nazm, main `77b71fe1` | **2,289.0** (2,283.8–2,290.1) | **50.1 MiB** |
| C, clang -O2 | 1,152.2 (1,151.2–1,154.1) | 17.8 MiB |
| Rust, -C opt-level=3 | 1,317.6 (1,312.9–1,321.2) | 18.0 MiB |
| Rust, overflow checks on | 1,344.5 (1,343.4–1,350.7) | 18.0 MiB |
| Go | 871.5 (866.9–878.9) | 40.1 MiB |

Against C: 2.0× the time and 2.8× the memory. The 0.11.0 release on the same harness is not in the table: its one
run (the same day, 3,701 ms and 98 MiB warm) began at load 3.9, and the retake waited two hours on macOS's own indexing
without the load falling below 1.5; it is retaken in the next window. The 2026-10-19 figures (1,971.7 ms, 98.3 MiB) were taken with the Rust
seed's build and hyperfine, not this harness, and are not compared with these.

**The move pass, A/B** (step 1a: one toolchain, `bintrees.nz` built with and without `--no-moves`, run interleaved
A B A B, one warm-up each, 10 runs each):

| | median (min–max) | peak |
| --- | ---: | ---: |
| moves (the default) | 2,290.2 (2,286.8–2,295.2) | 50.1 MiB |
| `--no-moves` | 2,341.5 (2,338.3–2,347.9) | 50.0 MiB |

The pass is worth 2.2% here, with ranges that do not overlap; the memory is the allocator's, not the pass's. So
nearly all of binary-trees' gain over 0.11.0 is the one-block box and the size classes.

**Start-up and fan-in, before and after the fixes** (step 2's profile, `NAZM_SCHED_TRACE=1`, one warm-up and five
runs a cell; *before* is the window of 08:41 UTC the same day on main `19796022`, recorded in the section above):

| | before | after |
| --- | ---: | ---: |
| spawn 1,000,000, 1 worker | 260.4 | 267.1 |
| spawn, 2 workers | 334.2 | 208.2 |
| spawn, 4 workers | 792.7 | 420.7 (304.6–445.3) |
| spawn, 10 workers | 1,631.8 | **471.7** (461.8–491.1) |
| fanin 1,000,000 values, 1 producer, 1 worker | 75.0 | 26.3 |
| fanin, 8 producers, 1 worker | 75.0 | 33.0 |
| fanin, 8 producers, 2 workers | 81.9 | 32.6 |
| fanin, 8 producers, 4 workers | 179.1 | 87.9 (67.0–105.3) |
| fanin, 8 producers, 10 workers | 350.3 | 195.2 (149.4–273.6) |
| fanin, 16 producers, 10 workers | 366.5 | 151.3 (121.7–176.2) |

Start-up no longer slows by a factor of six from one worker to ten (3.5× faster at 10); fan-in is 2–3× faster in every
cell, and the 1-worker cells (where FS2 raised sender parks from about 800 to about 6,300) are faster too, so those
parks cost nothing measurable. Fan-in at 4 and more workers with 4 or more producers is still bimodal and slower
than at 1–2 workers: the steals at 10 workers (about 310,000 a million spawns) and the deferred spinner cap (4.2)
are what is left.

**The concurrency round** (step 3, untraced; hyperfine-style medians ± σ from the script; *before* as above):

| | Nazm before | Nazm after | Go | Rust | Node | Java | C# |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| spawn 1,000,000 | 1,530.8 | **453.7** | 261.7 | 15,743.9 | 170.0 | 592.4 | 481.4 |
| pingpong 100,000 | 67.0 | 74.6 (min 42.6) | 31.3 | 307.3 | 90.5 | 447.7 | 305.5 |
| fanin 8 | 353.8 | **137.0** (min 32.6) | 68.0 | 145.7 | 340.8 | 160.9 | 960.1 |
| idle, bytes a blocked task | 1,214 | 1,214 | 2,744 | | | | |
| primes 10 | 30.6 | 32.2 | 25.8 | 29.7 | | 72.9 | 67.5 |

Nazm's spawn moves from fifth of nine to third, behind Node and Go and ahead of C#, Java, Python, C, C++ and
Rust (the OS-thread languages join in batches of 1,000); fan-in from sixth to second, behind Go and ahead of Rust
(its median; its minimum, 32.6 ms, is below Go's, and its spread, σ 45 ms, is the bimodality above). Ping-pong is
unchanged within its spread, as no fix touched it. Not claimed: any lead in spawn or fan-in; the 1,000,000-connection
run (item 1's second half) is still to come, on Linux in Docker.

## 2026-12-05: SV8's deadlock check, the A/B (`supervision` 6.3)

A = `main` 33baca09, B = `supervise-slice8` b6f87be2 (PR #94, runtime ABI 63), each built by its own seed's stage 0
(`--opt-level 2 --heap-limit 2G`), run through `cargo xtask host-run` on the holder's Mac in a quiet window (load
under 3), interleaved A B A B after one warm-up. Medians of wall time in seconds (min–max); round 1 took 10 runs
each, round 2 re-ran the short pool cells with 30 (fanin) or a longer input (pingpong 1,000,000), and `spawn` under
`threads` at 10,000 (at 1,000,000 a thread per task passes the 900 s deadline).

| scheduler | program | A | B | B/A |
| --- | --- | ---: | ---: | ---: |
| pool | spawn 1,000,000 | 0.461 (0.450–0.481) | 0.465 (0.455–0.482) | 1.008 |
| threads | pingpong 100,000 | 0.443 (0.427–0.451) | 0.421 (0.411–0.430) | 0.952 |
| threads | fanin 8 | 0.253 (0.233–0.262) | 0.246 (0.230–0.260) | 0.973 |
| threads | spawn 10,000 | 0.631 (0.623–0.642) | 0.650 (0.642–0.656) | **1.031** |
| pool | pingpong 1,000,000 | 0.956 (0.402–1.118) | 0.682 (0.411–1.112) | 0.713 |
| pool | fanin 8 (30 runs) | 0.114 (0.031–0.256) | 0.099 (0.031–0.197) | 0.868 |
| pool | fanin 1 (30 runs) | 0.047 (0.031–0.076) | 0.048 (0.035–0.063) | 1.030 |
| pool | fanin 16 (30 runs) | 0.068 (0.031–0.150) | 0.074 (0.030–0.152) | 1.083 |

**Verdict: not shipped.** `spawn` under `threads` is 3.1% slower with the check, and the two sides' ranges barely
touch, so it is not noise. The pool's ping-pong and fan-in cells are bimodal (the known bimodality above: minima
equal, medians set by which mode a run lands in) and decide nothing either way; pool `spawn`, the one steady pool
cell, is within 1%. By the protocol the design stays and the check does not ship in this form; a cheaper check on
the thread model's spawn path, then a new A/B, is what would let it ship. Records: `~/nazm-sv8ab` on the holder's Mac.

## 2026-12-10: SV8's deadlock check, round 3 (`supervision` 6.3)

B = `supervise-slice8` ed42d7ee (round 2's B plus a thread's end and join touching no deadlock registry), A and the
method as round 2: each side built by its own seed's stage 0, every run through `cargo xtask host-run`, interleaved
A B A B after one warm-up, in the holder's quiet window of 2026-12-10 (load 2.4 at the start; the multi-worker cells
lift it to about 6 while they run). Round 3a (08:49) ran while macOS's `knowledgeconstructiond` held one core at
about 90% and is not used; round 3b (09:16, after that process was put at background priority) is the table.
Medians of wall time in seconds (min–max):

| scheduler | program | A | B | B/A | runs |
| --- | --- | ---: | ---: | ---: | ---: |
| threads | spawn 10,000 | 0.614 (0.606–0.620) | 0.614 (0.603–0.624) | 0.999 | 10 |
| threads | pingpong 100,000 | 0.402 (0.390–0.450) | 0.385 (0.379–0.438) | 0.958 | 10 |
| threads | fanin 8 | 0.243 (0.235–0.248) | 0.236 (0.229–0.243) | 0.972 | 10 |
| pool | spawn 1,000,000 | 0.481 (0.454–0.493) | 0.462 (0.442–0.520) | 0.962 | 10 |
| pool | pingpong 1,000,000 | 0.860 (0.396–0.945) | 0.840 (0.400–0.911) | 0.977 | 10 |
| pool | fanin 8 | 0.180 (0.065–0.258) | 0.130 (0.030–0.243) | 0.719 | 30 |
| pool | fanin 16 | 0.133 (0.029–0.183) | 0.119 (0.074–0.319) | 0.894 | 30 |
| pool | fanin 1 | 0.027 (0.026–0.033) | 0.030 (0.029–0.033) | **1.086** | 30 |

**Verdict: not shipped.** The thread model's cost is gone (`spawn` under `threads` 0.999, was 1.031), and every
`threads` cell and pool `spawn` is within 1%. Pool `fanin` with one producer is over in both rounds (3a 1.123, 3b
1.086), and it is not the pool's bimodality: that cell is steady, B's minimum (0.029) is above A's median (0.027),
about 3 ms on a 27 ms program. The pool's other fan-in and ping-pong cells are bimodal as before and decide nothing.
By the protocol the check does not ship in this form; what is left is the pool's check at the last sleeper on the
single-producer path (one sender, one receiver: the check runs on every park of the receiver). Records:
`~/nazm-sv8ab/runs.tsv`, `~/nazm-quiet/sv8-round3{a,b}.log` on the holder's Mac.

## 2026-12-10: binary-trees on main, with 0.11.0 on the same harness (`small-object-allocator` 4.1)

The holder's Mac (Apple M1 Pro, 10 processors, 32 GiB, macOS 27.2.1) in a quiet window, `knowledgeconstructiond` held
at background priority and VS Code closed. Main is `a18ac4e8`, measured with the macOS self-build's stage 3 of
`92d835ca` (the same tree as far as the runtime and the code generator go). It runs
`bench/compare/quiet-window-0-12-0.sh` steps 1a and 1b (03:35–03:48 UTC, load 1.94 at the start, 2.59 at the end).
0.11.0 is the published release (the Homebrew `nazm` 0.11.0), run through
`compare.py --only bintrees --runs 10 --langs Nazm,C --host-run` (04:54 UTC, load 1.97 at the start). Every Nazm
program is built `--opt-level 2 --heap-limit 2G` and run through `cargo xtask host-run`. Medians (min–max) in ms:

| depth 18 | run | peak RSS |
| --- | ---: | ---: |
| Nazm 0.11.0 | 3,611.3 (3,606.7–3,628.4) | 98.3 MiB |
| Nazm, main `a18ac4e8` | **2,293.3** (2,290.4–2,324.1) | **50.0 MiB** |
| C, clang -O2 | 1,153.2 (1,151.8–1,155.5) | 17.7 MiB |
| Rust, -C opt-level=3 | 1,318.2 (1,312.3–1,325.6) | 18.0 MiB |
| Rust, overflow checks on | 1,347.9 (1,343.0–1,352.4) | 18.0 MiB |
| Go | 869.3 (863.9–872.9) | 39.1 MiB |

Against 0.11.0: 36.5% less time, 49% less memory. Against C: 1.99× the time, 2.8× the memory (the 2026-11-29 window
gave 2,289.0 ms and 50.1 MiB; unchanged within 0.2%). The move pass, interleaved A/B from the one toolchain: 2,292.5
(2,286.1–2,297.0) with moves, 2,307.8 (2,301.9–2,312.4) with `--no-moves`, 0.7% with ranges that do not overlap (it
was 2.2% on 2026-11-29). The one-block box and the size classes apart (B and A, 4.1's last open item) are not
measured: they need builds of the commits between them.

A seed-built binary-trees (`target/release/nazm`, the Rust seed's own build, no `host-run`) took 1,875.8 ms and 98 MiB
in the same window: the seed's code generator trades memory for speed where the self-built one does not. Not
compared with the rows above.

**B and A apart** (the same evening, 19:06–19:16 local, load 2.4–2.9 before each run, every run waiting for the
one-minute load to fall below 3). `bench/compare/nazm/bintrees.nz` from main, built `--opt-level 2 --heap-limit 2G`
by the toolchain at each of five commits (each commit's `nazm`, pipeline and code generator built by the seed, then
the program built through `host-run`), all five printing the same answer and all five binaries different. One warm-up
each, then ten rounds of the five in turn, depth 18, through `cargo xtask host-run`. Medians (min–max) in ms:

| depth 18 | run | against 0.11.0 | peak RSS |
| --- | ---: | ---: | ---: |
| 0.11.0 (`v0.11.0`) | 3,652 (3,616–3,665) | | 98.3 MiB |
| before B (`546b8ae9`, the plan) | 3,583 (3,571–3,638) | −1.9% | 98.3 MiB |
| B, the one-block box (`ca3f0b87`) | 2,346 (2,306–2,370) | −35.8% | 50.0 MiB |
| B and A, the size classes (`ab4e9481`) | 2,310 (2,304–2,313) | −36.7% | 50.0 MiB |
| main (`e1c3a29a`, B, A and M) | 2,316 (2,306–2,320) | −36.6% | 50.0 MiB |

B is the gain: the one block halves the memory and takes a third off the time. A adds 1.5% over B, with ranges
that touch; M is within the noise here (the interleaved A/B above, 0.7%, is the better measure of it). 4.1 is closed.

## 2026-12-10: the gate's `bench`, main against 0.11.0

`cargo xtask contained bench` on main `a18ac4e8` flagged one row: `channels/native-O2` 24.8 → 43.0 ms (its minimum
21.8). Run again at `v0.11.0` and at `a18ac4e8`, interleaved, twice each (09:50–10:40 local, load 2.4–3.7):
`channels/native-O2` medians 28.9 and 27.0 ms at 0.11.0, 26.5 and 21.3 at main; the flag was the cell's spread under
one CPU, not a regression. Every other row agrees within 8% except `compiler/build-O0`, 2,316.8 → 2,800.8 ms (1.21).
Split on the host (seed release builds, five runs a cell, interleaved, `--no-cache`, `--opt-level 0`):

| toolchain | builds 0.11.0's `emit.nz` | builds main's `emit.nz` |
| --- | ---: | ---: |
| 0.11.0 | 957 ms | 967 ms |
| main `a18ac4e8` | 1,081 ms | 1,101 ms |

The source's growth costs about 1%; the toolchain is 13% slower at the same input. Bisected over main's first-parent
commits since 0.11.0 (each step the seed built at the commit, five interleaved runs against 0.11.0's seed on 0.11.0's
`emit.nz`): `65904dc4` 0.989, `8b6b3020` 0.997, `752c091e` 1.001, `86d4c816` 0.998, `d1287d7c` 1.136, `41c9db19`
1.127. The first slow commit is `d1287d7c`, #113 (F8: an index failure says the index and the length), whose failing
path is built inline at every bounds-checked site. Fixed by moving it out of line (`f8-outline-index-fail`):
one shared failure helper per unit; each site keeps a compare, a branch and one call. The
compiler's `__nz_text` falls 17.7% (2,699,708 to 2,222,944 bytes).

Timing on the same host, 0.11.0's `emit.nz` at -O0, seven interleaved runs each (load 2.4 at
start, 3.8 at end):

| Seed | Median ms | Ratio | Best ms | Ratio |
| --- | ---: | ---: | ---: | ---: |
| 0.11.0 | 963 | 1.000 | 949 | 1.000 |
| main | 1,091 | 1.133 | 1,073 | 1.131 |
| main + fix | 1,010 | 1.049 | 976 | 1.028 |

The fix recovers about two thirds of the regression on the median, four fifths on the best run.
The 3–5% left is inside this host's spread under load; it is re-measured at the release gate.

## 2026-12-19: word frequency, profiled and counted (instructions, not time)

`bench/compare/nazm/words.nz` on the comparison's input (`gen_words.py`, 2,000,000 words, 5,000 distinct), built
`--opt-level 2 --heap-limit 2G` by stage-0 toolchains of `origin/main` (`347c5953`) and of each change, run five
times through `cargo xtask host-run`; every run printed `words.expected`. Instructions retired, not wall time: the
host was loaded by other work (load 15–50), so no time here is a result.

Where `main`'s time went (`sample`, the input fifteen times over): `hashmap_find` 36%, `text_split_end` 21%, C's
`memcmp` 16%, `hashmap_at_or` (with the hash) 9%, `hashmap_set` 8%, `main` 8%. Counted by programs that stop part
way (the same input): reading the lines 140M instructions, splitting 197M, FNV-1a 117M, the map's probe 266M,
`m[w] += 1`'s second call and its check 242M. And `for line in file_lines(...)` built the whole list: the Nazm
front end had not ported the seed's chunked loop (R1.5 3.5).

| change | instructions retired | peak resident |
| --- | ---: | ---: |
| `origin/main` | 963.6M | 22.0 MB |
| the front end reads `for line in file_lines` a chunk at a time, as the seed does | 943.1M (−2.1%) | 8.9 MB |
| `@std/file`'s newline scan in a function of its own (seven instructions a byte to six) | 929.7M (−1.4%) | 8.9 MB |
| `==` on `Str` calls `nz.str_eq` (runtime ABI 64), not `memcmp` | 871.2M (−6.3%) | 8.9 MB |

Together −9.6% instructions and −60% memory. `fib`, `nbody` (5,000,000 steps) and `bintrees` (depth 18) are
unchanged within ±0.3% (503M, 2,291M, 34,029M). Rust's `words.rs` (`rustc -C opt-level=3`) retires 648.6M on the same
input. Tried and dropped: a byte loop for `Str`'s `same` (993M, slower than `memcmp`), `text_split_end`'s one-byte
path split from the rest (−0.4%: the linker's ThinLTO still does not inline it), and higher ThinLTO import and
inline limits (no change).

What is left, by estimate: the FNV-1a byte loop is a chain of multiplies, about 4 cycles a byte, and its two
finalisers (59 instructions a word) — a word-at-a-time hash would change `hash_bytes`, which `spec.md` fixes, and
every map's order; `m[k] += n` probes once in `hashmap_at_or` and checks the key again in `hashmap_set` (about 100
instructions a word), which a single update call needs both front ends to lower; a vector's key read for a
comparison is retained and released (about 18 instructions a word); and the byte scans of `split` and `file_lines`
(5–6 instructions a byte, a mispredicted exit a word) want a `memchr`-like built-in.

## 2026-12-19: nzcg keeps floats in floating-point registers (instructions, not time)

Released 0.12.0's `--backend nazm` ran n-body 24x behind the LLVM `-O2` build. The generated `advance` showed
why: every float lived in a general register or a frame slot and went `fmov d16, x19; fmov d17, x20; fsub;
fmov x21, d16` through scratch registers, all floats competed with integers for x19–x28, and each `b[i].x` copied
the whole 56-byte element into a slot of its own before loading one field. The changes, in `toolchain/codegen/`
only (the seed is frozen):

- `allocate` (`common.nz`) has a second pool: d8–d15 (saved in pairs, compact unwind bits 8–11, `.eh_frame`
  DWARF 72–79) and d18–d31 on aarch64, xmm8–xmm12 on x86-64 System V (none on Windows); a float that finds no
  floating-point register takes a free general one. A name crosses a call only where it is live across it (live
  out of the call's block, or named in it at or after the call), not wherever its interval spans a cold failure
  call. A `get`/`set` whose other side dies at the copy shares its register; a `get`'s value read only in its
  block, before any `set` of the variable, is the variable's register.
- The selectors compute floats in place (`use_fp`/`def_fp`; `use_x` on x86-64), load and store them directly,
  move a float parameter from its argument register, and write `fmov d, #imm` for the constants it encodes.
- `forward.nz`, before selection: a field read through a one-use element copy reads the source (unless
  anything may write memory between the copy and the read); a variable
  write nothing reads is dropped (the entry zeroes that kept every variable live from the entry on); a constant
  or address read only on a failure path is defined there.
- A single-use integer constant read as `imm12` by `add`/`sub`/`ptradd`/checked add or subtract/`cmp` is never
  materialised (aarch64), and a comparison fuses with its branch past trailing constants.

Counted with `cargo xtask host-run` (`--heap-limit 2G`, `nazm build --backend nazm` with `NAZM_NZCG` set; LLVM
builds from the same checkout); every output byte-identical to the LLVM build's:

| program (aarch64) | nzcg before | nzcg after | LLVM `-O0` | LLVM `-O2` |
| --- | ---: | ---: | ---: | ---: |
| n-body, 200,000 steps | 2,001.6M | 664.7M (−66.8%) | 2,533.5M | 102.3M |
| fib(35) | 1,460.4M | 1,147.8M (−21.4%) | 1,385.3M | 504.7M |
| words (`window-2` input) | 4,869.7M | 3,892.7M (−20.1%) | 4,234.3M | 933.4M |
| binary-trees, depth 14 | 4,667.2M | 4,581.4M (−1.8%) | 4,206.3M | 2,568.8M |

n-body step by step: floating-point pool and the exact call test 1,748M; copy forwarding 1,078M; dead variable
writes 1,049M; `get`/`set` coalescing 848M; fusion past constants 801M; `get` aliasing 783M; `imm12` constants
716M; cold constants 665M. What is left in its inner loop is integer: each `b[i].f` re-reads `i`, checks it
against 5, and recomputes `sp + 56·i` (about nine instructions a field where LLVM keeps two), and `advance`
copies the 280-byte array in and out by value.

The cost: nzcg on `toolchain/pipeline/main.nz`'s LIR (666,907 lines) retires 21.79G instructions before and
26.94G after (+23.6%, nzcg built at the default level; +19.7% built `--opt-level 2`, 7.14G to 8.55G), peak
resident 195 MB to 201 MB; the objects written are 2.4% smaller (7,600,512 bytes to 7,421,040). Every new pass is linear (counting sorts, one
merge for the call test, an `ALIAS_SPAN` of 64 instructions).

## 2026-12-19: n-body at -O2, diagnosed and counted: unroll hints on small counted loops (instructions, not time)

`bench/compare/nazm/nbody.nz` at 5,000,000 steps, built `--opt-level 2 --heap-limit 2G` by this tree's toolchain
(the seed-built `nazm` of `ca3628b7` with its pipeline, then with this change's), run three times each through
`cargo xtask host-run`. Instructions retired, not wall time: a gate run had the host (load 13–50). Every run
printed the same bytes (`-0.169075164`, `-0.169083134`).

**The diagnosis.** The language study (`language-study.md` 5.1, row 3) put n-body's gap (Nazm 228 ms, Rust 154,
Zig 160) on overflow and bounds checks in the inner loop. They are in the text the pipeline writes: per turn of
`for j in i + 1..5`, the counter's `llvm.sadd.with.overflow`, an `icmp uge` index check on each of the 24
`b[i]`/`b[j]` reads and writes, and a copy of the 56-byte record before each field read; no stack check (the
loop calls nothing). After `-O2` and the ThinLTO link none of them is left: LLVM's induction-variable analysis
proves both counters inside `0..5` (`add nuw nsw`), folds every index check, and SROA removes the copies. So
range analysis to hoist them, or a versioned unchecked copy, has nothing to remove. (`bounds.nz` is a
different thing — the loop-bound report of `nazm explain-cost`, not check elimination — and `vectorize.nz`
knows one idiom, the `Ints` sum, which n-body does not have.)

What the optimised code does have is shape. The outer loop (five turns) is unrolled; each inner loop (four,
three, two, one turns) stays rolled, because LLVM's `-O2` full-unroll threshold is below its size. Rolled, the
array of bodies is indexed by a variable and stays in memory, so every pair loads and stores it. Counted the same
way: clang -O2 C 2,111M, clang -O3 C 1,571M, `rustc -C opt-level=3` 1,195M, Nazm 2,291M. The same Nazm text
with `-unroll-threshold=600` at the link retires 1,431M, and with `llvm.loop.unroll.full` placed by hand on
`advance`'s and `energy`'s loops 1,256M.

**The change.** `toolchain/pipeline/unroll.nz` marks a loop `llvm.loop.unroll.full` when the compiler knows it
is counted and small, read off the function's LIR: a back edge of a depth-first walk, a header ending in a
`cmp lt|le` of a counter variable with a constant limit (or a variable written only constants), the counter's
least value from its writes (constants, copies, additions of a non-negative constant — an overflow fails, so a
stored sum is never smaller), at most 16 turns, and at most 16,384 hot LIR instructions once unrolled (inner
hinted loops counted as unrolled). A hint changes no meaning: every check stays in the text, and LLVM unrolls the
loop with them. The comparisons with the frozen seed are taken without the hints (`pipeline --no-unroll-hints`,
`nazm build --no-unroll-hints`, hidden); `toolchain/commands/tests/unroll.sh` holds the marks, that nothing but
the marks changes, and that the programs, two of which fail inside an unrolled loop, print, fail and exit the
same with and without them.

| program (argument) | before | after | change |
| --- | ---: | ---: | ---: |
| `nbody` (5,000,000) | 2,291.8M | 1,256.2M | −45.2% |
| `fib` | 503.5M | 503.5M | 0 (no loop marked; the same text) |
| `words` (`gen_words.py`) | 871.9M | 871.9M | 0 (one loop marked, `hash_u64`, which `words` does not run) |
| `bintrees` (18) | 34,043M | 34,041M | 0 (no loop marked; the same text) |

Medians of three runs, interleaved; `fib` and `bintrees` built to the same LLVM text on both sides, so their spread
(±0.1%, one `bintrees` run +1.1%) is the counter's. n-body's step is now about 250 instructions, fully unrolled and vectorised in pairs
(`fsqrt.2d`), with no check and no copy of the state left in the loop; Rust's is about 239 — the 5% left is
register spills. n-body's executable grows 48 bytes. The pipeline pays for the analysis: 1.4% more instructions
building the pipeline itself (137.9G to 139.8G), 2.6% for n-body's units.

Held: disabling the pass (no loop marked) fails `unroll.sh`'s `marks` for `pairs`, `index` and `overflow`;
dropping the 16-turn limit marks `unmarked.nz`'s 100-turn loop and fails `marks unmarked`.

## 2026-12-20: nzcg's own cost recovered below its cost before the float registers (instructions, not time)

The float-register and forwarding passes (2026-12-19, above) raised nzcg's own instructions on
`toolchain/pipeline/main.nz`'s LIR from 21.79G to 26.94G, and the decision of that day made recovering the cost a
condition for nzcg becoming the 0.13 default: back within 5% of 21.79G, with the code it writes unchanged. The
same input as then: `nazm lir --ops` of `toolchain/pipeline/main.nz` as of `9b9b6100^` (666,907 lines, 103 units,
2,076 functions, 558,051 instructions, 17,542 data lines), nzcg built by this checkout's seed with
`--heap-limit 2G`, run through `cargo xtask host-run`, the least of three runs:

| nzcg built | before (`5cbe4600`) | after | change |
| --- | ---: | ---: | ---: |
| default level | 26.94G | 20.54G | −23.8% (−5.7% against 21.79G) |
| `--opt-level 2` | 8.35G | 6.18G | −26.0% |

Peak resident memory is unchanged (196 to 198 MB in both). Every object written is the same bytes as before: the
103 objects of that input; the 13 programs of `bench/compare/nazm/` and the 22 of `toolchain/codegen/tests/programs/`
for all five targets, with and without `--one-thread` (330 runs); so n-body (664.7M), fib (1,147.8M), words
(3,892.7M) and binary-trees (4,581.4M) are the same executables. The differential suite: 132 agree, 0 differ.

**Where the instructions went.** Measured by running one part twice and counting the difference (each part is a
pure function of its input, so the objects stay the same): reading the LIR text 8.25G, the register allocator
4.46G (of it `get` aliasing 0.70G), dropping dead variable writes 1.28G, copy forwarding 1.03G, moving cold
constants 0.61G, class inference 0.39G, `imm12` constants 0.36G, use counts 0.22G. The constant factors behind
them: a function's every local is a frame slot zeroed on entry and released on exit (the reader's `parse_inst`,
one local per form, zeroed some 13 KB a line); reading an element of a `Vec` of records copies the whole
120-byte record and retains what it holds, and so does `f.insts[i].op`; `text_find` cuts out and compares a
slice at every byte, through data lines of hundreds of kilobytes; every number parsed made a vector of four limbs.

**The changes**, all in `toolchain/codegen/`, step by step (default level):

| step | instructions |
| --- | ---: |
| `5cbe4600` | 26.94G |
| the remainder guard's eight instructions read only once its first and last match; the fusion candidate found once per block, not tested at every instruction | 26.59G |
| numbers of up to 18 digits without limbs, `vN` read in place; a line searched for `call` and `= ` only when a token begins with `call`; the unit and function being read kept, not copied out of their vectors at every line; header tests only for lines that do not begin with a space | 22.56G |
| `parse_inst` split into parts that each build one instruction in place | 21.56G |
| the allocator's scan skips the expiry walk while no holder can have ended, and stops looking at the first free register | 21.28G |
| `+` and `@` found by a byte loop | 21.18G |
| the three forwarding passes read the instructions' fields out once, into one vector per field | 21.13G |
| the reader's text searches compare only where the first byte matches | 20.54G |

What is left, by the same measure: the reader is still the largest part (the lines are split, trimmed and cut
into tokens as strings), then the allocator; both would gain most from the instructions held as one vector per
field throughout, which would change every pass's signature.

## 2026-12-20: an index failure's site adds one datum, not two (IR bytes and globals, not time)

Every index failure's site gave its unit two data: the text before the index, and its own suffix
`) at FILE:LINE:COLUMN` and a newline. The suffix duplicates the end of the site's out-of-memory message
(`nazm: error[N0406]: out of memory at FILE:LINE:COLUMN` and a newline), which the site passes anyway, so the
unit's `nz.h.fail.index` now writes `)` and copies that message from its 33rd byte on: one datum per site fewer,
and two arguments fewer per call. The text printed is the same bytes (checked, both backends against the seed, for
a sequence, an array and a `Str` index, at two positions). The helper is generated in each unit, not imported from
the runtime: the runtime's ABI is unchanged. Under `--seed-boxes`, and in the modes that print LIR (`nazm lir`,
`--ops`), the seed's layout stays, so every comparison with the frozen seed still agrees (`tests/expected.txt`,
`inspect.sh`'s `lir`).

`compiler/diagnose.nz` built natively with `--emit-ir --no-cache` (23 units, 4,483 index-failure sites):

| | before | after | change |
| --- | ---: | ---: | ---: |
| `.ll` bytes | 44,103,704 | 43,570,837 | −1.2% |
| `@nz.l.s` (string) globals | 16,684 | 12,212 | −4,472 (−26.8%) |
| all `@nz.l` globals | 60,775 | 56,303 | −7.4% |
| object bytes | 14,813,584 | 14,437,408 | −2.5% |
| `clang -O0 -c` instructions over the 21 program units (least of 6) | 1.475G | 1.474G | −0.1% |

LLVM's `-O0` cost hardly moves (the six runs of each spread over 6%, so −0.1% is noise): a constant string is
cheap to compile. The IR and the objects shrink.

## 2026-12-21: word frequency, round 2 (instructions, not time)

`bench/compare/nazm/words.nz` on the comparison's input (`gen_words.py`), built `--opt-level 2 --heap-limit 2G`
by stage-0 toolchains of `origin/main` (`2d4123d8`) and of each change, run three times through `cargo xtask
host-run`; every run printed `words.expected`. Instructions retired (the median of three), not time: the host
was shared with contained work. Rust's `words.rs` (`rustc -C opt-level=3`) retires 648.8M on the same input.

Where `main`'s instructions went, by programs that stop part way (same input, one run each): reading the lines
117.0M; splitting them into words 196.5M more (98 a word); hashing each word 118.6M (59 a word); one look-up
(`hashmap_has`) 246.6M (123 a word); and `m[w] += 1`'s write, `hashmap_set` with the entry just found,
186.4M (93 a word). Every byte was scanned twice, for the line's end and for the word's, at six or seven
instructions a byte.

| change | instructions retired | / Rust |
| --- | ---: | ---: |
| `origin/main` | 865.2M | 1.33 |
| a map's slot holds the top 15 bits of its entry's hash: the probe reads no `hashes` | 863.4M (−0.2%) | 1.33 |
| the byte scan: `while i < m && str_byte(s, i) != b { i = i + 1 }` is one `nz.str_scan`, eight bytes a step (runtime ABI 66) | 776.5M (−10.1%) | 1.20 |

The slot's hash bits save a dependent load of `hashes` on every probe, which instructions barely show; whether
it shows in time is for the quiet window. Tried and dropped: the map's first slot tried in a small
`hashmap_find` with the probe and the insertion in functions of their own (`hashmap_probe`, `hashmap_put`,
`slot_holds`), 897M (+3.7%): ThinLTO inlined none of them, so a look-up made three calls where it had made
one. `nz.str_scan` is inlined where it is called (`text_split_end`, `line_break`).

Timed on 2026-12-28 in a quiet window (load 2.1 to 2.4, nothing building; 30 runs of each, interleaved in
rotating order; `base` is `main` with the `nzcg-o0-default` branch, which leaves `-O2` alone):

| program | median | least | quartiles |
| --- | ---: | ---: | ---: |
| base | 101.7 ms | 100.6 ms | 101.3–103.1 ms |
| both changes | 95.2 ms | 94.2 ms | 94.8–96.0 ms |
| Rust `-O3` | 66.7 ms | 66.1 ms | 66.3–67.3 ms |

6.4% less time, and 1.43 times Rust's (1.52 before). The milestone's target, 1.3 times Rust's time, is **not
met**: the instruction ratio, 1.20, does not show it.

What is left, by estimate: the two key comparisons a word, each a retain and release of the stored key's
buffer around it (about 20 instructions a word, a borrowed element read in the pipeline would remove them);
`m[k] += n` probing in `hashmap_at_or` and checking the key again in `hashmap_set` (a single update needs both
front ends, and the seed is frozen); FNV-1a and its two finalisers, which `spec.md` fixes.

## 2026-12-21: `nzcg` against LLVM at `-O0` (time)

`82f8ec1b`, `nazm build --opt-level 0 --heap-limit 2G` with the shipped runtime units, so only the program's own
unit compiles; interleaved rounds, spreads under 1%. The host was not fully quiet (load 5.5 to 7, from the
system's indexer and an editor). Seconds:

| program | cold `nzcg` | cold LLVM | LLVM / `nzcg` | warm `nzcg` | warm LLVM | LLVM / `nzcg` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| hello | 0.591 | 0.451 | 0.76 | 0.354 | 0.307 | 0.87 |
| fib | 0.597 | 0.459 | 0.77 | 0.358 | 0.314 | 0.88 |
| words | 1.666 | 1.908 | 1.15 | 1.315 | 1.431 | 1.09 |
| `toolchain/pipeline/main.nz` | 27.685 | 34.149 | 1.23 | 23.994 | 27.344 | 1.14 |

The change's target, a cold build at least twice as fast as LLVM's, is **not met**. `nzcg` is faster from the size
of `words` up and slower on small programs by a fixed cost, so it is the default only for programs whose Core IR
is at least 256 KiB (`94713594`), which was not timed again.

## 2026-12-21: range analysis removes checks proved never to fail (instructions, not time)

`toolchain/pipeline/range.nz` (M6, `openspec/changes/range-hoist/`, architecture §7.123) removes each overflow or
bounds check it proves cannot fail, on LIR, for both backends, when optimising. The programs of
`bench/compare/nazm/` built `--heap-limit 2G` by this tree's seed-built `nazm` and pipeline, with the pipeline
of `origin/main` (before) and this change's (after), run three times each through `cargo xtask host-run`;
medians of instructions retired, the two sides counted in the same session. Every run of a program printed the
same bytes on both sides and both backends. fannkuch and spectral-norm are not in the corpus, so not measured.

What the pass removes, per unit (`pipeline range`): n-body 75 of 173 checks (33 overflow-checked operations made
plain; 6 of its 22 loops left with no check, among them every loop of `energy` and `advance`); words 103 of 520.

| program (argument) | backend | before | after | change |
| --- | --- | ---: | ---: | ---: |
| `nbody` (5,000,000) | LLVM `-O2` | 1,259.9M | 1,261.1M | 0 (the same executable, byte for byte) |
| `words` (`gen_words.py`) | LLVM `-O2` | 869.7M | 868.9M | −0.1% |
| `bintrees` (18) | LLVM `-O2` | 34,097M | 34,098M | 0 |
| `fib` | LLVM `-O2` | 504.5M | 504.7M | 0 (the same executable, byte for byte) |
| `nbody` (5,000,000) | nzcg `--opt-level 2` | 15,617.9M | 14,131.0M | −9.5% |
| `words` (`gen_words.py`) | nzcg `--opt-level 2` | 3,625.2M | 3,333.8M | −8.0% |
| `bintrees` (18) | nzcg `--opt-level 2` | 57,975M | 57,981M | 0 |
| `fib` | nzcg `--opt-level 2` | 1,149.1M | 1,133.5M | −1.4% |

At `-O2` LLVM had already removed every check of n-body's loops (2026-12-19, above), so the ratio to Rust
(`rustc -C opt-level=3`, 1,195M) stays 1.05. nzcg has no range analysis of its own and gains where the checks were
in hot loops: n-body's ratio to Rust goes from 13.1 to 11.8. binary-trees' cost is allocation, not checks.
`-O0` is unchanged (the analysis is off there, so the text is the seed's).

What the pass costs a build, 2026-12-28 (merged with `main` after M2 and M5; three interleaved runs each, medians,
spreads under 1%, host lightly loaded):

| build at `-O2` | without | with |
| --- | ---: | ---: |
| `fib`, LLVM | 1.375 s | 1.381 s |
| `words`, LLVM | 3.157 s | 3.227 s (+2.2%) |
| `fib`, nzcg | 1.997 s | 1.986 s |
| `words`, nzcg | 2.921 s | 3.011 s (+3.1%) |
| the pipeline stage alone on its own source, LLVM text | 15.2 s, 151.6G instructions | 20.7 s, 216.9G (+43%) |

With no gain on the LLVM backend, it is off there unless `--range-hoist` asks for it, and on for nzcg.

## 2026-12-21: channel hand-off placement (trace counts and instructions, not time)

`openspec/changes/handoff-placement/` (0.13 plan M3, study 5.1 item 4). The benchmarks built at -O2 by
`main`'s (`7345d622`) `nazm` and code generator, with `main`'s pipeline (A) or the branch's (B, runtime ABI
68), run through `cargo xtask host-run`, A and B interleaved, on a host loaded by other work (load 11–15).
A run's mode is read from its `NAZM_SCHED_TRACE` line: the workers that ran at least 5% of its task parks
(`1w`, `2w`, …), and `z` when its workers slept 200 times or more. Instructions are the run's retired
instructions, all threads, from runs without the trace. Nothing was timed.

| program | A: runs on one worker | B: runs on one worker | A instructions, median (least–most) | B instructions, median (least–most) |
| --- | ---: | ---: | ---: | ---: |
| `channels` | 24 / 60 | 59 / 60 | 247.9M (83.9–462.9M) | 85.6M (85.2–87.1M) |
| `pingpong 100000` | 27 / 60 | 60 / 60 | 689.2M (394.7–874.6M) | 399.3M (398.6–400.6M) |
| `fanin 1` | 30 / 30 | 30 / 30 | 299.8M (296.3–303.9M) | 309.3M (306.0–315.0M) |
| `fanin 8` | 6 / 60 | 49 / 60 (7 more on two) | 611.9M (298.0–918.9M) | 310.7M (306.2–1,208.9M) |
| `fanin 16` | 22 / 60 | 54 / 60 | 542.7M (307.1–880.9M) | 309.7M (305.2–356.7M) |
| `spawn 1000000` | – | – | 3,441.0M (2,923.6–3,640.0M) | 2,701.4M (2,407.4–2,876.7M) |
| `primes 10` | – | – | 1,939.8M (1,937.3–1,940.9M) | 1,942.1M (1,940.7–1,942.8M) |

Instructions: 20 runs each (10 for `spawn` and `primes`); modes: 60 runs (30 for `fanin 1`).

- **The modes.** On A, a `2w` run of `channels` or `pingpong` has `spin_found` equal to its parks (33,180 of
  33,329): each hand-off crosses cores. B's one split `channels` run of 60 is the same shape (a worker's
  thread descheduled for more than 20 µs on the loaded host is the likely way; `stolen` 1). `fanin 8` and
  `16` on A spread over 2–10 workers, `stolen` 7–22, the producers' claims failing up to 1.3 million times
  (`cas_failed`); on B the producers stay where `feed` spawned them (`stolen` 0 in 49 and 54 runs).
- **`spawn`**: B sends the million spawns 64 at a time to a worker and wakes 737 sleeping workers against
  A's 1,237 (380 of them as helpers); 21% fewer instructions.
- **`primes`** (tasks that compute): B's `stolen` is 15 against A's 1 — `main`'s tasks start on one
  worker and helpers spread them; +0.1% instructions.
- **`fanin 1`** is +3.2% (+9.5M). At `NAZM_WORKERS=1` (no thief, no spinner but the one worker's) it is
  +1.9% (294.0M against 299.6M, 10 runs each), at 2 workers +2.2%. `nz.chq_enq`'s prologue is unchanged
  (the call is off its fast path), so the cost is the per-operation check of the position and, at more
  workers, the idle workers' spin; not traced further. The timed A/B decides whether it shows.

Round by round (`design.md` §6): a switch-count rule kept the pairs together (60/60) but spread `fanin`;
watching the activity count from any moment let a spinner rob a worker that was still waking (32/60); the
spawn mark and `main`'s help closed the gaps left. `toolchain/commands/tests/sched-placement.sh` holds the
modes in 20 runs a check; each of the five mutants (`xtask/mutations/mutations.toml`, `handoff-*`) fails
it, applied by hand. Left for the main session: the timed A/B of these programs in a quiet window (target:
each median within 1.3x of its best run), the contained `sched` suite and the self-build, Windows.

## 2026-12-28: channel hand-off placement, timed

`openspec/changes/handoff-placement/` task 4.1. `main` (`7345d622`, A) against the branch (`90b9510a`, B), built -O2,
40 interleaved runs (`fanin 1` 200, `fanin 16` 100), whole process, macOS arm64, load 3 to 5. Target: median within
1.3x of the best run.

| program | A median (min) | B median (min) | B median/min | B/A |
| --- | ---: | ---: | ---: | ---: |
| `channels` | 38.7 (10.7) ms | 11.4 (10.7) ms | 1.06 | 0.30 |
| `pingpong 100000` | 82.8 (42.9) ms | 43.6 (43.0) ms | 1.01 | 0.53 |
| `fanin 1` | 15.4 ms | 17.1 ms | 1.14 | **1.11** |
| `fanin 8` | 127.5 (21.4) ms | 19.5 (15.7) ms | 1.24 | 0.15 |
| `fanin 16` | 100.9 ms | 17.9 ms | 1.16 | 0.18 |
| `spawn 1000000` | 464.8 (429.7) ms | 357.5 (350.5) ms | 1.02 | 0.77 |

`fanin 16` still has slow runs: 7 of 100 over 100 ms (A: 51).

`fanin 1` retires 1.7% more instructions but 18 to 24% more cycles, with one worker as with ten. Variants, 100 interleaved
runs each, median cycles (A 69 to 71M, B 80 to 87M over the four sessions): without the count in `nz.chq_enq` and
`nz.chq_deq` 68 to 71M; without it but with one `nop` at each entry 69M, with four 81M; with it and both functions
aligned to 64 bytes 79M; on the receiver only 83M; every 1,024th position 92M; before the copy and the publish 161M;
with the slot size loaded, not computed, 81M. So the path is sensitive to a few instructions of any kind, and why was
not found.

## 2026-12-29: channel hand-off placement after the Linux hang's fix, timed again

Task 4.1 again, on `f3662255` (the monitor wakes a helper). `main` with M6 (`422e5a0b`, A) against the branch (B), built
-O2, 40 interleaved runs each, whole process, macOS arm64.

| program | A median (min) | B median (min) | B median/min | B/A |
| --- | ---: | ---: | ---: | ---: |
| `channels` | 58.6 (10.8) ms | 11.5 (10.9) ms | 1.06 | 0.20 |
| `pingpong 100000` | 84.9 (42.8) ms | 44.5 (43.4) ms | 1.02 | 0.52 |
| `fanin 1` | 16.8 (14.3) ms | 19.0 (15.9) ms | 1.19 | **1.13** |
| `fanin 8` | 130.8 (14.4) ms | 19.5 (15.7) ms | 1.24 | 0.15 |
| `fanin 16` | 87.3 (14.4) ms | 20.2 (16.3) ms | 1.24 | 0.23 |
| `spawn 1000000` | 472.4 (443.1) ms | 363.8 (350.1) ms | 1.04 | 0.77 |

Every median is still within 1.3x of its best run, so the fix costs the target nothing. `fanin 1` is 13% slower than
`main` (11% on 2026-12-28, accepted then). The best runs of `fanin` are 9 to 13% slower than `main`'s best: `main` is
faster when its placement happens to be right, and is right less often.

## 2026-12-29: the shipped toolchain at -O1

`openspec/changes/optimised-toolchain/`. The release scripts passed `--release` and no level, so `nazm`, `pipeline` and
`nzcg` shipped at `-O0`. The three built from one tree (`1061e559`) by the seed at each level; `nazm build --no-cache
--heap-limit 2G` through `cargo xtask host-run`, seven interleaved runs, medians, macOS arm64, load 7 to 10 (a second set at
load 3 gave `-O2` the same gains):

| build | `-O0` toolchain | `-O1` toolchain | `-O2` toolchain |
| --- | ---: | ---: | ---: |
| `hello`, `-O0` | 0.396 s | 0.352 s (-11%) | 0.372 s (-6%) |
| `hello`, `-O2` | 0.412 s | 0.371 s (-10%) | 0.389 s (-6%) |
| `words`, `-O0` | 1.475 s | 0.835 s (-43%) | 0.811 s (-45%) |
| `words`, `-O2` | 2.360 s | 1.711 s (-28%) | 1.696 s (-28%) |
| `nazm check` of `words`, instructions | 849.7M | 397.0M | 360.5M |

The four programs are byte-identical whichever toolchain built them.

Peak resident memory of the largest process while the seed builds `nazm --release` (sampled every half second):

| level | largest process | peak |
| --- | --- | ---: |
| `-O2` (whole-program link) | `ld` | 3,121 MiB |
| `-O2`, the linker's optimiser at two threads | `ld` | 2,729 MiB |
| `-O1` | the compiler | 1,167 MiB |

`host-run` allows 2 GiB and 256 MiB of margin, so `-O1` it is.

## 2026-12-31 — checking a `match` of many arms

Each arm copied every row above it before it was compared; now a row that cannot match is passed over
first, and rows without an or-pattern are not copied at all. `nazm check` of one `match`, the front end
built at `-O1`, instructions retired and peak resident memory:

| arms | before | after |
| --- | ---: | ---: |
| 4,000 integer literals | 21,873M, 148 MB | 2,790M, 19 MB |
| 3,000 string literals | 12,287M, 89 MB | 1,604M, 18 MB |
| 3,000 variants of an enum | 42,533M, 598 MB | 10,645M, 475 MB |

The two front ends print the same for all 3,737 `.nz` files of the checkout and 1,500 generated matches
of nested, alternative and guarded patterns, 1,320 of these with `N0343` or `N0344`. Building such a
program is still quadratic: a `match` on literals is nested `if`s in Core IR, whose text grows with the
square of the depth (500 arms, 14,114M instructions; 2,000 are refused).

## 2026-12-31 — building a `match` of many arms

The front end handed Core IR to the pipeline and the interpreter indented for a person. Indentation grows
with the square of the nesting: for 500 literal arms it was 43 MB, of which 0.6 MB was not spaces. The
tools now hand each other the same text without line breaks or indentation; `nazm core-ir` still prints
it indented. `nazm build` of one `match`, instructions retired by the whole build and the largest process:

| arms | before | after |
| --- | ---: | ---: |
| 500 | 42,595M, 157 MB | 6,057M, 72 MB |
| 1,000 | 151,110M, 440 MB | 9,825M, 126 MB |
| 2,000 | refused | 20,458M, 242 MB |
| 4,000 | refused | builds, 476 MB |

A document may nest 10,000 levels, about 5,000 arms, in place of 2,048. The default back end is chosen by
the document's size; its threshold went from 256 to 112 KiB, the same factor of 2.3 as the text (the median
of 46 programs). Of the 45 programs of the code generator's, the interpreter's and the benchmarks' tests, 41
give the same executable byte for byte, 3 are refused alike, and `widths.nz`, near the threshold, is now
built by LLVM.

## 2027-01-02 — the 20-step plan's language and memory work against 0.13.2

aarch64 macOS, quiet (load average 1.7 to 3.1), `--backend llvm --opt-level 2 --heap-limit 4G`. *Before* is the published 0.13.2 toolchain;
*control* is a copy of its program. One warm-up and 10 runs a side in random order; medians, wall time and instructions retired.

| program | before | control | now | instructions | peak memory |
| --- | ---: | ---: | ---: | ---: | ---: |
| `bintrees` 18 | 2315.4 ms | -0.0% | 488.3 ms (-78.9%) | -80.9% | 49.8 → 27.1 MB |
| `rebuild` | 471.5 ms | +0.1% | 425.9 ms (-9.7%) | -10.4% | 15.2 → 10.6 MB |
| `words` | 98.7 ms | -0.0% | 98.5 ms (-0.2%) | -0.0% | 8.2 → 8.2 MB |
| `fib` | 48.5 ms | +0.0% | 48.3 ms (-0.4%) | -0.0% | 1.4 → 1.4 MB |
| `nbody` | 162.8 ms | +0.2% | 163.2 ms (+0.2%) | +0.0% | 1.3 → 1.3 MB |
| `alloc` | 300.5 ms | -0.0% | 300.0 ms (-0.2%) | -0.0% | 1.4 → 1.4 MB |
| `alloc4` | 360.2 ms | -3.4% | 350.5 ms (-2.7%) | +0.0% | 1.8 → 1.8 MB |
| `primes`, 1 worker | 176.8 ms | +0.2% | 178.0 ms (+0.7%) | -0.0% | 1.6 → 1.6 MB |
| `primes`, 8 workers | 28.1 ms | +0.3% | 28.0 ms (-0.2%) | -0.0% | 1.7 → 1.7 MB |
| `fanin` 8 | 22.9 ms | -0.1% | 21.2 ms (-7.6%) | -1.1% | 1.6 → 1.7 MB |
| a file read 20 times, in a task | 31.9 ms | -1.6% | 32.0 ms (+0.4%) | +0.0% | 14.1 → 14.2 MB |
| the same, in `main` | 31.4 ms | +1.0% | 31.4 ms (+0.0%) | +0.1% | 13.9 → 13.9 MB |

Nothing is slower by more than 1%. `primes` with one worker is 0.7% slower for the same instructions, its ranges touching.
`alloc4` and `fanin` vary more from run to run than they differ. Each slice switched off in today's toolchain:

| | `bintrees` 18 | `rebuild` |
| --- | ---: | ---: |
| all on | 488.3 ms, 6.47 G, 27.1 MB | 425.9 ms, 5.21 G, 10.6 MB |
| `--no-niche` | 729.3 ms, 7.91 G, 34.7 MB | 458.3 ms, 5.47 G, 13.3 MB |
| `--no-regions` | 2009.6 ms, 30.14 G, 49.8 MB | 426.1 ms, 5.11 G, 9.7 MB |
| `--no-borrows` | 602.7 ms, 8.32 G, 27.6 MB | 441.2 ms, 5.46 G, 10.8 MB |

Regions do nothing for `rebuild`'s time (the ranges overlap) and cost it 2% more instructions and 0.9 MB.

- **A trait object's call** takes 4.35 ns where the generic function's takes 4.15 (400,000,000 calls: 1738 and 1659 ms), for twice the
  instructions. Making one, calling it once and dropping it takes 17.4 ns (20,000,000).
- **`give`** of ten lists of 2,000,000 integers to a task each takes 61 ms, filling them included; sending the integers one by
  one through a channel takes 1142 ms. The lists are held whole: 157 MB against 1.8.

Without a heap limit, which every counted box costs more under (load average 2.3 to 3.9: a macOS service was busy, so the
instructions say more than the times):

| program | before | control | now | instructions | peak memory |
| --- | ---: | ---: | ---: | ---: | ---: |
| `bintrees` 18 | 1377.5 ms | +0.3% | 459.7 ms (-66.6%) | -63.0% | 44.2 → 27.1 MB |
| `rebuild` | 260.1 ms | +0.9% | 213.0 ms (-18.1%) | -18.2% | 10.6 → 7.5 MB |
| `words` | 101.0 ms | -0.3% | 100.8 ms (-0.2%) | +0.0% | 8.5 → 8.5 MB |
| `fib` | 49.4 ms | -0.2% | 49.3 ms (-0.3%) | -0.0% | 1.4 → 1.4 MB |
| `nbody` | 167.0 ms | -0.0% | 167.0 ms (-0.0%) | -0.0% | 1.3 → 1.3 MB |
| `alloc` | 103.9 ms | -0.2% | 103.9 ms (-0.0%) | +0.0% | 1.3 → 1.3 MB |
