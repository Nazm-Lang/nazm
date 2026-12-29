# Design — channel hand-off placement (0.13, M3)

Branch `handoff-placement` from `7345d622` (SV8's merge). Every name below is
`toolchain/pipeline/rtext.nz`'s pool text (`rt_core_POOL_RUNTIME`) unless another file is named. Nothing
here was timed: the evidence is the scheduler's trace (`NAZM_SCHED_TRACE`), the instructions retired that
`cargo xtask host-run` reports, and how many runs of many land in each mode. Timing is the main session's,
in a quiet window.

## 1. The mechanism as it is

- A pool task's frames live on its worker's run stack at fixed addresses (performance leadership 6.2), so
  a task that has started never changes worker. Only unstarted tasks are stolen (`nz.pool_steal`, half of
  a victim's unstarted queue, at most 64).
- A spawn from a task goes on its own worker's unstarted queue; a spawn from `main` or any thread goes
  round robin, one spawn a worker, onto that worker's inbox (FS4, `00fa80fa`), and the worker is signalled
  only if it sleeps (`4e35b066`).
- An idle worker steals first (any victim with one unstarted task or an inbox not empty), then spins for
  50 µs (`nz.pool_spin`: its own queues, or another worker with more than one unstarted task), then sleeps.
- The pool starts at the first spawn, so every worker is idle and looking at that moment.

So the tasks `main` starts together — the producer and consumer of `channels`, the two players of
`pingpong` — are put on two workers by the round robin, and are brought together only when an idle worker
steals one before its own worker has drained its inbox. That race is the mode. In `fanin`, `main` starts
one task (`feed`), which spawns the producers on its own worker, and the idle workers' steals spread them.

## 2. What the trace showed before the change

A run's mode is read from its trace: how many workers ran at least 5% of its task parks (`1w`, `2w`, …),
and `z` when its workers went to sleep 200 times or more. On `main` (`7345d622`), 60 runs of each,
interleaved with the change's, on a host loaded by other work (load about 10):

- `channels` and `pingpong`: `1w` in 19–28 runs of 60, `2w` in the rest. In a `2w` run `spin_found`
  equals the parks (33,249 of 33,329; 199,762 of 199,902): every hand-off crosses cores and the waiting
  side spins for it. Instructions: 91 M against 363 M (`channels`), 426 M against 693 M (`pingpong`).
- `fanin 8`: `1w` in 3–6 runs of 60; most runs spread over 6–8 workers with sleeps (`6wz`–`8wz`), the
  producers' claims failing 0.6–1.3 million times (`cas_failed`) against none in a `1w` run. `stolen` is
  7–11: the producers `feed` spawned on its own worker were taken by the idle workers.
- `fanin 16`: spread over 1 to 10 workers, `stolen` 15–23.

So the mode is placement: the round robin splits the pairs, and the steals at start-up decide whether
they meet again and whether `fanin`'s producers are spread.

## 3. Decisions

Each was tried and kept or changed on the trace's evidence (Section 6 has the rounds: `chunk`, then `v1`
to `v5`; the shipped code is `v5`).

**D1 — `main`'s spawns 64 at a time to one worker.** `nz.task_start` takes `(k >> 6) mod workers` for the
`k`-th spawn from outside a worker, in place of `k mod workers`. Tasks started together start on one worker;
the inbox, its handshake and its one signal are unchanged, so the spawn path costs what it did (one shift
more). A million spawns still reach every worker, 64 at a time. 64 is one steal's worth (D2). Alone (round
`chunk`) this does not end the race: the workers looking at start-up still steal one of the pair.

