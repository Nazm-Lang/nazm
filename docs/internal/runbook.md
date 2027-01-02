# Runbook — operating environment and execution safety

**This document owns every operational rule in the repository.** If a heavy workload is
about to run, this is the file to read, and it is the only one that has to be read.

**Facts measured on the development machine on 2026-09-19 and 2026-09-21, not
assumptions.** Re-measure before trusting any figure here; every one is machine-specific
and several are the kind that change without anyone noticing.

---

## Mandatory containment

*Absorbed 2026-09-21 from `NAZM_AUTONOMOUS_GOAL.md` §2.1, which was the completed Era-1
execution contract. These rules did not expire with it.*

### What must never run uncontained

Only through the verified contained runner, `cargo xtask contained <workload>`:

- any generated compiler stage built **without a heap limit** — `nzlex`, `nzparse` — and any program
  written in Nazm built without one;
- the selfhost suite;
- the self-build, `toolchain/selfbuild/selfbuild.sh` (`cargo xtask contained selfbuild`);
- the scheduler suite, `toolchain/commands/tests/sched.sh` (`cargo xtask contained sched`), whose
  programs are built without a heap limit and run many at once;
- fuzzing, the mutation catalogue, and heavy benchmarks.

**An environment variable is a declaration, not a ceiling. Never set `NAZM_CONTAINED=1` on
the host, and never use `NAZM_ALLOW_UNCONTAINED=1`.** The runner sets `NAZM_CONTAINED=1`
only *inside* an environment where a real ceiling already applies.

### What may run on the host: one bounded-heap stage — R6, 2026-10-20

*Decided by the copyright holder on 2026-10-20, on the evidence of
`openspec/changes/r6-host-qualification/` (decision 3).*

One program written in Nazm — the front end (`compiler/diagnose.nz`), the pipeline
(`toolchain/pipeline/main.nz`), the code generator (`toolchain/codegen/main.nz`), a command of
`toolchain/commands/`, or a harness tool — may run on the **macOS host** when **all** of these hold:

