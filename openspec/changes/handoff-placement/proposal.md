## Why

M3 of the 0.13 plan, item 4 of `docs/internal/language-study.md` 5.1 (target: a median within 1.3x of
the best run, keeping the inbox's spawn win): the pool's channel programs are trimodal. `pingpong`, `fanin` and `channels` land, run by
run, in about 12, about 21 or 25–60 ms, with the best time the same in every version
(`docs/internal/decisions-log.md`, 2026-12-19, *`channels` at -O2*). The median is set by which mode a run
lands in, not by the code's speed, so no A/B of those programs decides anything and the 0.12.0 notes had to
name `channels/native-O2`'s spread.

Where tasks run decides the mode. A started pool task never moves: its frames live on its worker's run
stack at fixed addresses (performance leadership 6.2), and only unstarted tasks are stolen. Two tasks that
hand values to each other through a channel are therefore either on one worker for the whole run (each
hand-off a switch on one core) or on two (each hand-off a wake across cores, and a spin or a sleep on the
side that waits). Which one is decided in the first microseconds of the run, by a race:

- `main`'s spawns go round robin to the workers' inboxes (FS4, `00fa80fa`), so the producer and the
  consumer `main` starts together are put on two workers;
- a worker that goes idle steals any unstarted task, and right after the pool starts every worker is idle
  and looking, so whether the pair ends up together depends on which worker reaches the inbox first.

## What Changes

- **Placement of `main`'s spawns.** A spawn from outside a worker still goes to a worker's inbox without
  its lock, but 64 in a row go to one worker before the next is chosen: tasks started together start
  together, and a million spawns still spread over every worker, a chunk at a time.
- **Stealing only what would otherwise wait.** An idle worker takes another's unstarted tasks when that
  worker holds a full steal's worth (64 or more), or, while it spins, when that worker's tasks have left
  its *activity count* at rest for 20 µs while it ran one. The count, on the worker's own cache line, moves
  at every 64th position of a channel its tasks use and at every spawn of its tasks. A worker whose tasks
  hand values to each other through a channel, or are still starting their siblings, is not robbed of them.
- **Helpers.** Since stealing is narrower, a sleeping worker is woken to help when no worker spins (as Go's
  scheduler keeps one spinner while there is work): by a worker that runs a task with unstarted tasks left
  behind it (once between two idle spells), by a worker that has just stolen, and by `main` at the second
  spawn of each run of 64. A helper that finds nothing to take sleeps again.
- **The trace** (`NAZM_SCHED_TRACE`, internal) counts wakes near (by a task of the same worker) and across,
  and helpers woken.
- **Runtime ABI** of the toolchain's runtime 65 → 68 (66 and 67 are claimed on other branches). No
  language, library, epoch or schema change; the seed is untouched.

## Authority sections touched

`docs/internal/architecture.md` §7.84 (an amendment), `docs/user/stability.md` (the toolchain runtime ABI
row), `docs/internal/decisions-log.md`, `docs/internal/performance-log.md`. `docs/user/spec.md`'s
scheduling bullets promise nothing about which worker runs a task and are unchanged.
