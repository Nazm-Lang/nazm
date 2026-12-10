Nothing below is started: this round is the design. Implementation follows the allocator change's merge
(`design.md` §10). Every slice: its own pull request, the scheduler suite (0.2) green on the platforms of
§7, the runtime ABI bumped with its `stability.md` row and its §7.84 amendment, `cargo xtask check` and the
pipeline's `tests/run.sh` green.

## 0 — Groundwork

- [x] 0.1 `tests/run.sh` 54: `rtext.nz` is the source after the freeze; the check against the crate narrowed to the texts not changed since (or the allocator change's form of it, if it landed first); confirm no build path of the Nazm toolchain reads `compiler/emit.nz`'s runtime texts (design §4, D1)
  - Done 2026-12-08: the narrowing landed with the allocator (`runtime_text.py`'s `OWN` list; `run.sh` 54 holds every other function to the crate's text). No build path of the Nazm toolchain reads `compiler/emit.nz`'s runtime texts: nothing under `toolchain/` `use`s it; the three files that name it (`harness/bench/main.nz`, `harness/cli/core_ir.nz`, `harness/tests/session_self.nz`) read it as source, to measure or inspect.
- [x] 0.2 `toolchain/commands/tests/sched.sh`: the programs of the 75 scheduler tests in `crates/nazm-cli/tests/` built by the Nazm `nazm` (`-O0`, `-O2`, `--backend llvm` and `nazm`), run under `threads` and `pool` at `NAZM_WORKERS` 1, 2, 4 and the default; output, status and memory report compared; passing on `main` before any runtime edit (design §7.1)
  - Done 2026-12-08: the suite exists (`sched.sh`, 114 cases); `cargo xtask contained sched` on this branch (cut from `1a214148`, no runtime edit): 114 cases, 3,281 results, 0 not agreeing, memory ok, 1,538 s. Named cases now skip the memory step.
- [x] 0.3 The stress, close, select, start-up and memory programs of design §7.2–7.6 added to that suite, passing on `main` before any runtime edit
  - Done 2026-12-08: cases `fs.fanin-stress`, `fs.fanin-stress-of`, `fs.close`, `fs.select`, `fs.spawn-million`, `fs.spawn-tree`, `fs.joins`, `fs.heap-limit`, `fs.trace` and the memory step are in the full run above; added `fs.inbox-wake` (3,000 scopes of 3 tasks, 40 s deadline) and `fs.fanin-quick` (20 rounds, 60 s deadline), each about a minute, for the mutants' killing.

## FS0 — measure first

- [x] 0.4 Trace counters per worker and per thread, `NAZM_SCHED_TRACE` and its `nazm-sched-trace:` line; ABI bump (design FS0)
  - Done 2026-12-08: already on `main` (`54f29ce0`, ABI 53, decisions log 2026-11-29); `fs.trace` agrees in the full run.
- [x] 0.5 In the holder's quiet window (H1 decided 2026-11-29: the macOS host, heap-limited builds through `host-run`): `sample` profiles and counters of `spawn` and `fanin` (producers 1, 2, 4, 8, 16; `NAZM_WORKERS` 1, 2, 4, 10), recorded in `performance-log.md`; FS1–FS4's order confirmed or changed in this file, and any fix whose cause did not show dropped

**The order 0.5 gives** (`performance-log.md`, *Fan-in and start-up before their fixes*; decisions log 2026-11-29): FS4 first (start-up is 6.0× Go and S1 is two thirds of `main`'s samples), then FS1 and FS2 (fan-in's time follows the failed claims, r = 0.97; the consumer stalls on the line `enqueue` shares with `waiting`). FS3 is dropped: parks are at most 194 in a million operations and do not follow the time. In FS4, S4's counters and S6's joiner did not show and are dropped; the spinner cap of 4.2 waits for a profile after the inbox (with tasks pinned to their worker's inbox, a sleeping worker costs a signal per task). The sections below are in that order.

## FS4 — start-up (first, by 0.5)

- [x] 4.1 Per-worker inbox for spawns from outside a worker, the sleeping-flag handshake, round robin per spawning thread
- [x] 4.2 `nz.os_relax` per round; the clock every 64 rounds. At most half the workers spin: deferred by 0.5 until a profile after 4.1
- [x] 4.3 `nz.pool_timers` without a clock read when no timer is set. *The report-only counters (S4) dropped by 0.5: not in any stack.*
- [x] 4.4 *Dropped by 0.5 (S6 not shown: `join_wait` 0 at two workers and more).*
- [x] 4.5 Mutant: the sleeping-flag look after the inbox push removed — killed
  - Done 2026-12-08: killed by `fs.inbox-wake`: the look at the sleeping flag made always false, 5 of 6 runs ended by the 40 s deadline (a scope that never joins), the baseline passes in 62 s. `fs.spawn-million`'s 600 s deadline made a whole-suite run of this mutant take over two hours, hence the short case.
- [ ] 4.6 Only if 0.5 (rerun after the allocator's merge) shows the record's allocation above a tenth of `spawn`: a per-thread cache of at most 256 task records

## FS1 + FS2 — the channel

- [x] 1.1 Header in 640 bytes, `dequeue`, `enqueue` and `waiting` 128 apart and 256 from the start (each on its own line wherever `malloc` puts the block, so no alignment and no second pointer); memory report unchanged
- [x] 1.2 Slot mapping for power-of-two capacities of at least 64; mask for powers of two, `urem` otherwise
- [x] 1.3 Acquire/release on slots, `fence seq_cst` before the `waiting` reads, the argument written into §7.84's amendment
- [x] 1.4 `nz_os_relax` per target (`isb` arm64, `pause` x86-64) in the switch unit (landed with FS4); back-off after a failed claim, the position loaded again after it
- [x] 1.5 Mutants: the fence removed; the slot map not a permutation — each killed by the suite
  - 2026-12-08, half done (box left open): *the slot map not a permutation* (`%idx = or i64 %los, 0`) killed by `fs.fanin-quick` (all 4 runs, by the deadline). *The fence removed* **survives**: the one in `nz.chq_after_put`, and all seven in the channel's text, both pass `fs.fanin-quick` and `fs.close`. The contained runner has one CPU, so the store-buffering race cannot occur there; it needs a multi-core aarch64 run (design §7.7's weak-order check) — open.
  - Done 2026-12-08: new case `fs.fence-pingpong` (pairs ping-ponging through capacity-1 channels: *ping* parks the receiver, *hand* the sender beside a full ring), every run through `cargo xtask host-run` on an M1 Pro (10 cores), 10 runs each under `threads` and the pool at 2, 4, 10 and default workers, 15 s deadline, every kill by the deadline. As built (LSE, `casal`): baseline 50 of 50 pass; all seven channel fences removed killed in 28 of 50; the fence of `nz.chq_after_take` alone in 35 of 50; the fence of `nz.chq_after_put` alone (*the fence removed*) **survives** 105 of 105 — as it survived `fs.fanin-*` 156 times on a 12-thread x86-64 Windows host and on the one-CPU contained runner — because the enqueue claim's `cmpxchg` (`casal`, or `lock cmpxchg` on x86-64) is itself a full barrier there. Built for ARMv8.0 without LSE by `toolchain/commands/tests/sched-nolse.sh` (the claim `ldaxr`/`stlxr`, a plain `ldr` of `waiting` after it): baseline 70 of 70 pass; that fence removed killed in 47 of 50 (both shapes) and 36 of 50 (*ping* alone). Not equivalent: the shipped `aarch64-unknown-linux-gnu` build names no CPU, and the contained Debian clang 19 compiles the claim to libgcc's `__aarch64_cas8_acq_rel`, which is that `ldaxr`/`stlxr` pair on a CPU without LSE (a Cortex-A72). The suite's case runs as built, so on Apple silicon and x86-64 it kills the `after_take` and all-fences mutants; the `after_put` one is killed by the script.

## FS3 — parking and waking

- [x] 3.1 *Dropped by 0.5 (C5 not shown).* Bounded spin before parking: always for a thread, for a task only when its worker has nothing else queued
- [x] 3.2 *Dropped by 0.5.* The waiting task in the wait record's padding; `nz.chq_wake` wakes it directly through a pool hook; threads keep their condition variables
- [x] 3.3 *Dropped by 0.5.* Mutant: a task spins with others queued on its worker — killed by a fairness test

## Close

- [x] 5.1 The macOS self-build's fixpoint and the Linux self-build's corpus and interpreter agreement rerun on the last slice's merge; Windows on `suad` through `win-run.ps1`
  - Done 2026-12-10, after #117, #118 and #119: macOS `host-selfbuild.sh aarch64` on `0686c40a` (#118's merge): stages 1 to 3 byte-identical, 59 corpus programs agree (9 not run on the host), 70 run by the self-built interpreter as by the seed's, `nazm-check` agrees, the 256 MiB heap stops with N0406. Windows on `shanta` (`suad` was off-line), `windows-selfbuild.sh` from that stage 3 through `win-run.ps1`: the nine built for x86_64-pc-windows-gnu twice, identical; 625 answers identical to the Mac's byte for byte, 96 equal after normalising, 0 differ (`tasks.nz` and `fail_task.nz` 100 more runs each; before #118 `tasks.nz` ended with status 3 instead of 2); runner probes 4 of 4; largest peak 940.8 MiB. Linux `cargo xtask contained selfbuild` on `4ee6db87` (#119's merge, main): passed in 1,098 s, no OOM kill, no survivors.
- [x] 5.2 Quiet window: the A/B and then `concurrency_all.sh` (design §8), recorded in `performance-log.md` with the load before each number; nothing claimed the window did not measure
- [x] 5.3 `docs/user/spec.md`'s *What this model does not promise* and §7.84 brought up to what ships (the spec still says "no work stealing and no preemption"); the scheduler section of `docs/user/limitations.md` if a number there changes
  - Done 2026-12-08: `spec.md`'s scheduling bullet (stealing of never-run tasks, the inbox, preemption on macOS and Windows, one worker deterministic), its fairness and `select` bullets; `architecture.md` §7.84's *Status*; `limitations.md`'s runtime paragraph; `docsdata.nz` regenerated.