- it was built with a heap limit of **at most 2 GiB** (`nazm build --heap-limit`, or the
  self-build's runtime with that limit), which its runner checks before starting it: the counted
  heap is linked (`nz.heap_malloc` is in the executable) and the limit its `N0406` message names
  is not larger. A program that never allocates links no counted heap and is refused;
- it is the **only** such process, and no contained workload is running;
- it runs in the foreground under a wall-clock deadline, its output bounded and drained as the
  contained runner's is;
- its peak resident memory is recorded (`/usr/bin/time -l`), and its wall time (the monotonic clock
  from spawn to reap, in the report line as `wall S.SSSSSS s`). Since 2026-11-29 (the copyright
  holder's decision) the timing of a benchmark build made with `--heap-limit 2G` is taken from
  `host-run`, one program at a time, in a quiet window (`bench/compare/quiet-window-0-12-0.sh`); a
  build without a heap limit is timed only in the contained runner. A time from any other host
  start is not a result.

The one way to start it is `cargo xtask host-run [--deadline-secs N] -- EXECUTABLE [ARGS...]`
(`xtask/src/host_run.rs`; default deadline 900 s, at most 3600 s). It refuses, by name: `not-macos`,
`host-environment` (either containment variable set), `usage`, `no-executable`, `no-counted-heap`,
`no-heap-limit`, `ambiguous-heap-limit`, `heap-limit-too-large`, `withdrawn`,
`another-stage-running` and `contained-workload-running`. Do not run a Nazm-built program on the
host any other way.

`host-run` is the program's own as far as a script can see it. Its standard output is the program's
bytes, unchanged; its standard error is the program's, and the runner's one report line (heap
limit, peak resident memory, the exit, instructions retired where the platform counts them, wall time) goes
there only when no `--report FILE` is given, and is appended to FILE when it is. Its exit status is
the program's; the statuses that are not are 1 (refused or a usage error), 70 (the rule withdrawn),
124 (the deadline), 125 (killed by a signal) and 126 (output past `--max-output-mib`, default 4,
at most 512: the output is cut there, never compared as a prefix without saying so).

Every script under `toolchain/` that builds and runs a program written in Nazm sources
`toolchain/lib/stage.sh`: the program is built by the checkout's `nazm` with `--heap-limit` of at
most 2 GiB (`STAGE_HEAP`), and runs through `toolchain/lib/stage-run.sh`, which is a direct run under
a deadline inside the contained runner and a `host-run` (one at a time, report to a file) on the
macOS host. The scripts that run programs in parallel, built without a limit (`nazm test`), or as a
mutation campaign (`toolchain/commands/tests/run.sh`, `toolchain/harness/tests/{run.sh,mutants.sh}`)
refuse to start outside the contained runner.

The heap limit is a ceiling the program enforces on itself: every byte its code and runtime ask
for is counted first, and an allocation past the limit does not happen (`N0406`, status 2;
`docs/user/spec.md`, *A bounded heap*). It does not count a task's stack, the image, C's own
allocations or child processes — hence at most two at once (4 GiB of counted heap at worst, on a
32 GB host; the copyright holder's decision of 2026-10-22, which replaced one at a time), and the
deadline.

**Still contained only:** the selfhost suite, the Linux self-build, fuzzing, the
mutation catalogue, heavy benchmarks, any program built without a limit, and two host stages at
once. `NAZM_CONTAINED=1` and `NAZM_ALLOW_UNCONTAINED=1` stay forbidden on a host.

**Withdrawn at once**, back to contained only until investigated, if a host run's peak resident
memory exceeds its heap limit by more than 256 MiB, if an `N0406` does not stop the program, or
when the counted heap's runtime changes (`crates/nazm-runtime/src/heap.rs`, the pipeline's
`count_heap`) until `cargo xtask contained selfbuild` passes again with its heap probe. The runner
reports the first two itself, as `WITHDRAWAL CONDITION`, and writes a marker
(`~/.cache/nazm-host-run/withdrawn`) that makes every later `host-run` refuse until a person has
investigated and removed it. The third is a person's to apply: leave that marker in place.

The reason is specific to this platform: **macOS cannot cap a child's memory.** `RLIMIT_AS`
is an alias of `RLIMIT_RSS` there, and `setrlimit(2)` documents it as advisory — the system
*prefers* to reclaim from an offender rather than refusing its allocation. The ceiling must
come from outside the process.

The self-build scripts and selfhost's stage builders enforce this themselves: they
refuse to start rather than run unbounded.

**`nazm build` written in Nazm (R8 slice 4, accepted 2026-10-20).** The Nazm-built `nazm build`, itself
started through `host-run`, starts the pipeline and the code generator as stages one at a time and checks
each as `host-run` does (the counted heap linked, a limit of at most 2 GiB, the withdrawal conditions and
the marker). While a stage runs, the waiting driver (its front end's state freed first) and that one
stage are both Nazm-built processes; the copyright holder accepted this as one stage at a time. On the
default LLVM backend (slice 5) the stages are the pipeline alone — it writes each unit as LLVM text and
`clang` compiles it — and `nzcg` is only `--backend nazm`'s.

Slice 6 adds stages of the same kind, each admitted and run the same way, one at a time: the pipeline asked for
the `clang -###` probe's identity, for the object stores' lookups and fillings (`llvm-get`, `llvm-put`), for
the runtime's identity (`runtime-abi`) and, in `nazm runtime build`, for the runtime's texts
(`runtime-artifact`). `nazm runtime build` and `verify`, `--lib`, `--runtime` and the provenance files add no
other kind of process: `clang`, `strip`, `codesign`, `dsymutil` and the command `--attest-with` names.

### The macOS self-build: serial host steps — R8 slice 16 (decided 2026-10-20, applied 2026-11-05)

*Decided by the copyright holder on 2026-10-20 (`openspec/changes/r8-cut-over/`, question 2), as an
extension of the rule above.*

The self-build on macOS (`toolchain/selfbuild/host-selfbuild.sh aarch64|x86_64 OUT`) runs on the
host as a **series of single steps**: every program written in Nazm that it builds or runs is
started by one `host-run`, under the conditions of *What may run on the host*, one after another.
The script itself is a shell loop: it starts no Nazm-built program except through `host-run`, runs
nothing in parallel, and stops at the first refusal or withdrawal. A step is a `nazm build` (the
waiting driver and one checked stage at a time, as accepted for slice 4), a front end, an
interpreter, `nazm-check`, or a corpus program built with `--heap-limit`. A program that links no
counted heap is not run on the host; the contained self-build is its evidence.

x86_64 runs under Rosetta, only after aarch64 has passed and never beside it; its peaks are read as
`host-run` reads every peak, with the same 256 MiB margin.

The withdrawal conditions are unchanged. A withdrawal during the self-build stops it, leaves the
marker, and puts the macOS self-build back to *not run* until a person has investigated; the Linux
self-build stays `cargo xtask contained selfbuild`.

**Still contained only:** the Linux self-build, and everything listed above. The macOS self-build is
not a workload of the contained runner and never runs beside one.

*Evidence at the time of the amendment (2026-11-04/05):* `host-selfbuild.sh aarch64` and `host-selfbuild.sh x86_64` (under Rosetta, with every clang call naming `-target x86_64-apple-darwin`) each ran to the end with stages 1 to 3 byte-identical, the corpus, interpreter and `nazm-check` comparisons agreeing, and the 256 MiB probe stopping with N0406 (`openspec/changes/r8-cut-over/tasks.md` 16.3, 16.4). A release image is stripped, so a linked counted heap is recognised by the heap unit's whole N0406 message when the `nz.heap_malloc` symbol is gone.


*Windows x86_64 (R8 slice 17, 2026-11-05):* the nine programs are built for `x86_64-pc-windows-gnu` on the Mac,
one `host-run` at a time, and the Windows executables are run on a Windows host by a bounded runner, one at a time.
Running Nazm-built programs on Windows by that runner is **accepted** (copyright holder, 2026-11-05): the
runner is `toolchain/selfbuild/win-run.ps1`, and it is the only way a Nazm-built program is started on the Windows
host. It applies this rule's own conditions where Windows allows it, with a real ceiling from outside (a job
object: memory per process and per job, 64 processes, every descendant killed, a deadline per step); its design
is `openspec/changes/r8-cut-over/design.md`, S17.3, and the slice 17 runs under it (508 answers, no refusal,
withdrawal or anomaly) are the evidence.

*Without a PC (copyright holder, 2027-01-02):* where no Windows PC answers, the same self-build runs on GitHub's Windows:
`gh workflow run windows-selfbuild.yml --ref BRANCH -f source=COMMIT` (`.github/workflows/windows-selfbuild.yml`). Its
`bundle` artifact is the same programs and steps, which a PC runs too: unpack `bundle.tgz` at `C:\Users\nazmci\nazm-w17`,
run `win-part.ps1` there, give its `got.tgz` and the run's `compare.tgz` to `windows-compare.sh`, and hold the two
`agreements.txt` to each other with `windows-match.sh`. A release whose Windows checks ran on GitHub alone says so in its
notes, and is run on a PC when one is back; a difference found then is a defect of the release. GitHub's is Windows Server:
it does not stand for a terminal, Smart App Control or an installation on Windows 10 or 11.

### What the runner must enforce

- **Memory and swap set equal.** A cap that can be swapped past is not a cap.
- CPU and pid limits.
- **Wall-clock deadlines** — and a deadline is not a memory bound. Both are required.
- **Bounded stdout and stderr, drained concurrently**, so a flood cannot grow the parent.
- Bounded temporary and artefact storage. A memory limit does not stop a disk fill.
- Descendant cleanup and reaping. Killing a client is not killing the workload.
- **Compilation bounded too**, not only the execution of generated programs.
- **Explicit failure when containment is unavailable.** A silent skip reporting green on no
  evidence is a defect, not a pass.
- Effective limits verified by probes that allocate *and touch* memory, whose own maximum
  stays safe even if enforcement fails. Require a confirmed limit event, not a generic
  nonzero exit. `cargo xtask contained probe` is that check.

Refusal tests prove the gate works; they do not prove self-hosting works. The real selfhost
suite and the real self-build must run through the runner and produce correct results within
budget, with verified cleanup.

### Serial execution

No competing heavy workloads: one contained workload at a time, and one mutant at a time.
**When a workload exceeds a budget, investigate the cause rather than raising the limit.**
Do not change machine-wide settings and do not delete unrelated files.

*History.* Until N14.1 this section also said "one Cargo build job and one test thread where
applicable". That rule came from the 2026-09-21 incident, when an unbounded selfhost run
took the host down, and it was kept because nothing had measured what parallelism *inside*
a bounded container cost. N14.1 measured it (`performance.md`, *Development and evidence
pipeline parallelism*) and relaxed exactly one thing: the **internal** parallelism of a
workload, chosen by a named profile.

| Workload | Default profile | Why |
| --- | --- | --- |
| `contained tests` | P4T4 — 4 CPUs, 4 jobs, 4 test threads | 3.03× faster, inside every memory gate |
| `contained selfhost` | P4T4 | 3.44× faster, inside every memory gate |
| `contained mutate` | P1 — 1 CPU, 1 job, 1 thread | every parallel profile crossed the total-memory gate |
| `contained release`, `run` | P1 | not calibrated |
| `contained bench` | P1, permanently | a measurement shares the machine with nothing |

`--profile p8t8` (8 CPUs, 8 jobs, 8 test threads; R1.5 8.2, approved 2026-10-22) is opt-in for any workload but `bench`, under the same memory ceiling: a run it pushes past the ceiling is stopped like any other and the workload keeps its default.

`cargo xtask contained --profile p1 <workload>` reproduces any older result. What did not
change: containment is mandatory, the memory, swap, pid, storage and deadline ceilings are
the same numbers, workloads never overlap, mutants never run two at once, and a campaign's
journal is bound to the profile it ran under — a resume under another profile reuses
nothing.

### CI runs the host-safe subset, and is not the release gate

*R1, 2026-10-07.* GitHub's runners have no verified contained runner, so
`.github/workflows/ci.yml` runs only what may run on a host: formatting, `cargo lint`,
`cargo xtask check`, `cargo xtask workspace-tests --host-safe` (every test binary built; each run
except those whose source calls the containment guard, which it names as NOT RUN), the lifecycle
suite and the accounting selftest. The selfhost suite, the self-build, fuzzing and the mutation
catalogue are never run there and never waived: they run in `cargo xtask contained` and in the
release gate. A green CI run says nothing about them.

The lifecycle suite's interruption tests restore SIGINT's default action in the process they
interrupt (through `perl`, since `unsafe` is forbidden), because a suite started as a `&` job of
a non-interactive shell hands every child an *ignored* SIGINT — N108's one lifecycle failure.

### Autonomy limits

Do not publish, push, tag, deploy, buy services, use paid model APIs, expose credentials,
change account permissions, delete unrelated files, reset user work, or prune shared Docker
resources. Do not disable Gatekeeper, SIP or watchdogs, and do not downgrade or reinstall
the OS. A missing remote is not a blocker to local development or local checks.

### Status vocabulary

**passed**, **skipped**, **refused**, **failed** and **unexecuted** are five different
outcomes and are never reported as one another. A timeout is a failure, not a result.

---

## The incident that produced these rules — 2026-09-21

*Condensed from the Era-1 ledger. The full narrative, the panic reports and the before/after
measurements are in Git history and at `~/nazm-incident-2026-09-21/`.*

Three kernel panics (08:12:30, 08:26:49, 08:44:44), all *"watchdog timeout: no checkins
from watchdogd in ~93 seconds"*, while `xtask → cargo → selfhost` ran nine stage binaries
plus `nazmc` at once — `cargo test` uses one thread per core and this machine has ten.

**Cause, measured.** `lexer.nz`, `parser.nz` and `check.nz` (since removed) accumulated output with
`out = str_concat(out, ..)` in a loop. Each concatenation allocates a new buffer and copies
everything accumulated, and **the generated runtime never frees**, so retained bytes are
quadratic in output length. `emit.nz` (since removed) had already been migrated to `strs_push` + `str_join`;
the other three had not. Doubling the input quadrupled the peak.

**Repaired**, with byte-identical output across 24 stage/input combinations. `nzlex` on
21,490 B went from 2,889 MB to **7.1 MB**; inputs that had OOM'd at 3 GiB now peak near
11 MB.

**Still open, and not to be reported as closed:**

- `nzemit` was reported at ~17 GB in the panic yet **could not be reproduced** — it
  measures linear and modest. Unexplained.
- The panic's `residentMemoryBytes` sums to 173.9 GB on a 32 GiB machine, so it is not
  disjoint physical RAM and its exact meaning is unconfirmed.
- **Kernel-panic causation is unproven.** A watchdog panic reports starvation, not
  causation, and this was a beta kernel (macOS 27.2, build 26B5086k). The compiler workload
  is a strong suspect, not a demonstrated cause.
- Quiet uptime since is an observation, not proof of stability.

The standing lesson is the one the rules above encode: **a deadline does not bound memory.**
A wall-clock timeout was already in place when the machine went down.

---

## A second incident, recorded — Q1, 2026-10-08

**What happened.** To confirm that `compiler/bootstrap.sh` (removed in December 2026) refuses a host, an agent ran it once in
its own shell with `NAZM_CONTAINED=1` set for that command. The script refused at once — its new
check found no numeric `memory.max` — and nothing was built or run. No ceiling was bypassed. Setting
the variable on a host is nonetheless forbidden by this runbook (*What must never run uncontained*,
and `AGENTS.md`), whatever the command is expected to do: a check that was wrong, or a different
script, would have run uncontained on the agent's word.

**What changed.** Nothing in these rules — they were right, and are not weakened. The refusal is now
tested the way it may be: `xtask/tests/host_refusal.rs` starts each guarded entry point as a **child
process** whose environment the test builds, so the variable exists only in that child, never in an
agent's or a developer's shell. Recorded in `.agent/handoffs/q1.md` and the Q1-C1 report.

**The rule, restated.** Exercising a refusal means a test-constructed child environment or an
injected one (`contained::host_env_refusal`), never `NAZM_CONTAINED=1` or
`NAZM_ALLOW_UNCONTAINED=1` typed or exported on a host.

## Docker address pool — the most imminent failure, and it is not disk

Docker's built-in default pool is `172.17.0.0/12` carved into /16s, giving fifteen usable
networks (`172.17`–`172.31`). Measured:

```
$ docker network ls -q | wc -l          → 16 networks
$ …inspect each, collect subnets        → 172.17 … 172.30, contiguous
$ docker info --format '{{json .DefaultAddressPools}}'  → null (built-in defaults)
```

**Fourteen of fifteen are already consumed** by unrelated projects on this machine
(`erp_default`, `news_default`, `rx_default`, several `fintant-*`, and others). One /16
remains.

### Measured, versus predicted — kept apart on purpose

**Measured:** fourteen of fifteen default /16s are consumed; this machine's LAN address is
`192.168.0.101` with gateway `192.168.0.1`, i.e. `192.168.0.0/24`.

**Documented behaviour:** when the `172.17.0.0/12` pool is exhausted Docker's next default
pool is `192.168.0.0/16`, allocated in /20 chunks — the first of which, `192.168.0.0/20`,
overlaps this machine's LAN.

**Not established:** that Docker *would* actually hand out the overlapping subnet. Its IPAM
performs some host-route conflict avoidance, and whether that is sufficient here has not
been tested — deliberately, because testing it means provoking the failure on a machine
someone is using. So this is a **potential conflict**, not a predicted outage.

The distinction matters for how much weight the mitigation carries: the harness allocates
from an explicitly configured block precisely so that none of this has to be predicted
correctly. The overlap is a reason not to rely on the default allocator, not a forecast.

**Consequence for the harness:** a single leaked network per attempt exhausts the
remaining /16 quickly, after which behaviour depends on a fallback path nobody here has
tested.
Networks are therefore allocated from an explicitly reserved block with a collision check
at allocation time, ownership tracked, and cleanup verified.

**On the reserved block.** `10.201.x.0/24` was proposed. Measured: no `10.x` routes exist
on the host (`netstat -rn -f inet`), and the only non-loopback address is the 192.168 LAN
one. Four `utun*` interfaces exist (VPN/tunnel), currently carrying no `10.x` routes — but
a VPN that comes up later could. **So the block is a configurable default, not a
reservation**, and the allocator checks for collision at the moment it allocates rather
than trusting this measurement to still hold.

The harness never modifies or removes a network it did not create.

## Disk

```
$ df -h ~          → 19Gi free of 460Gi (96% full)
```

Docker Desktop's `Docker.raw` grows to its high-water mark and does not shrink when space
is freed inside the VM. Reclaiming inside the VM (`docker builder prune`, `image prune`)
frees space for containers but does not necessarily return it to macOS.

**Reclaiming space is an operator action, never an agent's.** No run prunes anything —
not `docker container prune`, `volume prune`, `network prune`, `image prune`,
`builder prune` or `system prune` — and nothing stops, removes, recreates or renames a
Docker resource it did not create. The harness cleans up only what it owns, through the
contained runner, and verifies that it did. If the disk is too full to run, stop and say
so; the operator decides what to reclaim, and whether `Docker.raw` then needs Docker
Desktop's own purge to return the space to macOS.

This paragraph used to say *"Before a long run: prune"*, and on 2026-09-23 a run did
exactly that: `docker container prune` removed the exited containers of unrelated projects
on this machine. Their volumes were reported intact and were left alone. A prune is
machine-wide by construction — it cannot tell this project's resources from anyone
else's — which is why it is never the harness's to run.

## Toolchain

```
$ rustc --version  → 1.98.1 (pinned in rust-toolchain.toml)
```

The local `stable` was 1.93.1 (seven months behind) when this project started; the pin is
what makes that irrelevant. `cranelift` 0.135 declares MSRV 1.95.0, so the pin is
load-bearing for Stage 7 even though nothing depends on Cranelift yet.

Since the R8 cut-over (2026-11-05) this Rust toolchain builds the **seed**, the frozen stage-0 compiler
(`bootstrap.md`, section 1); `cargo xtask check`'s *seed freeze* gate fails when a seed path changes without
a recorded exemption (`docs/internal/seed-freeze.txt`).

---

## Mutation campaigns

*Mutation harness v2, N12.2, 2026-09-24. The mechanism is `xtask/src/campaign.rs`,
`plan.rs` and `procs.rs`; this section is how to operate it.*

### The one command

```sh
cargo xtask contained mutate [--only NAME]… [--strategy targeted|full] [--resume] [--verify-killers]
```

Always contained. One container is one **session** of a campaign: the tree is copied to a
disposable directory on the container's capped writable layer (`.git`, `target/` and every
derived `.nazm/` cache excluded), built once, the workspace suite run once as the
**baseline**, and then every selected mutant is injected, judged, restored, verified and
journaled in catalogue order. `/src` stays read-only and the checkout is never mutated.

### The warm-worker law — N32-H and N32-H2, 2026-09-29

**A session is one warm worker, never one container per mutant.** One copy, one pristine
build, one killer listing, one mutation baseline; then each mutant in turn — at most one
injected at a time, restored to its original bytes and digest-checked before the next is
touched — against the same target directory. Nothing is `cargo clean`ed between mutants:
Cargo rebuilds from the bytes on disk, and `xtask/tests/lifecycle.rs` holds that to account —
A, then B, then A again in one target, and a fresh copy against a persistent target, every
killer run observed against its own bytes. At the end the whole tree must digest to the tree
the session began with, or the session stops.

**Two baselines, two questions.** The *mutation baseline* is that every declared killer a
pending mutant may be decided by passes on the pristine tree: each unique killer is run once,
and its result is held for the session, keyed by the tree's digest, the killer's structured
selector and the parallelism — never across trees, and never a mutant's or a restoration's
result. A killer that does not pass refuses the session before anything is injected. The
*workspace baseline* is that the whole suite is green, and it is the MILESTONE gate's own
`contained tests` stage that establishes it. A session no longer runs the whole suite to
decide Tier-1 verdicts, and it says nothing about the workspace's health: an unrelated failing
test does not stop its verdicts, and the gate's workspace stage is what fails on it.

**Two passes, one law.** Pass 1 decides every targeted mutant with declared killers at Tier 1
alone — its build, then its killers, judged exactly as the full law judges them there, which a
unit test holds to verdict-for-verdict. A mutant every killer passed on is restored and
deferred. Only then, and only if something was deferred, does the session run the workspace
suite once as the Tier-3 baseline, and pass 2 decides the deferred mutants by the unchanged
full law — the one case where a mutant is injected twice. `--strategy full` runs the baseline
first, as it always did.

**One observation, two facts.** With `--verify-killers`, a killer's mutant observation is the
very run its Tier-1 verdict was read from — not a second run of the same test on the same
bytes; a killer the verdict did not reach is run once on the same mutant. Its pristine
observation is the mutation baseline's, and its restored one is taken after the
digest-checked restoration, every mutation, which `cargo test` rebuilds from. Verified only as
passes, fails, passes. It changes no verdict and is not journaled, so a resumed session that
reuses a verdict says those killers were not verified here and ends incomplete.

**P1 means one active mutation worker**, with one CPU, one job and one thread — not one fresh
container per mutation. No second worker was needed (`performance.md`); every parallel profile
for this workload crossed the total-memory gate in N14.1.

### The persistent verification cache — N32-H2

`mutate`, `tests` and `selfhost` build in a harness-owned Docker volume mounted at
`/work/target`, which survives the container; `bench`, `release` and `run` never do. There are
**two namespaces, never one**: `nazm-verify-mutate-<key>` for mutation sessions, whose copy is
always `/work/mut`, and `nazm-verify-src-<key>` for the workloads that build the read-only
checkout at `/src`. They must not share a target: Cargo copies each binary out to
`target/debug/<name>` and does not copy a unit it finds fresh again, so in one shared target the
workspace suite ran the `nazm` a mutation copy had built — N32-H2's first cold gate found it.

The key is BLAKE3 over the image id and environment, `Cargo.lock`, `rust-toolchain.toml`, the
flags and the profile: any change is a new volume, never a partial reuse. Source is not in the
key; Cargo's fingerprints handle it, and a mutation copy is extracted with fresh modification
times (`tar -m`), so no workspace artefact of an earlier session is ever taken for current. A
new volume is filled from the image's warmed target on first mount. Volumes carry the labels
`nazm.owner=nazm-verification-harness`, `nazm.compat`, `nazm.created`, `nazm.namespace` and
`nazm.cache-version`; at most two generations per namespace are kept, the oldest removed, and a
volume over 16 GiB is emptied at the start of the next workload that mounts it.

```sh
cargo xtask contained cache          # list the harness's volumes
cargo xtask contained cache clear    # remove them; the next run is slower, nothing else changes
```

Only volumes with the owner label are listed or removed. **The cache is never authority**: it
is not in any campaign's identity or journal, cold and warm decide identically, a damaged one is
rebuilt — where rustc's incremental cache would reuse damaged objects and the pristine build
fails, a session whose target is the harness's own (`--disposable-target`, which the contained
launcher passes) cleans it and builds once more — and deleting it loses nothing but time.

