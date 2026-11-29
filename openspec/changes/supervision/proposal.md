## Why

`release-0-12-0` item 2 (decided by the copyright holder, 2026-11-28): Erlang-style reliability,
supervised tasks. Nazm's structured concurrency joins every task and reports a failure, but a
failure has only one outcome — it ends the whole program at the scope's closing brace
(`docs/user/spec.md`, *Scopes and tasks*, **Error propagation**) — and the only cancellation is
closing a channel (*What this model does not promise*). A long-running server therefore has no way
to let one connection's handler fail without stopping every other connection, no way to stop a task
that is blocked, and no restart policy. The specification's *Open → Concurrency* asks the question
this change answers: "What exactly does cancellation cancel, and what cleanup is guaranteed to run?"

**Form (decided, not reopened):** a standard-library module, `@std/supervise`, built over three
small runtime and specification additions — **links**, **monitors** and a task's **exit reason** —
as in Erlang, where supervisors are OTP's library over `spawn_link` and `monitor`. No new syntax;
the supervisors themselves get no epoch. Deadlock detection on channel waits is a candidate in the
same design. Spec first (`CONTRIBUTING.md`, *The constitution comes before the code*): this change
is the specification and the design only; nothing is implemented in this round.

## What Changes

- **SV1 — task handles and exit reasons.** A task may be started through built-ins instead of the
  `spawn` statement, which is unchanged: `task_start(f, args…)` makes a `TaskStart` (a named
  function and copies of its arguments, checked exactly as `spawn f(args…)` is) and
  `task_spawn(tasks, s)` starts it inside a `scope` and answers a `TaskHandle`. A handle task ends
  with one of four exit reasons — **normal**, **failed** (with the failure's code and message),
  **cancelled**, **killed by a link** (with the linked task and the original failure) — read with
  `task_wait` and `task_exit_*`. Its failure is **contained**: it ends that task, not the program,
  provided someone observes it; an unobserved failure still ends the program at the join, so no
  failure is silently lost. `fail_with(message)` fails the calling task on purpose (`N0418`).
- **SV2 — cancellation.** `task_kill(t)` cancels a handle task. Cancellation is cooperative: it is
  observed at the task's next wait (a channel operation, a select, a join, a sleep, a socket or child
  wait, `task_wait`) or by `task_cancelled()`, and it **unwinds** the task, running its deferred
  blocks and releasing its values, and cancelling the tasks of every scope it leaves.
- **SV3 — links.** `task_spawn_linked` links the child to its spawner in both directions: either
  ending abnormally kills the other. `task_spawn_trapped(tasks, s, exits)` is a link whose child
  side is trapped: the spawner's abnormal end kills the child, the child's end is delivered as its
  id on `exits`. Links exist only between a task and the children it spawned, so they follow the
  scope tree.
- **SV4 — monitors.** `task_monitor(t, c)` delivers `t`'s id on `c` once when `t` ends (at once if
  it has). A delivery never waits, whatever the channel's room.
- **SV5 — structured concurrency kept.** No task outlives the `scope` it was started in: linked,
  trapped and monitored tasks are joined at the closing brace like any other. A scope left by a
  failure or a cancellation kills its linked children before it joins; a scope left by a
  cancellation cancels all its children. A long-lived scope frees the tasks that have ended and
  have nothing left to report, so a supervisor or an accept loop runs in bounded memory.
- **SV6 — deferred blocks on the way out.** `defer` runs when a handle task fails and whenever a
  task (or `main`) is cancelled or killed; a failure that ends the program still runs none, as now.
- **SV7 — `@std/supervise`.** Child specifications (`ChildSpec`: an id, a `TaskStart`, a restart
  policy: permanent, transient, temporary), strategies **one-for-one**, **one-for-all** and
  **rest-for-one**, restart intensity (at most `max_restarts` in `period_ms`, default 3 in 5,000 ms)
  with escalation to the parent by failing (`N0418`), shutdown in reverse start order, dynamic
  children started by other tasks through a `Supervisor` value, and an `Exit` enum over the
  built-ins' exit reasons.
- **SV8 — deadlock detection (candidate).** When every task and `main` wait on channels, selects
  without a deadline, joins or `task_wait`, and no timer, socket, child process or thread outside
  Nazm could wake one, the program fails with `N0417` naming where each waits, instead of hanging.
  Global quiescence only; a cycle among some tasks while others run is not detected. Its cost on the
  default pool is a check when the last worker goes to sleep.

`design.md` gives every rule and its reason; its Appendix A is the draft text for
`docs/user/spec.md`, not yet applied.

## Order

