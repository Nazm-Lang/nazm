Nothing below is started: this round is the design. Implementation follows the allocator change's merge
(`design.md` §10). Every slice: its own pull request, the scheduler suite (0.2) green on the platforms of
§7, the runtime ABI bumped with its `stability.md` row and its §7.84 amendment, `cargo xtask check` and the
pipeline's `tests/run.sh` green.

## 0 — Groundwork

- [ ] 0.1 `tests/run.sh` 54: `rtext.nz` is the source after the freeze; the check against the crate narrowed to the texts not changed since (or the allocator change's form of it, if it landed first); confirm no build path of the Nazm toolchain reads `compiler/emit.nz`'s runtime texts (design §4, D1)
- [ ] 0.2 `toolchain/commands/tests/sched.sh`: the programs of the 75 scheduler tests in `crates/nazm-cli/tests/` built by the Nazm `nazm` (`-O0`, `-O2`, `--backend llvm` and `nazm`), run under `threads` and `pool` at `NAZM_WORKERS` 1, 2, 4 and the default; output, status and memory report compared; passing on `main` before any runtime edit (design §7.1)
- [ ] 0.3 The stress, close, select, start-up and memory programs of design §7.2–7.6 added to that suite, passing on `main` before any runtime edit

## FS0 — measure first

- [ ] 0.4 Trace counters per worker and per thread, `NAZM_SCHED_TRACE` and its `nazm-sched-trace:` line; ABI bump (design FS0)
- [x] 0.5 In the holder's quiet window (H1 decided 2026-11-29: the macOS host, heap-limited builds through `host-run`): `sample` profiles and counters of `spawn` and `fanin` (producers 1, 2, 4, 8, 16; `NAZM_WORKERS` 1, 2, 4, 10), recorded in `performance-log.md`; FS1–FS4's order confirmed or changed in this file, and any fix whose cause did not show dropped

**The order 0.5 gives** (`performance-log.md`, *Fan-in and start-up before their fixes*; decisions log 2026-11-29): FS4 first (start-up is 6.0× Go and S1 is two thirds of `main`'s samples), then FS1 and FS2 (fan-in's time follows the failed claims, r = 0.97; the consumer stalls on the line `enqueue` shares with `waiting`). FS3 is dropped: parks are at most 194 in a million operations and do not follow the time. In FS4, S4's counters and S6's joiner did not show and are dropped; the spinner cap of 4.2 waits for a profile after the inbox (with tasks pinned to their worker's inbox, a sleeping worker costs a signal per task). The sections below are in that order.

## FS4 — start-up (first, by 0.5)

- [x] 4.1 Per-worker inbox for spawns from outside a worker, the sleeping-flag handshake, round robin per spawning thread
- [x] 4.2 `nz.os_relax` per round; the clock every 64 rounds. At most half the workers spin: deferred by 0.5 until a profile after 4.1
- [x] 4.3 `nz.pool_timers` without a clock read when no timer is set. *The report-only counters (S4) dropped by 0.5: not in any stack.*
- [x] 4.4 *Dropped by 0.5 (S6 not shown: `join_wait` 0 at two workers and more).*
- [ ] 4.5 Mutant: the sleeping-flag look after the inbox push removed — killed
- [ ] 4.6 Only if 0.5 (rerun after the allocator's merge) shows the record's allocation above a tenth of `spawn`: a per-thread cache of at most 256 task records

## FS1 + FS2 — the channel

- [x] 1.1 Header in 640 bytes, `dequeue`, `enqueue` and `waiting` 128 apart and 256 from the start (each on its own line wherever `malloc` puts the block, so no alignment and no second pointer); memory report unchanged
- [x] 1.2 Slot mapping for power-of-two capacities of at least 64; mask for powers of two, `urem` otherwise
- [x] 1.3 Acquire/release on slots, `fence seq_cst` before the `waiting` reads, the argument written into §7.84's amendment
- [x] 1.4 `nz_os_relax` per target (`isb` arm64, `pause` x86-64) in the switch unit (landed with FS4); back-off after a failed claim, the position loaded again after it
- [ ] 1.5 Mutants: the fence removed; the slot map not a permutation — each killed by the suite

## FS3 — parking and waking

- [x] 3.1 *Dropped by 0.5 (C5 not shown).* Bounded spin before parking: always for a thread, for a task only when its worker has nothing else queued
- [x] 3.2 *Dropped by 0.5.* The waiting task in the wait record's padding; `nz.chq_wake` wakes it directly through a pool hook; threads keep their condition variables
- [x] 3.3 *Dropped by 0.5.* Mutant: a task spins with others queued on its worker — killed by a fairness test

## Close

- [ ] 5.1 The macOS self-build's fixpoint and the Linux self-build's corpus and interpreter agreement rerun on the last slice's merge; Windows on `suad` through `win-run.ps1`
- [ ] 5.2 Quiet window: the A/B and then `concurrency_all.sh` (design §8), recorded in `performance-log.md` with the load before each number; nothing claimed the window did not measure
- [ ] 5.3 `docs/user/spec.md`'s *What this model does not promise* and §7.84 brought up to what ships (the spec still says "no work stealing and no preemption"); the scheduler section of `docs/user/limitations.md` if a number there changes