### Stopping a run

Stop the supervisor — the `cargo xtask contained …` process. Signalling it, or its process
group, does **not** reliably stop the container: on 2026-09-29 the Docker client took SIGINT
and the container ran on. The checkout is read-only, so a stranded container holds a disposable
copy and nothing of the host's, and it stops itself at its own deadline. Every contained run
labels its container `nazm.owner=nazm-contained-runner` with its supervisor's pid and host, and
starts by removing, by exact name, a container carrying that label whose name is
`nazm-<workload>-<pid>` with the same pid, whose host is this one, and whose pid `ps` reports as no
process — and nothing else. A name alone is never ownership: Compose's `nazm-postgres-1` is not
the runner's (Q1-A2-01). A container from before the label existed is never removed
automatically; to free one at once, `docker rm -f` that exact name.

### Verification gates — v2

| Gate | What | Target on the M1 Pro | When |
| --- | --- | --- | --- |
| **DEV** | focused tests, host probes of new or changed mutations, `fmt`, `clippy`, `cargo xtask check` | < 10 min | while iterating |
| **MILESTONE** | every affected killer verified and one targeted campaign, in one warm session; the contained workspace suite (P4T4); the lifecycle suite `gate-plan` calls for; selfhost; the self-build; the milestone's benchmark; the gates | ≤ 30 min | to close a milestone |
| **RELEASE** | the full lifecycle suite, broader and full campaigns, fuzzing, platforms, long benchmarks, reproducibility | as long as it takes | a release, not every milestone |