SV1 (handles, exit reasons, `fail_with`), SV2 + SV6 (cancellation and the unwind's deferred blocks),
SV3 + SV4 (links, monitors, delivery), SV5's reaping, SV7 (the library, pure Nazm over SV1–SV4),
SV8 last and separately, behind its A/B. The runtime slices follow `fan-in-and-start-up`'s FS1–FS4
and the allocator change, which edit the same texts (`design.md` §12).

## Authority sections touched

`docs/user/spec.md`: *Structured concurrency* (*Scopes and tasks*, *When a task starts*, *What this
model does not promise*), *Capabilities* (the `Spawn` row), *Effects* (the `spawn` row),
*Select, deadlines and cancellation* (**Cancellation**), *Scope-exit cleanup: `defer`* (**What it
is not**), *The standard library* (a thirtieth module), *Memory* (*What is not promised*,
**Deadlock freedom**), *Open → Concurrency*. `docs/internal/architecture.md`: a new section for the
runtime design and an amendment to §7.84. `docs/user/diagnostics.md` (three codes, the registry),
`docs/user/stability.md` (epoch and runtime ABI rows), `docs/user/limitations.md`,
`docs/internal/capability-matrix.md`.

## Versions

- **Semantic epoch: moves once**, for the runtime additions — new built-ins and two built-in type
  names, as `Select` moved it to 91. The toolchain written in Nazm takes **92**; the frozen seed
  stays 91 (the split the runtime ABI made at 52). `@std/supervise` moves nothing more: it is
  ordinary Nazm.
- **Runtime ABI: moves once per runtime slice**, numbers taken at merge after `fan-in-and-start-up`
  and the allocator (53 today, `rb_abi_revision` in `toolchain/pipeline/rtbox.nz`).
- **Std API:** one new module, `@std/supervise`. **Schemas:** none expected; `nazm.interface`
  is checked for the two new type names (task 1.6).
- **Diagnostic codes:** `N0638` (`task_start`'s callee is not a named function), `N0417`
  (deadlock), `N0418` (a task failed on purpose); existing codes keep their meanings for the rest.

## Capabilities

### New Capabilities
- `supervision`: tasks with exit reasons, cancellation, links and monitors inside structured
  concurrency, and a supervisor library over them.

## Impact

`compiler/builtins.nz`, `compiler/analyse.nz`, `compiler/sema.nz` (the built-ins and their checks;
`builtins.nz` stops being generated from the frozen seed), `toolchain/interp/` (the interpreter's
tasks), `toolchain/pipeline/` (lowering of the built-ins, the failure edge's deferred blocks,
`rtext.nz`, `rtbox.nz`, `rtgen.nz`), `toolchain/codegen/` (the failure edge on the Nazm code
generator), `library/std/supervise.nz` and the standard-library tables, `toolchain/commands/capdata.nz`
(the epoch), `examples/`, the scheduler suite under `toolchain/commands/tests/`, the mutation
catalogue, and the authorities above. The frozen seed is not edited: it refuses programs that use
the new built-ins, and the seed comparisons that meet them are re-pointed, listed in `tasks.md`.

## Questions only the copyright holder can answer

Each has a recommendation; nothing that depends on one is started before its answer.

**All six answered as recommended (the copyright holder, 2026-11-29: "continue next with your recommendations"):** Q1 cooperative kill in 0.12.0, stated in the limitations; Q2 `fail_with` added; Q3 deadlock detection on by default if the A/B shows at most 1% on `pingpong` and `fanin`, otherwise kept designed; Q4 `TaskHandle` and `TaskStart` reserved; Q5 no change to plain `spawn` children in 0.12.0; Q6 the toolchain's epoch and built-in table diverge from the seed's, with seed comparisons re-pointed.

- **Q1 — A kill is cooperative.** A task is cancelled at its next wait or `task_cancelled()`; one
  that computes without waiting cannot be stopped, and the supervisor's shutdown waits for it (OTP's
  `brutal_kill` has no equivalent). The alternatives cost every program: a poll at every loop back
  edge (the cost N43 removed), or the preemption signal, which Linux does not have yet.
  *Recommended:* cooperative in 0.12.0, stated in the limitations.
- **Q2 — `fail_with(message)`, a deliberate failure.** Escalation needs a supervisor to end
  abnormally, and Nazm has no way to fail on purpose; this answers part of *Open → Memory and
  values* ("Is panic an effect, an unwind, or both"): not an effect, an unwind, a failure like any
  `N04xx`. *Recommended:* add it, named after `exit_with`.
- **Q3 — Deadlock detection turns a hang into a failure.** A program that deadlocks today hangs
  forever; with SV8 it ends with status 2 and `N0417`. That changes what such programs do (nothing
  else can happen in them). *Recommended:* ship it on by default in 0.12.0 if the A/B shows no cost
  above 1% on `pingpong` and `fanin`; otherwise keep it designed.
- **Q4 — Two new built-in type names.** `TaskHandle` and `TaskStart` refuse a module's own type of
  either name (`N0331`), as `Select` did at epoch 91: a compatibility break for such programs in the
  1.0 draft. *Recommended:* accept; the names were chosen to be unlikely in programs.
- **Q5 — Should a failure also cancel plain `spawn` children?** Today a scope whose body fails waits
  for its plain tasks, which may hang forever (*When a task starts*). Cancelling them would fix that
  hang but changes stable programs whose plain tasks keep working after the body failed.
  *Recommended:* no change in 0.12.0; only linked children are killed by a failure.
- **Q6 — The first language change after the seed freeze.** The toolchain's semantic epoch (92) and
  built-in table diverge from the frozen seed's (91), as the runtime ABI did (decisions log,
  2026-11-28, small-object-allocator 5.1); every seed comparison that meets a program using the new
  built-ins differs by design and is re-pointed. *Recommended:* accept, as for the runtime ABI.