**D2 — steal only from a worker whose tasks are quiet.** Every worker record (now 832 bytes) has an
*activity count* at offset 704, on a line of its own, which only the worker's own thread writes: a
channel's send and receive move it at every 64th position of the channel (`nz.chq_enq`, `nz.chq_deq` call
`nz.pool_note_chan`, which finds the worker through `@nz.cur_task`; nothing on a thread that is not a pool
task's), and a task's own spawn moves it (`nz.task_start`, under the worker's lock). An unstarted task on
another worker is then taken:

- at once when that worker holds a full steal's worth (64 unstarted tasks or more) — a backlog no small
  group of tasks that talk to each other makes (`nz.pool_steal`, the idle worker's first look);
- by a spinner, from a worker whose activity count has not moved for 20 µs, watched from a moment it was
  running a task (`nz.pool_spin`). The spinner keeps, in its worker's frame, two words per worker: the
  count plus one when first seen (0: not watched) and the time; it starts watching only when the running
  flag (offset 408) is 1, so a worker still waking from a sleep, which will take its own tasks, is not
  robbed. A time is written only with a clock read in that spin (every 64 rounds, as before).

A channel's 64th position comes every 64 operations, so a worker counts as busy with channels while its
tasks run a channel at more than about 64 operations in 20 µs (3 million a second): the pair of `channels`
and `pingpong`, the producers of `fanin`. A task that computes (or sends now and then) leaves its queued
siblings to a spinner after 20 µs; the monitor's 10 ms preemption is unchanged. Rounds `v1` (a key of the
switch count instead, so any worker switching tasks kept them) kept the pairs together but let `fanin`'s
producers go, since one producer runs for tens of microseconds between parks; `v2` (the activity count,
watched from any moment) let a spinner start watching a worker still waking, and then rob it the moment it
ran; `v3` fixed that; `v4` added the spawn to the count, as `feed`'s sixteen spawns took about 20 µs.

`nz.pool_take_half` is the old steal's second half, factored out: it locks the victim, drains its inbox,
cuts half, unlocks it, then locks the thief to append — never two locks at once, as before.

**D3 — helpers.** With stealing narrower, work can wait on a busy worker while others sleep (before, the
idle workers looking at start-up covered it by chance, and later nothing did: a task's own spawns never
woke anyone). `nz.pool_help` wakes one sleeping worker when no worker spins (`nz.pool_rouse`,
`nz.pool_push`'s rule: under its lock, its flag cleared, counted in first if its sleep was untimed, SV8);
the woken worker spins, and steals by D2 or sleeps again. It is called:

- by a worker about to run a task with unstarted tasks left behind it (its count at 368, or its inbox),
  once between two idle spells (a flag at 424, cleared when it goes idle) — `v1`'s call at every such
  take woke a helper 3,128 times in a million spawns;
- by a thief that has just taken tasks (the victim may hold more): a cascade, each thief waking the next;
- by `main` at the second spawn of each run of 64 (`v5`): the worker may already be running the first,
  and `main`'s later spawns land in its inbox with nobody looking (`v4` left `barrier 4`'s tasks on one
  worker in 2 runs of 20 that way).

`@nz.pool_idle` keeps two counts on a 128-byte line of their own: spinning (offset 0, each spin's entry and
exit) and sleeping (8, from a worker's mark to its running again). Both are hints.

- by the monitor (`nz.pool_watch`), for a worker one task has held for 10 ms while others wait; the
  worker's asked-to-yield flag (416) also lets a spinner take its unstarted tasks at once, whatever its
  activity count does.

The first version left the last one out, holding that a helper is never needed for a program to go on because
preemption is. That is false on Linux and Android, which have no preemption: a helper that spun its 50 µs
without taking anything slept for good, and a task looping until one behind it had run looped for ever. The
contained scheduler suite caught it on 2026-12-29 (`scheduler_pool.a_long_loop_yields_its_worker_to_tasks_waiting_behind_it`,
4 of about 3,500 runs).

**D4 — the trace** counts 18 `wake_near` (a parked task woken by a task of its own worker), 19
`wake_across` (by another worker's task or by a thread) and 20 `help` (helpers woken); the block had room
for 30 counts, and the report's buffer is 1,024 bytes. `toolchain/commands/tests/sched.sh` checks the
longer line.

## 4. What is not changed

The channel (SV8's `nz.chq_send_slot`, `nz.chq_recv_slot`, the `_try` paths) and its handshake; the inbox
and its sleeping-flag handshake; per-worker first in, first out; one worker's determinism (no spin, no
steal, no help with one worker); preemption; joins; deadlock detection's counts (`nz.pool_rouse` counts in a
worker woken from an untimed sleep exactly as `nz.pool_push` and `nz.pool_inbox` do).

## 5. Risks

- **CPU-bound tasks spawned together by `main`** now start on one worker and are spread by helpers and
  thieves in a cascade (each thief wakes the next) about 20 µs plus a wake per step, where the round robin
  put them on their workers at once. `main`'s own call at the second spawn of a run covers a worker
  already busy when the rest arrive. The main session's timed A/B includes `primes` for this.
- **A loaded host** can deschedule a worker's thread for more than 20 µs while it runs a hand-off task;
  a spinner then takes the other task, and that run is split as before. The trace shows it.
- **A worker whose tasks run a channel fast keeps its unstarted tasks**, even if spreading them would
  help — say tasks that each compute a little and send a lot. They run in turn on that worker, preempted
  every 10 ms, until a spinner sees the count rest for 20 µs.
- **The activity count costs** a compare per channel operation and, every 64th, a call that reads
  `@nz.cur_task` and writes the worker's own line; a spawn from a task writes it under the lock it holds.

## 6. The rounds

Each round: the benchmarks built at -O2 by `main`'s `nazm` and codegen with the round's pipeline, run
through `cargo xtask host-run` interleaved with `main`'s builds, 20–60 runs a program under
`NAZM_SCHED_TRACE=1` (modes) and 10–20 without it (instructions). The host was loaded by other work
throughout (load 9–11, and 44–77 in round `v5`), recorded per run.

| round | what | `channels` | `pingpong` | `fanin 8` | `fanin 16` | `spawn` signals / helpers |
| --- | --- | --- | --- | --- | --- | --- |
| `main` (rounds 1–4) | | 19–24 / 60 | 17–28 / 60 | 3–6 / 60 | 5–9 / 30, 21 / 60 | 727–2,575 / – |
| `chunk` | D1 alone | 25 / 60 | 31 / 60 | 4 / 60 | 2 / 30 | 2,833 M instructions |
| `v1` | busy = switch count moved; help at every take | 60 / 60 | 58 / 60 | 12 / 60 | 6 / 30 | 11,114 / 3,128 |
| `v2` | busy = activity moved, watched from any moment; help once a spell | 32 / 60 | 34 / 60 | 13 / 60 | 2 / 30 | 610 / 256 |
| `v3` | watched only from a moment the worker runs a task | 60 / 60 | 60 / 60 | 54 / 60 | 20 / 30 | 606 / 222 |
| `v4` | a task's spawn moves the count | 60 / 60 | 59 / 60 | 54 / 60 | 51 / 60 | 646 / 263 |
| `main` (round 5, load 44–77) | | 46 / 60 | 40 / 60 | 47 / 60 | 35 / 60 | 727 / – |
| `v5` | `main` helps at the second spawn of a run (shipped; round 5) | 60 / 60 | 59 / 60 | 59 / 60 | 54 / 60 | 659 / 386 |

Each cell is the runs in which one worker ran the tasks' parks (`1w` or `1wz`). Under round 5's load the
idle workers of `main`'s builds seldom ran in time to steal, so `main` split less; `v5` kept the tasks
together whatever the load. The instruction counts are in `docs/internal/performance-log.md` (2026-12-21,
*channel hand-off placement*).