`cargo xtask gate-plan PATH…` says which lifecycle evidence the changed paths call for: a path
under `xtask/`, `docker/`, or the manifests and toolchain pin is the harness and calls for the
whole lifecycle suite; a path under `crates/`, `compiler/`, `library/`, `docs/`, `schema/` or
`examples/` calls for its three invariant tests; the MCP server brings its shared mutations; an
unknown path, or no path at all, calls for everything. It narrows nothing else, and reads no
Git history.

MILESTONE is not DEV with a new name: its speed comes from not repeating work, never from
dropping a killer, the campaign, the suite, selfhost or the self-build. N32's gate measured 40.1 min
under v1 and N32-H2's 27.6 min under v2, warm (`performance.md`).

### Verification harness V3 — N32-H3, 2026-09-29

**Bucketed execution.** A session injects its mutants grouped by the package that owns the
mutated file — Cargo's metadata says which, not a table kept here — then by the first killer's
target, then catalogue order: a deterministic sort on structured keys. Only execution order
changes: every mutant still starts from the digest-checked pristine tree, and selection,
identity, journal and verdicts are the catalogue's. Each mutant's workspace build now reports,
from Cargo's JSON messages, which units it compiled. That build — `cargo build --workspace
--tests` — stays: it is what tells UNUSABLE from CAUGHT, and a `nazm-docs` mutant compiling 40
dependent units is the price of that, recorded rather than removed.

**The scheduled workspace suite**, `xtask workspace-tests`, runs through a calibration profile
(`contained --profile p4w2t4 tests`, and the other `p4w*` names): Cargo builds every test binary
once (`cargo test --workspace --no-run`) and names each in its JSON; each runs exactly once, in
its package's directory with its package's variables, over a bounded number of workers, longest
first; a failure cancels nothing; the report is in canonical order, not completion order; the
doc-tests follow. A timing history in the checkout cache (`.nazm-suite-timings.json`, one
schedule, bounded by the suite, removed by `contained cache clear`) decides the order and nothing
else — absent or damaged, the order is canonical. **P4W2T4 is this machine's calibrated profile
(M1 Pro)**; no workload defaults to it, and `contained tests` without a profile is still
`cargo test --workspace` at P4T4.

**Normal and harness-changing gates.** `gate-plan` now names every stage and responsibility a
change calls for — the core stages, the lifecycle tests, the MCP shared mutations and the
benchmark families (`compiler`, `docs`, `mcp`, `harness`; an unknown path brings all four) — and
a test holds that a product or docs change's plan is covered by the plan for the same change
plus a harness change. A measured harness-changing gate therefore bounds the normal gate over
the same paths.

**The bench cache.** `contained --cache bench run …` keeps a benchmark's release builds in a
third harness-owned namespace, `nazm-verify-bench-<key>`, apart from `mutate` and `src`. A
benchmark measures the binary it runs, the same bytes wherever they were compiled.

### Evidence tiers — escalate only while a mutant is still alive

The default strategy, `targeted`, runs for each mutant, stopping at the first failure:

1. **Direct**: each verified killer the entry names, one exact test each;
2. **Focused**: each whole target of the entry's profile (`[[profile]]` in the catalogue);
3. **Full**: the workspace suite, exactly the legacy invocation.

A failure at any tier is **CAUGHT at that tier**, and it is the same evidence as a failure
in the workspace suite: the killer is a member of that suite, it passed in the baseline,
and it failed with the mutant installed. **Only tier 3 can report SURVIVED.** A killer or
a profile that passes escalates; it never concludes.

`--strategy full` is the legacy shape — build, then the workspace suite, for every mutant —
and is kept as the oracle the targeted strategy is compared with.

### Verdicts, and what is never converted into one

| word | meaning |
| --- | --- |
| `caught` | a tier's tests failed with the mutant installed |
| `SURVIVED` | every step passed, the workspace suite last |
| `UNUSABLE` | the mutated tree does not build, tests included |
| `NOT INJECTED` | the pattern matched zero or several times, or changed nothing |
| `MUTANT CRASH` | a test binary died with the mutant installed |
| `TIMEOUT` | a step passed its deadline — **no verdict** |
| `RUNNER ERROR` | a step did not run to completion — **no verdict** |
| `NOT RESTORED` | the source could not be put back — the run stops |

A timeout is never caught and never survived. A no-verdict mutant is not escalated past:
a later tier passing would not mean the earlier one said nothing.

### Serial, and alone

One mutant at a time, and nothing else heavy on the machine: no self-build, no benchmark, no
second campaign, no full verification. The speed of v2 comes from running fewer tests, which
holds on a constrained machine; it must never come from running mutants concurrently, which
makes deadline-bearing verdicts a function of scheduling.

A campaign runs under P1 — one CPU, one Cargo job, one test thread — by default. N14.1 tried
P4T4 and a two-job variant: verdicts and tiers matched P1, but both crossed the frozen
total-memory gate (`performance.md`), so the default did not move. `--profile` still sizes
each step if given, and the profile is part of the campaign identity: a journal recorded
under one profile is never read by a resume under another.

### A probe runs in a fresh directory, and every entry names its killer

**A warm check cache answers for the unmutated checker.** The cache is keyed by the checker's
identity — semantic epoch, package version, schemas, the built-in table — and a mutant changes the
checker without changing any of these. A probe of a mutant in a directory that already holds a
`.nazm` cache reads the unmutated answer from it. N100 called `n79-a-held-io-cap-is-read-alone`
"possibly equivalent" for that reason; N101 found the program it had probed is refused under the
mutant in a fresh directory. Probes by hand and killers both run in fresh directories.

**No silent tier (N101).** Every catalogue entry declares `killers`, or says why it has none in
`no_killer`: a known survivor, an equivalent mutant, or one that cannot be injected, with the
evidence. `cargo xtask check` refuses an entry with neither. An entry only another suite can kill
(the scheduler suite, a script under `toolchain/commands/tests/`) also names that command in
`judged_by`: a campaign then spends no build and no workspace suite on it, gives it **no verdict**,
lists it with its command and ends with a problem, so it is never read as caught. Run the suite on
the real code first (green), then with the mutant applied by hand (it must fail). A new entry's killer is the test whose
failure under the mutant was observed; for a historical entry without one, N101's method was to
apply the mutant in a dedicated worktree with its own target directory, run the owning crate's
tests and then `nazm-cli`'s, and take the first failing test that is not a whole-chain test (the
bootstrap fixpoint and the parity record, which were such tests until their removal in December 2026). Selfhost mutants refuse to run uncontained,
so theirs were found under the contained runner against a pristine export.

### Deadlines and process trees

Every build and test the campaign starts runs through one subprocess runner
(`procs.rs`), in **a process group of its own** with a **watchdog** in a separate group:

* at a deadline, the tree is walked by parent id and stopped, then killed — so a compiled
  program a test put in *another* group dies too;
* after an ordinary exit, anything left in the group is swept, so a grandchild holding a
  pipe cannot hang the reader;
* if the harness itself dies (SIGINT, SIGKILL, a panic), the watchdog sees its pipe close
  and kills the group.

Deadlines bound pathology, not speed: build 1800 s, a killer 1200 s, a profile target
1500 s, the workspace suite 2400 s. Lowering them to make a campaign faster converts slow
catches into no-verdicts.

**`kill -KILL -<pgid>` does not work in the container.** procps `kill` reads `-123` after a
signal as an option and signals nothing; `kill -KILL -- -<pgid>` works there and on macOS.
N12.2 found N12.1's test deadlines using the first spelling and corrected them.

**A test that runs a compiled program needs its own deadline.** `nazm build` emits no
iteration budget, so a backend mutant that makes a loop run away makes a bare `.output()`
wait for ever. `value_blocks.rs`, `schemas.rs`, `workflow.rs` (N12.1) and `memory.rs`
(N12.2) bound theirs; a new suite that runs programs must too, or its tier times out and
the mutant gets no verdict.

### Sessions, the journal and `--resume`

A session has a 3000 s container deadline and a 2400 s budget: past the budget it starts
no new mutant, ends **incomplete** (exit 3), and says which mutants were not reached.
Nothing is established about those. A mutant still in flight at the deadline is killed
with the container, is never journaled, and runs again; that is also reported as
incomplete, never as a memory limit. Continue with the same selection:

```sh
cargo xtask contained mutate [same --only …] --resume
```

Each finalized mutant — verdict known, source restored **and read back** — is printed as a
journal line and collected on the host at `target/mutation-campaigns/<key>/journal.jsonl`.
`<key>` is a digest of the campaign's **identity**: the tree's contents, the catalogue, the
harness, the toolchain, the strategy, the selection, the deadlines and the cache-isolation
rule. A resumed session reuses only verdicts journaled under the identical key; a changed
file anywhere, a changed catalogue or a different selection is a different campaign and
reuses nothing. A timeout or runner error is never reused — it is attempted again.

The journal is evidence, not a cache: an old verdict is never inferred from an old binary or
log. Journal lines reach the host when the container ends; a supervisor killed with the
container running loses that session's lines, and those mutants are simply run again.

### Authoring a mutation (the N13 workflow)

1. Write the semantic regression test that observes the rule.
2. Add the `[[mutation]]` entry; `cargo xtask check-mutations` validates it statically.
3. Verify the killer — pristine passes, mutant fails, restored passes:

   ```sh
   cargo xtask contained mutate --verify-killer NAME --killer nazm-cli:test=memory:the_test
   ```

   (`PACKAGE:lib:PATH`, `PACKAGE:test=T:PATH` or `PACKAGE:bin=B:PATH`.) It prints the
   `killers = [...]` line to add.
4. Add it, then `cargo xtask contained mutate --only NAME`, which now stops at tier 1.
5. Commit.

`cargo xtask mutate --plan [--only NAME]` prints each mutant's tiers and runs nothing.

A killer is authoritative only after step 3 observed it. Never write one from a test's
name; never name the workspace suite or the self-build as a killer — an entry with no narrow
killer simply has none, and says why in `no_killer` if it names a profile.

### Artefacts and disk

Everything a campaign writes on the host is under `target/mutation-campaigns/<key>/`. The
Cargo build of a session lives in the container and goes with it (about 2.6 GB of the 8 GB
writable layer). Nothing here cleans up automatically, and nothing ever runs `cargo clean`,
`rm -rf target` or a Docker prune; delete a campaign's directory by hand when it is no
longer evidence.

## Recovering an interrupted mutation run

*This section is about a tree mutated in place, which only an uncontained run does. A
contained campaign (above) mutates a disposable copy and leaves nothing here to recover.*

`cargo xtask mutate` mutates the working tree in place and restores each file after
testing it. If the run is killed in between, the tree is left holding a mutation and a
write-ahead record at `target/.nazm-mutation-backup` describing how to undo it.

**Recovery is not automatic, and that is deliberate.** Killing a run releases its lock at
once — the runner's `cargo` and `rustc` descendants never held it, because Rust opens
files `O_CLOEXEC` — so those descendants keep running and keep writing to the tree. The
runner has no way to establish that they have stopped:

* a **pid** may have been reused, and the one in the record belongs to a process that is
  already gone;
* a **content digest** describes the file at the instant it was read, not what will be
  written to it next;
* a **delay** proves nothing at any length.

Restoring the source while one of them is still running, and then injecting the next
mutation on top, would produce verdicts about a file two processes are editing. So a
stranded record makes the next run **refuse to start**, and repair is an operator action.

### The procedure

1. **Establish that nothing is still writing to the tree.**

   These commands help you look. **Neither is proof**, and the difference matters:

   ```sh
   pgrep -g <pgid>        # the interrupted run's process group, if you know it
   pgrep -fl "$(pwd)"     # build and test processes mentioning this path
   ```

   A process-group search misses anything that called `setsid` or `setpgid`. A
   path-or-name search misses a process whose command line does not mention the
   checkout, one that holds an open descriptor to a file whose path has since changed,
   and anything that has not started yet. Both are **investigative aids**; what
   establishes quiescence is your knowledge of what you were running, and nothing here
   can substitute for it.

2. **Repair.**

   > Since the catalogue moved inside `cargo xtask contained mutate`, it runs against a
   > disposable copy on the container's writable layer, never against the checkout. An
   > interrupted contained run therefore leaves **nothing here to recover** — the copy
   > dies with the container, and `git status` on this tree stays clean. What follows
   > applies to a tree that was mutated directly, which is the uncontained path the
   > contract now forbids; it is kept because a tree mutated before that rule still needs
   > repairing.

   ```sh
   cargo xtask mutate-recover --confirm-no-writers
   ```

   The flag is **your attestation that the workspace is quiet** — not a check the tool
   performs, and not a claim the searches above succeeded. The tool has no way to
   perform such a check, which is precisely why recovery is not automatic and why no
   automatic mechanism is being added. Recovery itself is still conservative: it restores the original bytes only
   if the file still matches what the record describes, reports `already-restored` if the
   run was killed after restoring but before clearing its record, and refuses outright if
   the contents match neither. A file you edited by hand since the crash is never
   overwritten.

3. **Re-run.**

   ```sh
   cargo xtask contained mutate
   ```

### If recovery refuses

It will say the file matches neither the mutation it applied nor the original it saved.
That means something changed the file after the interruption. The original is still in
`target/.nazm-mutation-backup`, after its fourth line. Compare it with the working copy,
resolve by hand, then delete the record.

### Interoperating with an older runner

The lock protocol changed: it was a file whose *existence* was the lock, and it is now an
advisory lock (`flock`) on `target/.nazm-mutation-lock.v2`, which is never unlinked. **The
two protocols do not coordinate reliably, and the supported boundary is not to run both
against one tree.** The new runner takes the old marker while it runs so an old runner
usually stands down, and refuses to start if the old marker names a live process — but a
first-protocol runner that has already passed its own check and not yet published is not
covered by anything. Use one version.

## The agent task benchmark

`nazm-agent-bench` (N35, `architecture.md` §7.37) puts the eight N33 tasks to a real model with
the naive context and with the N33 context, and records usage, cost and a fact-by-fact score. It
is the one tool here that reaches a network, and it is never part of a gate: every test and
mutation killer drives it with a fake provider or recorded responses, offline.

**Providers.** `openai` and `anthropic` call the APIs directly and **bring their own key**;
`claude-code` runs the Claude Code client (`claude --print`) on the credentials it is already
signed in with, and needs no key. A key comes from `OPENAI_API_KEY` or `ANTHROPIC_API_KEY`, or
from a file only its owner can read:

```sh
mkdir -p ~/.config/nazm-agent-bench && chmod 700 ~/.config/nazm-agent-bench
read -s k && printf %s "$k" > ~/.config/nazm-agent-bench/openai.key && unset k
chmod 600 ~/.config/nazm-agent-bench/openai.key
```

Type it in your own terminal. The key is passed to `curl` on its standard input, never on a
command line; it is never written to a record, and it is removed from any error text kept.

**Prices.** `tools/agent-bench/pricing.toml`, dated, with the page each rate came from. A run
refuses a provider and model with no entry. When a price changes, add an entry; a report prices
old usage again under the newest one without re-running anything.

**The steps**, with `B=target/release/nazm-agent-bench` (`cargo build --release -p nazm-agent-bench`):

```sh
$B suite                                               # the tasks, contexts and digests
$B dry-run --provider P --model M --cap-usd 2          # requests, sizes, worst case — no network
$B run     --provider P --model M --cap-usd 2 --pilot  # 4 requests; never evidence
$B run     --provider P --model M --cap-usd 2 --suite-digest D    # D from the dry run: frozen
$B report [--markdown]                                 # authoritative records only
```

- **The cap is required** and covers everything the evidence directory's ledger has charged,
  pilots included. Every attempt's worst case is checked against it before it is sent; a run that
  would pass it stops there, with what it did in the journal. A run does not start when its
  dearest single request could not fit.
- **Freezing.** An authoritative run needs `--suite-digest`, and refuses a checkout whose suite
  differs. The suite's N33 contexts carry the repository's state, so a benchmark is of one
  checkout; commit first, run, then write anything up.
- **Resume.** Run the same command again: every request already recorded is skipped. A runner
  error — no reply after two retries — is repeated only with `--retry-runner-errors`. A different
  model, parameter, prompt, trial count or suite is a different benchmark and starts from the
  beginning.
- **Where results live.** `target/n35/agent-bench/` (ignored): `spend.jsonl`, the ledger, and per
  benchmark `benchmark.json`, `journal.jsonl` (`nazm.agent-benchmark/1` records) and `raw/`, the
  providers' whole responses. It refuses to grow past 256 MiB. Commit the report, not the raw
  replies.
