Nothing below is started: this round is the specification and the design (`design.md`). Implementation
waits for the copyright holder's answers to `proposal.md`'s questions and, for the runtime slices, for
`fan-in-and-start-up`'s FS4 to merge (`design.md` §12). Every slice: its own pull request, the scheduler
suite green on the platforms of `design.md` §14, `cargo xtask check`, `cargo lint`, the pipeline's
`tests/run.sh`, and the runtime ABI or epoch bump in the same commit as the rule that needs it.

## 0 — Specification

- [x] 0.1 The design, the requirements and the draft specification text (`design.md`, Appendix A); every detail decision logged in `docs/internal/decisions-log.md` (2026-11-29, `supervision`)
- [x] 0.2 The holder's answers to Q1–Q6 recorded in `proposal.md`; the design amended where an answer differs from the recommendation
- [x] 0.3 Appendix A applied to `docs/user/spec.md` in its own commit, before any code (`CONTRIBUTING.md`, *Semantics first*); architecture gains the runtime section and §7.84's amendment

## 1 — SV1: handles, exit reasons, `fail_with` (checker, interpreter, runtime)

- [x] 1.1 `compiler/builtins.nz` becomes the toolchain's source (its generator's check narrowed, as `runtime_text.py`'s was); the fifteen built-ins and `TaskHandle`, `TaskStart` added; `N0638` and the checks of `design.md` §4.1 and §9 in `compiler/sema.nz`; the toolchain's semantic epoch 91 → 92 in `capdata.nz` with its `stability.md` row
- [x] 1.2 The code registry: `N0638`, `N0417`, `N0418` declared in the toolchain's code table and `docs/user/diagnostics.md`'s registry and *Applied to* paragraph
- [x] 1.3 The interpreter (`toolchain/interp/`): starts, handles, exit reasons, containment, `fail_with`
- [x] 1.4 Lowering (`toolchain/pipeline/`): `task_start`'s start block and generated copier, the spawns, the exit block (`rtbox.nz`), the entry's classification of the end; runtime ABI bump
- [ ] 1.5 Seed comparisons that meet the new built-ins re-pointed by name (front-end dumps, `nazm-check`, the corpus against the seed), listed in the decisions log
  - Done 2026-11-29: the `sv.*` cases left out of the front-end comparisons and `commands/tests/run.sh` by name; `semantic_epoch` re-pointed in `inspect.sh` and `commands/tests/run.sh`. Open: the front-end comparison's `keys` and `units` modes and the check keys `nazm resolved` and the snapshot print, which differ from the seed's since the checker identity moved (a seed-identity switch of the front end); `nazm capabilities`' built-in table does not yet list the fifteen
- [x] 1.6 `nazm.interface`: confirm a signature naming `TaskHandle` or `TaskStart` round-trips without a schema change, or bump it
- [ ] 1.7 Tests: the checker cases and run-time items 1, 2 and 9 of `design.md` §14; mutants for containment and restart copies

## 2 — SV2 + SV6: cancellation and the unwind's deferred blocks

- [ ] 2.1 The cancel bit and `task_kill`; every wait of `design.md` §5.2 looks at it, on the pool, the thread model and the interpreter; a cancelled wait leaves its list (channel, select, reactor, joiner)
- [ ] 2.2 The failure edge runs deferred blocks behind `nz.task_unwinds_defers()` (both failure conventions, both code generators); waits during the unwind not cancelled again; a failure during it wins
- [ ] 2.3 Scopes left abnormally (`design.md` §5.4); `main`'s kill (§5.6)
- [ ] 2.4 Tests: run-time items 3, 4 and 5; mutants for the park's cancel check and the deferred blocks; runtime ABI bump

## 3 — SV3 + SV4: links, monitors, delivery

- [ ] 3.1 `task_spawn_linked`, `task_spawn_trapped`, the rules of `design.md` §6.2, a kill not travelling back to its cause
- [ ] 3.2 `task_monitor`; the task-less delivery record in the channel's parked senders (`nz.chq_deliver`), released by a close
- [ ] 3.3 Tests: run-time items 6 and 7; mutants for each link direction, trapping, and delivery; runtime ABI bump

## 4 — SV5: reaping

- [ ] 4.1 A scope frees an ended task with nothing to report, by compaction when its list would grow; failed and unobserved tasks kept for the join
- [ ] 4.2 Tests: run-time item 8 (100,000 tasks in one long scope, resident size flat; memory per blocked plain task at most 1,215 + 8 B); mutants for a reaped failure

## 5 — SV7: `@std/supervise`

- [ ] 5.1 `library/std/supervise.nz` (`design.md` §10), its entries in the standard-library tables (`compiler/stdlib_data.nz`, `library/std/API-1.0` if it is in the 1.0 surface — decide and log), its API docs
- [ ] 5.2 Tests: run-time item 10; mutants for the strategies, the stop order and the intensity
- [ ] 5.3 The worked example as `examples/supervised-echo.nz` and its loopback integration test (item 12), contained

## 6 — SV8: deadlock detection (if Q3 says so)

- [ ] 6.1 The pool's check at the last sleeper; the threads and interpreter count; the wait sites; `N0417`'s report
- [ ] 6.2 Tests: run-time item 11; mutants for timers and `main`'s wait
- [ ] 6.3 The A/B in the holder's quiet window (`fan-in-and-start-up` §8's protocol): `pingpong`, `fanin`, `spawn` under both schedulers; shipped only at 1% or less, recorded in `performance-log.md`

## 7 — Authorities and evidence

- [ ] 7.1 `docs/user/spec.md` checked against what was built; `docs/user/stability.md` (epoch and runtime ABI rows), `docs/user/limitations.md` (cooperative kill, partial deadlocks undetected, Q5's plain children), `docs/user/diagnostics.md`, `docs/internal/architecture.md`
- [ ] 7.2 `docs/internal/capability-matrix.md`: the concurrency area's supervision row, with the tests and the contained runs as evidence
- [ ] 7.3 The scheduler suite, the selfhost and both self-builds' corpus and interpreter agreement rerun once (every program carries the runtime); the mutation catalogue's new entries all killed
