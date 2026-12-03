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

- [x] 2.1 The cancel bit and `task_kill`; every wait of `design.md` §5.2 looks at it, on the pool, the thread model and the interpreter; a cancelled wait leaves its list (channel, select, reactor, joiner)
  - Done 2026-11-29 (architecture §7.122, *As built (SV2 + SV6)*): the bit in the spawn block's state word; every wait through `nz.sv_wait_hook`; a thread of a task looks every 20 ms. Narrowed: a child process's exit (`os_wait`), standard input and file reads, and waits in C are not observed (decisions log, `supervision` 2.1)
- [x] 2.2 The failure edge runs deferred blocks behind `nz.task_unwinds_defers()` (both failure conventions, both code generators); waits during the unwind not cancelled again; a failure during it wins
  - Done 2026-11-29: Core IR's `defer` statement in a program that supervises, MIR's failure edge (`defer_on_failure`), the interpreter's frame-by-frame way out (`unwinding`). Open: a `fail_with` text set aside by a deferred block that then fails is not freed
- [x] 2.3 Scopes left abnormally (`design.md` §5.4); `main`'s kill (§5.6)
  - Done 2026-11-29: a scope left by a cancellation cancels and joins every task it started; one left by a failure joins them as before. Open: `main`'s kill and the linked children's cells of §5.4's table need links (SV3); nothing in SV2 can ask `main` to stop
  - Done 2026-12-03 with SV3: a scope left by a failure kills its linked and trapped children carrying the failure, one left by a cancellation or a kill kills them too and cancels the rest (`sv.links_each_row`, rows 4); `main` has a block (`@nz.sv_main`), so a link kills it: deferred blocks run, status 2, the root diagnostic once (`sv.main_killed_by_a_link`)
- [x] 2.4 Tests: run-time items 3, 4 and 5; mutants for the park's cancel check and the deferred blocks; runtime ABI bump
  - Done 2026-11-29: the scheduler suite's `sv.cancel_at_every_wait` (item 3), `sv.defers_on_the_way_out` and `sv.no_defer_when_the_program_fails` (item 4), `sv.cancel_reaches_every_descendant` and `sv.failure_joins_plain_children` (item 5); item 5's `main` killed by a link waits for SV3. Runtime ABI 58 → 59. Mutants, applied by hand and run against their case (llvm -O0, pool at 2 workers and threads; the interpreter's against `nazm run --interpret`), each restored after: the channel's park ignoring the -7 (`nz.chq_park`) killed by `sv.cancel_at_every_wait` (the run hangs, status 124 under both); `nz.sv_unwinds_defers` answering false killed by `sv.defers_on_the_way_out`; answering true for every task killed by `sv.no_defer_when_the_program_fails` (the `spawn` task's and `main`'s blocks print); `nz.sv_defer_begin` not setting the failure aside killed by `sv.defers_on_the_way_out` (the cleanup's failure lost); a copy not disarming its `defer` (`lower.nz`) killed by `sv.defers_on_the_way_out` (MIR's validator refuses the build: a value overwritten while owned); the interpreter's waits ignoring the bit (`sees_cancel`) killed by `sv.cancel_at_every_wait` under `--interpret` (status 70, every task waiting); the interpreter's way out skipping deferred blocks killed by `sv.defers_on_the_way_out` under `--interpret`. 7 of 7 killed

## 3 — SV3 + SV4: links, monitors, delivery

- [x] 3.1 `task_spawn_linked`, `task_spawn_trapped`, the rules of `design.md` §6.2, a kill not travelling back to its cause
  - Done 2026-12-03 (architecture §7.122, *As built (SV3 + SV4)*): the link in the exit block before the start (`nz.sv_spawn_link`); a link's kill a cancellation with a reason — `by`, the carried failure, state 8 — in an 88-byte spawn-block header; a linked child's abnormal end kills its spawner (`nz.sv_end`) unless the spawner asked for it (state 16: its `task_kill`, or a kill through its scope list); a scope left by a failure or a cancellation kills its linked and trapped children; kind 4 and `task_exit_by`; `main` killed through its own block. The interpreter the same (`sched.nz`: `links`, `link_kill`, `leave`). A failure carried along a link is observed, and `main` or a `spawn` task killed by a link that carried none ends with `nazm: task cancelled` (spec, *Supervision*; decisions log)
- [x] 3.2 `task_monitor`; the task-less delivery record in the channel's parked senders (`nz.chq_deliver`), released by a close
  - Done 2026-12-03: a monitor is a node on the exit block's list, or a delivery at once for a task that has ended; the end publishes its kind, then delivers the trapped child's id and each monitor's in the order asked (`nz.sv_tell`), then marks itself `told`, which `task_wait` waits for. `nz.chq_deliver` (the channel's text): handed over, queued, or a record whose word at 8 is 1 on the senders' list, moved in by `nz.chq_refill` (back at the head if a lock-free sender took its slot), freed by `nz.chq_wake` and, if still there, by `nz.chq_free`; a close releases it. The interpreter holds deliveries per channel (`heap.nz`: `deliver`, `refill`, `undeliver`)
- [x] 3.3 Tests: run-time items 6 and 7; mutants for each link direction, trapping, and delivery; runtime ABI bump
  - Done 2026-12-03: the scheduler suite's `sv.links_each_row` (item 6: §6.2's table row by row, trapped deliveries of every kind, no link past a spawner), `sv.spawn_task_killed_by_a_link` (item 6, a `spawn` spawner), `sv.monitors_and_delivery` (item 7) and `sv.main_killed_by_a_link` (item 5's last cell); every `sv.*` case agrees under every build, scheduler and worker count and the interpreter (`cargo xtask contained --profile p4t4 sched sv.…`, 16 cases, 376 results), and the four new ones four times more. Runtime ABI 60 → 61. Mutants, applied by hand and run against their case (llvm -O0 under threads and the pool at 2 workers; the interpreter's under `nazm run --interpret`; a 30 s deadline), each restored after: a linked child's abnormal end not killing its spawner (`nz.sv_end`) killed by `sv.links_each_row` (status 124, row 2's spawner waits forever); a spawner leaving by a failure not killing its linked children (`nz.sv_scope_join_to`) killed by `sv.links_each_row` (124, row 4); a trapped child killing its spawner as a linked one does killed by `sv.links_each_row` (row 3's spawner killed); the spawner's own kill travelling back (state 16 ignored) killed by `sv.links_each_row` (row 2: the spawner kind 4); a monitor on an ended task never delivering (`nz.sv_monitor`) killed by `sv.monitors_and_delivery` (124); a delivery waiting for room (`nz.chq_send` in place of `nz.chq_deliver`) killed by `sv.monitors_and_delivery` (124: the task's end waits on a full channel its waiter drains only after); `main` without its block (`nz.sv_init`) killed by `sv.main_killed_by_a_link` (status 139); the interpreter's linked child not killing its spawner, its leaving spawner cancelling rather than killing its linked children, a trapped child killing its spawner, and its receive not moving a held delivery in, killed by `sv.links_each_row` and `sv.monitors_and_delivery` under `--interpret` (status 70, every task waiting; kind 3 for 4; row 3's spawner killed). 11 of 11 killed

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
