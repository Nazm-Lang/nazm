## Why

`release-0-12-0` item 1 (decided 2026-11-28) asks for a million connections on a small server,
proved, and names two runtime gaps to close first: **channel fan-in** and **task start-up**. This
change is that first half of 3.1. The second half, the million-connection run itself, needs Linux
(`linux-toolchain`) and is listed at the end of `design.md`, not designed here.

What the repository measured (`docs/internal/performance-log.md`, Apple M1 Pro, macOS 27.2):

- **Start-up.** Spawning 1,000,000 tasks in one `scope` takes 1,501 ± 31 ms (Go 271, Node 183, C#
  493, Java 590): about 1.5 µs a task, fifth of nine (*Concurrency against every installed language*,
  2026-10-19, at `0a52becf`).
- **Fan-in.** Eight producers sending 1,000,000 values into one channel of capacity 1,024 took
  845 ± 213 ms in that round (Go 67), eighth of nine and bimodal, after the lock-free hand-off of
  performance leadership 6.4. The same day's fix (`6b5d066e`, runtime ABI 50: a parked waiter is
  counted out by whoever takes it off a list) brought the median to **365.9 ms (244.7–798.3)** in a
  quiet window (*Fan-in and the four-task program after their fixes*). That is the code the 0.11.0
  runtime carries (ABI 51), so 366 ms, still 5.4× Go and still spread by a third of its mean, is the
  starting point; `release-0-12-0`'s "845 ms" is the figure before that fix.
- **Memory per blocked task** is 1,215 B (Go 2,744 B), third of nine. It must not get worse.

The causes are read from the runtime as it ships, `toolchain/pipeline/rtext.nz` (the seed's
`crates/nazm-runtime` is frozen and only its reference): one cache line written by every sender,
the receiver and every look at the waiting count; compare-and-swap retries without back-off; every
atomic sequentially consistent; a consumer that is `main`, a thread, parking on an operating-system
condition variable with no spin; and for start-up, `main` taking each worker's mutex once per
`spawn` against a worker that holds it whenever it is not running a task, nine idle workers spinning
over the line `main` writes, four process-wide counters touched per task, and a clock read per
dispatch. `design.md` gives each with its `file:line`.

## What Changes

- **FS0 — measure before changing.** Internal counters (lock-free and locked operations, failed
  compare-and-swaps, parks, wakes, signals to sleeping workers, steals, spins) printed under a new
  internal variable `NAZM_SCHED_TRACE`, and a profile of the two programs in a quiet window. The
  order of FS1–FS4 below is confirmed or changed by what FS0 shows; no fix is kept that FS0's
  counters or the A/B do not support.
- **FS1 — the channel's cache lines.** The 128-byte header becomes four 128-byte lines (read-mostly,
  enqueue, dequeue, waiting and lists); a ring of a power-of-two capacity of at least 64 maps
  neighbouring positions to different lines; `urem` becomes a mask where the capacity allows.
- **FS2 — the channel's atomics.** Sequential consistency only where the waiting-count handshake
  needs it (fences around the count), acquire and release on slots; a failed compare-and-swap uses
  the value it read and backs off with a per-target pause instruction.
- **FS3 — parking and waking.** A bounded spin before parking for a thread, and for a task whose
  worker has nothing else to run; a parked pool task woken straight from its channel wait record
  (the task in the record) instead of through the waiter table's buckets.
- **FS4 — start-up.** Spawns from outside a worker (`main`, threads) go into a per-worker lock-free
  inbox, still round robin; at most half the workers spin, with a pause and the clock read every 64
  rounds; the report-only counters (`pool_live`, `pool_peak`, `sched_spawned`) kept only when a report
  is asked for; the dispatch reads the clock only when a timed task exists; an ending task wakes a
  joiner only when one waits on that task. A recycled task record is added only if FS0's profile,
  after the allocator change, still shows the record's allocation.

Nothing a program means changes: the same output, ending and memory report under both schedulers
and every worker count (`docs/user/spec.md`, *What this model does not promise*). Each slice that
lands bumps the runtime ABI revision in `rtext.nz` (`rt_abi_revision`) with its row in
`docs/user/stability.md`. No semantic epoch, Core IR, MIR or LIR change; no code-generator change.

## Order

FS0, then FS1 and FS2 together (one channel slice), FS3, FS4. Each reaches main through its own pull
request after the allocator change (`release-0-12-0` item 5, in progress on `small-object-allocator`)
has landed, since both edit `rtext.nz`. The quiet-window measurement is one A/B and one full round
at the end, in a window the copyright holder chooses.

## Capabilities

### New Capabilities
- `fan-in-and-start-up`: the pool runtime's spawn and channel hand-off are faster, with the same
  meaning, memory per blocked task and platform coverage.

## Impact

`toolchain/pipeline/rtext.nz` (the pool, the channel, the scheduler notes, a per-target pause, the
inventory and ABI revision), `toolchain/pipeline/rtgen.nz` (the pool's hooks into the channel text, the
per-target pause), `toolchain/pipeline/tests/run.sh` (the check that `rtext.nz` equals the frozen
crate), a new contained scheduler suite under `toolchain/commands/tests/`, `docs/internal/architecture.md`
§7.84 (amendments), `docs/user/stability.md`, `docs/internal/performance-log.md`. The frozen crate,
`compiler/emit.nz` and the `runtime parity` gate are not touched. Not in this change: the
million-connection run, the netpoller and timers (listed in `design.md`), lock-free run queues,
running `main` as a task.
