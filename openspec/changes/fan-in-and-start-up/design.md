# Design — channel fan-in and task start-up (0.12.0, 3.1 first half)

Written before the code, 2026-11-28, on branch `fan-in-start-up` from `7f8b0315`. Every line number
below is `toolchain/pipeline/rtext.nz` at that commit unless another file is named. Nothing here was
timed: the evidence is the code, the performance log's earlier quiet-window numbers and the counters
the 2026-10-19 fix recorded. A host profile was not taken this round: a contained workload
(`linux-selfbuild`) held the machine and the load average was 25–38, so `host-run` would have refused
(`contained-workload-running`) and nothing measured would have meant anything. FS0 profiles first.

## 1. Context

### What ships, and where its text lives

Since the R8 cut-over the shipped runtime is the text in `toolchain/pipeline/rtext.nz`, assembled by
`toolchain/pipeline/rtgen.nz`. The Rust crate `crates/nazm-runtime` is in the seed freeze (decisions
log 2026-11-05, rows 97 and 101; `docs/internal/seed-freeze.txt`) and is read here only as the
reference it was generated from. The parts this change concerns:

| part | `rtext.nz` | what it is |
| --- | --- | --- |
| `rt_core_TASK_RUNTIME` | 973–1070 | `nz.spawn` and `nz.scope_join`, the thread model's text |
| `rt_core_POOL_RUNTIME` | 2057–3424 | the pool: workers, queues, steal, spin, timers, task start, park, wake, join |
| `rt_core_POOL_SPAWN`, `POOL_YIELD` | 3425–3446 | the lines `rtgen.nz`'s `pool_hooked` (177–209) splices into the thread model's text |
| `rt_core_SCHED_RUNTIME` | 3447–3464 | `nz.sched_note_spawn`, `nz.sched_note_join` |
| `rt_core_CHANNEL_RUNTIME` | 3554–4477 | the one channel implementation, `nz.chq_*`, and the `Int` channel's entries |
| `rt_heap_HEAP_RUNTIME` | 11483– | the counted heap (`--heap-limit`): the allocator change's, not this one's |
| inventory, globals, ABI | 15712–16140 | `rt_globals`, `rt_inventory_declarations`, `rt_inventory_debug`, `rt_abi_revision` (51) |

`pool_hooked` turns the thread model's waits and wakes into the pool's: `pthread_cond_wait` becomes
`nz.cwait` (3186), `pthread_cond_broadcast` becomes `nz.cwake` (3300), `pthread_join` becomes
`nz.join_one` (3387), and `POOL_SPAWN` goes before `pthread_attr_init` in `nz.spawn`.

### The two benchmark programs

`bench/compare/nazm/spawn.nz`: `main` spawns 1,000,000 tasks in one `scope`, each `atomic_add`s one
shared counter. `bench/compare/nazm/fanin.nz`: `main` spawns `feed`, which spawns eight `produce`
tasks in its own `scope`, each sending 125,000 integers into one channel of capacity 1,024; `main`
itself is the consumer (`while chan_recv(c, buf) { sum += ints_pop(buf) }`). Their Go twins are
`bench/compare/go/{spawn,fanin}.go`; the full round's runner is `bench/compare/concurrency_all.sh`.

Two facts of the model shape both: **`main` is not a task** (`docs/internal/architecture.md` 7535–7536:
its waits block its own thread) and **a started task is pinned to its worker** (§7.84, *Tasks*; 6.2's
copied stacks put every task of a worker at the same addresses, so a started task cannot move).

## 2. Causes: fan-in

The 2026-10-19 counters (architecture §7.84's last amendment) after the ABI 50 fix: at least 0.995 of
each side's million operations took the lock-free path, 800–3,100 parks, 660–2,500 signals to
sleeping workers, over ten runs; median 365.9 ms, 244.7–798.3 ms. So locking is no longer the bulk:
the remaining cost is in the lock-free path itself and in how often the ends meet empty or full.

**C1 — every operation writes or reads one shared cache line.** The header is one 128-byte block
(`nz.chq_new`, 3572; layout comment 3556–3560): `dequeue` at 8, `enqueue` at 16, `waiting` at 24,
the ring pointer at 32, the mutex and condition pointers at 40 and 48, `rc` at 56. A send reads
`waiting` (4021, sequentially consistent), claims `enqueue` by compare-and-swap (3738) and reads
`waiting` again (`nz.chq_after_put`, 3970); a receive does the same on `dequeue` (4141, 3782, 3988).
Nine threads write the same line (128 bytes on Apple silicon, two 64-byte lines on x86-64, both
within the header), so every operation of the consumer — the serial end of fan-in — waits for that
line to come back from a producer's core, typically more than once.

**C2 — compare-and-swap retries without back-off.** `nz.chq_enq` (3709–3755) on a failed
compare-and-swap goes back to `look`, reloading `enqueue` and the slot's sequence with sequentially
consistent loads, and tries again at once. With eight producers a success can cost several failed
attempts, each one a transfer of the contended line. The value the failed `cmpxchg` returned is
thrown away (3738–3740).

**C3 — neighbouring slots share lines.** A slot is `{ i64 sequence, value }`, 16 bytes for an
`Int` channel (3596–3598, 3717–3730), so eight consecutive positions share a 128-byte line. Positions
are claimed one after another by different producers, and the consumer frees each, so a ring line
is written by several cores in turn. A full ring makes one transfer per value inherent (the consumer
frees slot `p mod cap`, a producer fills it for `p + cap`); the sharing between neighbours is not.

**C4 — every atomic is sequentially consistent.** Slot loads and the publishing and freeing stores
(3730, 3745, 3778, 3793), both position compare-and-swaps and every `waiting` access are `seq_cst`.
Only the handshake between `waiting` and the positions needs it (the argument in 3562–3568: a waiter
counts itself before it looks once more, an operation that went without the lock looks at the count
after). On x86-64 a sequentially consistent store is an `xchg`, a full fence, on every publish and
every free; on arm64 each `seq_cst` load after a `seq_cst` store or exchange waits for it to drain.

**C5 — the consumer is a thread, and parking costs system calls on both sides.** When `main` finds
the ring empty it takes the mutex (4165), counts itself in `waiting`, and parks on its record's
condition variable (`nz.chq_park` 3873 → `nz.cwait`, thread path 3192: `pthread_cond_wait`); no spin
precedes it. The producer that next sends sees `waiting` above zero (3970), takes the mutex (3976),
takes the record and broadcasts its condition variable (3904, through `nz.cwake` 3300–3302). A producer
parking on a full ring as a pool task takes the waiter table's bucket lock, its worker's lock and the
channel mutex (`nz.pool_park` 3271–3298); its waker walks the bucket under the bucket lock (3310–3336),
takes the worker's lock (`nz.task_wake` 3103) and signals the worker if it sleeps (`nz.pool_push`
2478–2482). While any waiter is counted every operation on the channel takes the mutex (4021–4046).

**C6 — where the producers land decides the run (the bimodality).** `feed` is a task, so its eight
`spawn`s queue on its own worker (`nz.task_start` 2963–2967); other workers reach them only by
stealing half of an unstarted queue at a time (`nz.pool_steal`, `half` at 2584) and, once started, a
producer never moves. Whether the eight contend on eight cores (C1–C3 at full strength) or take turns
on one or two (fewer transfers, more parks, C5) is decided in the first microseconds and holds for the
run — the 2026-10-19 note's "bimodal by where the producers landed". Which of the two modes is the
slow one is not known from reading; FS0 measures both (`NAZM_WORKERS` 1, 2, 4, 10; producers 1–16).

**C7 — a division per operation.** `urem i64 %e, %cap` (3729, and in `nz.chq_deq`): a 64-bit
division on every claim. Minor next to C1–C5.

Not a cause: the hand-off between two tasks (ping-pong, 0.6 µs a round trip, second of nine) — the
same ring with one producer — and the lock path, which the ABI 50 fix took off the common case.

## 3. Causes: start-up

**S1 — `main` takes each worker's mutex once per spawn, against the worker.** `main` is not a task,
so its spawns go round robin (`nz.task_start` 2971–2978) and each locks the chosen worker's pthread
mutex to queue (2986). A worker holds that same mutex for its whole scheduling loop (`nz.worker_main`
takes it at 2813 and keeps it through `look`, take, steal, spin and sleep), letting go only while a
task runs; with a task that is one atomic add, a worker is nearly always in that loop. Stealers lock it
too (2575). A contended pthread mutex goes to the kernel (on macOS the `psynch` calls, whose fairness
policy hands the lock over rather than letting the running thread take it again); FS0's profile is to
confirm what share of `spawn`'s 1.5 µs this is.

**S2 — nine idle workers spin over the line `main` writes.** With tasks that short, nine of ten
workers are idle most of the run. Each spins up to 50 µs (`nz.pool_spin` 2641–2692) scanning every
worker's unstarted count (offset 368) in a loop with no pause instruction, reading the clock every
round (2681), and on a count above one (2674) leaves the spin to steal, locking the victim (2575). The
count, both queue heads and tails, the sleeping flag (376) and the queue sequence (384) are on the
lines `nz.pool_push` writes for every spawn (2438–2486), so each spawn invalidates them in nine caches
and then meets a thief at the victim's mutex.

**S3 — four allocations and four frees per task.** The argument block (generated code,
`toolchain/pipeline/ops.nz` 3575), the task record (`malloc(192)` and a 192-byte `memset`, 2950 and
2956), the scope's handle list growing (`nz.arr_grow`, 980), and the saved-frames buffer of a task that
parks (`realloc`, 3023); the joiner frees the record (3419) and the block. Under `--heap-limit` each
allocation and free is also a sequentially consistent add on the one process-wide `nz.heap_live`
(11499, 11527). The allocator change (`release-0-12-0` item 5) owns the allocator and the counted
heap; this change only measures how much of `spawn` they still are once it lands.

**S4 — four process-wide counters per task.** `nz.pool_next` (2971), `nz.pool_live` up at start and
down at the end (2983, 3074), `nz.pool_peak` by `atomicrmw max` (2985) and `nz.sched_spawned`
(`nz.sched_note_spawn`, 3451, called by generated code for every `spawn`): each a line shared by `main`
and every worker, kept whether or not `NAZM_SCHED_REPORT` asked for the numbers they serve.

**S5 — a clock read per dispatch.** `nz.worker_main` calls `nz.pool_timers` at every `look` (2816),
and `nz.pool_timers` reads the monotonic clock first (2711) even when the worker has no timed task.

**S6 — every ending task touches the process-wide join lock while anyone joins.** An ending task
stores `done`, then reads the process-wide `nz.pool_joiners` (2930) and, if any joiner is counted,
takes the one join mutex and wakes every waiter on its condition (2933–2939). A joiner waits for its
tasks one at a time in start order (`nz.join_one` 3387–3420: counts itself at 3402, waits on the shared
condition at 3412), so while `main` waits for task *i*, every other ending task takes that lock and
wakes `main` for nothing. In `spawn.nz` most tasks are done by the time the scope joins, so this is a
smaller share there than in a scope whose tasks are still running, but it serialises every worker.

**Not causes any more**, stated so nobody redoes them: a stack `mmap`'d and unmapped per task, its
guard page and its zeroing were removed by 6.2 (runtime ABI 40: each worker has one guarded run stack,
`nz.pool_start` 2276–2286, and `spawn` makes no system call).

**Memory per blocked task (1,215 B)** is the record (192 B), the frames saved at their exact size
(3016–3033), the argument block, the channel wait record (`160 + stride` bytes with a condition variable
inside, 3825–3833) and the task's own values. None of the fixes below adds a byte to it.

## 4. How runtime text changes after the freeze (decision D1)

`openspec/changes/r3-pipeline/design.md` 179 decided it: once the crate is frozen, `rtext.nz` is the
source. Two checks still tie the text to the crate:

- `toolchain/pipeline/tests/run.sh` 54 runs `runtime_text.py --check`, which fails when `rtext.nz` is
  not the crate's texts. The first post-freeze runtime change narrows it: `rtext.nz` is the source, and
  the check stops comparing the texts it changes (the generator stays, for the history of the file's
  first form). If the allocator change has already done this when this one lands, this one follows it.
- The `runtime parity` gate (`xtask/src/checks/runtime_parity.rs`, groups `task_runtime` and
  `channel_runtime`) holds `compiler/emit.nz` to the crate line for line. It is **left as it is**:
  `compiler/emit.nz` is the self-hosted compiler's emitter, which the selfhost suite compares with the
  seed's output, so it keeps the seed's texts. The shipped runtime (`rtext.nz`) and the seed's runtime
  diverge from here on, as the seed's freeze intends.

The frozen crate's `RUNTIME_ABI_REVISION` stays 51 (the seed's runtime); `rt_abi_revision()` in
`rtext.nz` is the shipped one. The first slice verifies that no build path of the Nazm toolchain
reaches `compiler/emit.nz`'s runtime texts before relying on this.

## 5. The fixes

Each fix says what it must not break. The common list, which every slice's tests hold:

- **Meaning:** the same output, ending and memory report under `NAZM_SCHEDULER=threads` and `pool`, at
  `NAZM_WORKERS` 1, 2, 4 and the default (`docs/user/spec.md`, *What this model does not promise*).
- **Order:** a channel is one queue: values leave in the order their sends claimed positions, a
  parked sender's value enters in the order it parked; per-worker first in, first out (§7.84); with
  one worker no stealing, spinning or monitor, so the order stays exactly deterministic.
- **Cancellation:** a close refuses every later send, wakes every parked sender (refused, its value its
  own) and receiver (drained once empty); values queued before the close are still received.
- **Structured joins:** a scope joins every task before it returns, and reports the first failure by
  start order, never by finishing order.
- **The counted heap:** every byte still goes through the renamed allocator (`rtgen.nz` `count_heap`);
  `N0406` still stops a program at its limit; nothing allocated escapes the count.
- **Memory per blocked task** at most 1,215 B on the `idle` program (100,000 against 1,000).
- **Preemption:** every new function that locks, spins or touches the pool is `noinline`, so it never
  lands inside generated code's section and is never interrupted part-way (§7.84, 6.3).
- **Platforms:** macOS aarch64 and x86_64, Windows x86_64 (its pthread layer and its suspend-thread
  preemption), Linux aarch64 and x86_64 (no preemption yet); x86-64's stronger memory order makes
  acquire and release free there, so the correctness argument is checked on arm64.

### FS0 — counters and a profile first

Counters kept per worker (in the worker record, past its current 448 bytes) and per thread for
threads that are not workers, plain increments on lines their owner alone writes: lock-free and
locked channel operations by side, failed compare-and-swaps, parks and wakes by side, spins and their
outcome, signals to sleeping workers, steals and tasks stolen, joins that waited. Printed as one
`nazm-sched-trace:` line on standard error when `NAZM_SCHED_TRACE` is set — internal, not part of the
stable report formats (`NAZM_SCHED_REPORT`, `NAZM_MEMORY_REPORT` unchanged). Then, in the quiet window,
both programs under `sample` (call stacks) and the counters at `NAZM_WORKERS` 1, 2, 4 and 10, fan-in at
1, 2, 4, 8 and 16 producers. What FS0 finds orders FS1–FS4, and a fix whose cause the counters do not
show is dropped, not kept for its own sake.

### FS1 — the channel's cache lines (C1, C3, C7)

- The header becomes 512 bytes, four 128-byte lines, aligned to 128: **line 0** read after creation
  only (`cap`, `mask`, ring, stride, release, mutex, condition); **line 1** `enqueue`; **line 2**
  `dequeue`; **line 3** `waiting`, `rc`, the two lists and their tails, the spares and the old-way count
  — written only on the locked paths and by retain and release, so between parks `waiting` stays a
  shared read. The allocation asks 127 bytes more and keeps the pointer it was given at a fixed offset
  for the free; the memory report still counts one channel per `chq_new`.
- For a power-of-two capacity of at least 64, a position's slot is its index with the low bits
  rotated so consecutive positions fall on different lines (slot `(i mod L) * S + i / L` for `L` lines
  of `S` slots); it is a permutation of `0..cap`, so position `p` and `p + cap` still share a slot and
  the doubled-sequence argument (3557–3563) is unchanged. Other capacities keep the plain index.
- The index is `p & mask` where the capacity is a power of two, `urem` otherwise.
- Must not break: the close bit (62 of `enqueue`), the drained test (`nz.chq_empty` 4003, which masks
  it), `nz.chq_try` and `nz.chq_offer` (the select's look and offer use the same ring), and the
  generic channel's stride and release.

### FS2 — the channel's atomics (C2, C4)

- Slot sequence loads become `acquire`, the publishing and freeing stores `release`; the position
  compare-and-swaps `monotonic` on failure. The handshake keeps sequential consistency where it is
  needed and nowhere else: an operation that went without the lock issues `fence seq_cst` before it
  reads `waiting` (`nz.chq_after_put`, `nz.chq_after_take`); a waiter's increment of `waiting` stays a
  `seq_cst` read-modify-write followed by its one more look. The design records the argument (two
  sequentially consistent fences order the count against the position, the store-buffering shape) and
  the tests below exercise it on arm64, where it can fail.
- A failed compare-and-swap continues from the value it returned and backs off: 1, 2, 4 … 64 calls of
  `nz.os_relax`, a new per-target function (`isb` on arm64, as Rust's `spin_loop`; `pause` on x86-64),
  in the target's `switch` unit beside the other per-target instructions (`rt_switch_*`, 7774–8060;
  `rtgen.nz`'s `emit_switch`). Bounded: back-off never sleeps and never holds a lock.
- Must not break: no lost wake-up (the handshake), no value read before it is published, no slot
  reused before it is freed; Windows' x86-64 build.

### FS3 — parking and waking (C5, and C6's slow mode)

- **A bounded spin before parking.** A receiver that finds the ring empty, or a sender that finds it
  full, tries the lock-free path again up to a fixed number of times (an iteration count with
  `nz.os_relax`, about 2 µs, not a clock) before it takes the mutex. A thread (`main`, or any task under
  the thread model) always spins first; a pool task spins only when its worker has nothing else to run
  (its queues read without the lock), so it never holds its worker while others wait — the fairness
  §7.84 promises.
- **A direct wake.** A channel wait record gains the waiting pool task (in the record's padding at 8,
  so no byte is added); `nz.chq_wake` (3899) gives a record with a task to `nz.task_wake` directly
  instead of broadcasting its condition variable, which in the pool walks the waiter table's bucket
  under its lock (`nz.cwake` 3300–3340). This is a pool hook — `pool_hooked` already rewrites the
  channel text's waits and wakes — so the thread model's text and its condition variables are
  unchanged. A record without a task (a thread) is woken as now.
- Must not break: a wake arriving while the task is still parking (the `woken` flag, `nz.task_wake`'s
  `busy` path, 3114–3121), a record reused from the spares after its waiter left (the record is off
  every list before it is given back, as now), the close's wake of every record, the select's own
  waits (a selector waits on its select's event count, not on channel records; `nz.sel_signal` stays
  where it is), and the old-way waiters when no record could be had.

### FS4 — start-up (S1, S2, S4, S5, S6; S3 only if FS0 shows it)

- **An inbox per worker for spawns from outside a worker.** `main` (and any thread) still picks the
  worker round robin, but queues the task by pushing it on that worker's inbox, a lock-free intrusive
  list with one atomic exchange on its own line (a multi-producer, single-consumer queue in Vyukov's
  form); the worker moves its inbox into its unstarted queue under its own lock when it looks. A
  sleeping worker is signalled only if it is asleep: the pusher reads the worker's sleeping flag after
  its exchange with a `seq_cst` fence between, and the worker sets the flag, fences, and looks at its
  inbox once more before it waits — no lost wake. A task's own spawns still go to its worker under its
  lock, as now. The round robin moves into a counter per spawning thread (one thread, `main`, gives
  exactly today's sequence).
- **Fewer spinners.** At most half the workers spin at once (a process-wide count of spinners, taken
  and given back by compare-and-swap only when a worker becomes idle, as Go's `nmspinning`); the rest
  sleep at once. A spinner calls `nz.os_relax` each round and reads the clock every 64 rounds.
- **Report-only counters only for a report.** `nz.pool_live`, `nz.pool_peak` and `nz.sched_spawned`
  are kept only when `NAZM_SCHED_REPORT` is set, read once when the pool starts (`nz.sched_note_spawn`
  stays an entry generated code calls; its body tests the flag). The reported numbers are unchanged
  whenever they are reported.
- **The clock only for timers.** `nz.pool_timers` returns at once when the worker's timer list is empty.
- **A join wakes only its joiner.** `nz.join_one` registers itself on the task it waits for (a field of
  the record, set under the join lock, then `done` read again); an ending task, after storing `done`
  with `seq_cst`, takes the join lock and wakes only when its own record names a joiner. The
  process-wide `nz.pool_joiners` read per ending task goes. A joiner still waits task by task in start
  order, so which failure a scope reports is unchanged.
- **A recycled task record**, only if FS0's profile after the allocator change shows the record's
  `malloc` and `memset` above a tenth of `spawn`: a bounded per-thread cache (at most 256 records) of
  records the thread freed at a join, reused by its next spawn with only the fields that must start at
  zero cleared. Cached records stay counted under `--heap-limit`.
- Must not break: per-worker first in, first out (the inbox is drained in push order, behind tasks
  already queued); `NAZM_WORKERS=1`'s exact order; the steal of unstarted tasks; the monitor's view of a
  worker (switch count, running flag at 392 and 408); a joiner never freeing a record an ending task
  still touches (the ending task's last access to its record is before `done`, as now, and the joiner
  field is read before `done` is published).

### Considered and not done

- **One lane per worker in each channel** (no contention between producers at all): rejected. A
  channel is one queue (`docs/user/spec.md`, *Channels*); with lanes a value sent after another, by a
  task that learned of the first, could be received first.
- **Lock-free run queues and task states moved by compare-and-swap** (Go's `runq` and `casgstatus`):
  not in this change. FS4 takes the locks off `spawn`'s path from `main`; the worker's own lock stays
  for its scheduling and for the parking protocol, whose correctness the pool's tests rest on. Taken
  up only if the A/B shows the worker lock still dominant.
- **Running `main` as a pool task**, so the consumer in fan-in parks like a task: rejected here. It
  would move `main` from its thread's stack to a worker's 256 KiB run stack, and a program recursing
  deeply in `main` would stop with `N0408` where it ran before — taking away something programs have.
- **Moving a woken task to its waker's worker** (how Go keeps a producer and its consumer on one
  processor): impossible while started tasks are pinned to their worker's stack addresses (6.2).
- **Placing a task's spawns elsewhere than on its worker** (C6): not changed until FS0 says which mode
  of fan-in is the slow one.

## 6. Runtime ABI

Each slice that lands is a runtime contract change and bumps `rt_abi_revision()` in `rtext.nz`, with
its row in `docs/user/stability.md`'s *Runtime ABI* cell and an amendment to architecture §7.84: FS0
(the trace counters and their variable), FS1+FS2 (the channel header's layout and the slot mapping),
FS3 (the wait record's task and the direct wake), FS4 (the inbox, the spinner count, the joiner field,
the flag-gated counters). The numbers are taken at merge, after the allocator change's. New runtime
functions (`nz.os_relax`, the inbox's, the trace report) enter `rt_inventory_declarations` and
`rt_inventory_debug`, which the runtime digest covers, so object caches built against 51 are rebuilt.
No semantic epoch, interface, Core IR, MIR or LIR change; the code generators emit the same calls.

## 7. Tests that prove it correct

The 75 scheduler tests in `crates/nazm-cli/tests/` (`scheduler.rs` 11, `scheduler_pool.rs` 15,
`scheduler_default.rs` 6, `select.rs` 15, `concurrent.rs` 17, `generic_channels.rs` 9, `preemption.rs`
2) build with the seed, so they test the seed's runtime, not `rtext.nz`. Hence:

1. **A scheduler suite for the shipped runtime**, `toolchain/commands/tests/sched.sh` (contained; on the
   macOS host one program at a time through `host-run`): those 75 tests' programs, built by the
   Nazm-built `nazm` at `-O0` and `-O2` with both back ends, each run under `threads` and `pool` at
   `NAZM_WORKERS` 1, 2, 4 and the default, output, status and memory report compared across all of them.
2. **Fan-in stress:** producers 1, 2, 8, 16, 64 × capacity 1, 2, 3, 64, 1,024 × receivers 1 and 3, `Int`
   and `Chan[T]`; each producer sends its own increasing sequence, and receivers check the sum, the
   count and that each producer's values arrive in order; repeated 50 times at `NAZM_WORKERS` 2 and 10.
3. **Close and cancellation:** senders parked on a full channel when it closes are refused and their
   values never received; receivers parked on an empty one end after the drain; a close racing a
   spinning sender and receiver (FS3's spin).
4. **Select over the changed ring:** `sel_recv` and `sel_send` cases against FS1's mapped ring and FS3's
   direct wake (select tests' programs, plus one with a parked sender and a selecting receiver).
5. **Start-up and joins:** 1,000,000 tasks counted exactly; tasks spawned by tasks and stolen; a few
   tasks failing, the first by start order reported; a joiner registering before and after its task
   ends (tasks that end at once and tasks that park first); `NAZM_SCHED_REPORT` numbers unchanged.
6. **Memory:** `idle` at 100,000 against 1,000 tasks, per-task memory at most 1,215 B (resident size,
   which the contained runner and `host-run` both record — a memory, not a timing); every memory report
   balanced; a spawn loop under `--heap-limit 256M` stopped by `N0406`.
7. **Platforms:** aarch64 Linux contained (native: the weak-order check); x86_64 Linux in the amd64
   image (emulated, correctness only); Windows x86_64 on `suad` through `win-run.ps1`; macOS through
   `host-run`. The Linux self-build's corpus and interpreter agreement and the macOS self-build's fixpoint
   rerun once, since every program the toolchain builds carries the runtime.
8. **Mutants** for each mechanism, with their killers in the suite (the mutation campaign law):
   the fence before reading `waiting` removed; the sleeping-flag check after the inbox push removed; the
   joiner field ignored; the spin taken by a task whose worker has others queued; the slot map made not
   a permutation.

## 8. Measurement, in a quiet window the copyright holder chooses

No agent times anything; the numbers come from one window (`docs/internal/performance-log.md`'s rules:
load below 2 before each measurement, no cargo, rustc or nextest running, the load recorded).

- **A/B first.** The release `nazm` of the merge base and of the change, the same sources built
  `--opt-level 2`, run interleaved in one `hyperfine -N --warmup 3` call: `fanin` 20 runs at 1, 2, 4, 8
  and 16 producers and `NAZM_WORKERS` 2, 4 and the default; `spawn` 10 runs; `pingpong` and `idle` as the
  guard against a regression (hand-off 0.60 µs a round trip, 1,215 B a blocked task). Reported as median,
  minimum and maximum and every run, so a bimodal result shows as one.
- **Then the full round**, `bench/compare/concurrency_all.sh NAZM OUT --wait` (Nazm, Go, Rust, C, C++,
  Java, C#, Node, Python; `spawn`, `pingpong`, `fanin`, `idle`, `httpd`, `primes`), the same table as
  2026-10-19 with a column for that round.
- **Where** is the holder's decision (H1 below): today's rules let a Nazm-built program run on the
  macOS host only through `host-run`, which records memory and no timing, and benchmarks built without
  a heap limit only contained — whose image has none of the other languages.
- **No target is promised before FS0.** The aims, to be checked against FS0's numbers: fan-in below
  Rust's 146 ms (second of nine) and no longer bimodal; `spawn` below Java's 590 ms (fourth); memory per
  blocked task no higher. Nothing is claimed that the window did not measure.

## 9. What a million connections then needs (3.1, second half — listed, not designed)

From the same reading of `rtext.nz`; each is a scheduler or netpoller limit that the fan-in and start-up
work does not touch:

1. **Timers.** Each worker keeps timed tasks in a linked list that `nz.pool_timers` walks whole at every
   dispatch (2709–2767): a deadline on every connection makes every scheduling decision linear in the
   connections. A timer heap or hierarchical wheel per worker.
2. **The waiter table.** 256 buckets keyed by a condition variable's address (`nz.pool_bucket`
   3128–3136), walked in `nz.cwake` and `nz.pool_unwait`: a million parked tasks make chains of about
   4,000. FS3's direct wake through the record, extended to the network's wait records.
3. **Network waits.** A 256-byte wait record per handle with its own pthread mutex and condition
   (`nz.net_waitrec`, around 6424), the process-wide handle-table lock (`nz.os_acquire`) on every wait, a
   one-shot re-arm system call per wait (`nz_net_arm`, `EV_ONESHOT` in the `KQUEUE` text 8772–; `EPOLL`
   8851–), and one reactor thread waking through the waiter table. Needed: registration once per handle,
   readiness bits in the handle's slot, a wake straight to the waiting task, and polling from idle
   workers (or one poller per few workers) instead of a single thread.
4. **Memory per idle connection.** A budget to fit a million in the 4 GiB container of decision (c),
   kernel socket buffers included: the task's saved frames, record and wait record, and `@std/http`'s
   per-connection buffers allocated only while a request is being read.
5. **Accepting.** One listening socket per worker (`SO_REUSEPORT`), a backlog that holds a burst, the
   file-descriptor limit raised at start or the refusal documented, and `spawn` per connection at FS4's
   cost.
6. **Preemption on Linux** (`rt_platform_NO_PREEMPT` today): a handler that computes holds its worker,
   which latency percentiles under load would show.
7. **TLS and the thread-per-task policy** (N106): check that a server using `@std/tls` keeps the pool, or
   a million connections are a million threads.
8. **The run itself**, as `release-0-12-0` decision (c) set it: idle and active connections, memory,
   latency percentiles, about 17 source addresses, raised limits, the laptop and the caps named.

## 10. Coordination with the allocator change

Another change (`small-object-allocator`) edits `rtext.nz` at the same time. This one touches only:
`rt_core_POOL_RUNTIME` (2057–3424), `rt_core_SCHED_RUNTIME` (3447–3464), `rt_core_CHANNEL_RUNTIME`
(3554–4477), the `rt_switch_*` texts (7774–8060, for `nz.os_relax`), `rt_globals` (15712–),
`rt_inventory_declarations` (15771–), `rt_inventory_debug` (15840–) and `rt_abi_revision` (16140); in
`rtgen.nz` `pool_hooked` (177–209) and the switch unit's emission; and `tests/run.sh` 54. It does not
touch `rt_heap_*`, `rt_core_SMALL_RUNTIME`/`rt_heap_SMALL_RUNTIME`, the sequence and string texts, or
the code generator. Conflicts are expected only in the inventory, the globals and the ABI number, and
are resolved by rebasing onto the allocator's merge. S3 is measured after that merge, not changed before.

## 11. Decisions for the copyright holder

- **H1 — where the quiet-window measurement runs.** (a) On the macOS host, as every earlier concurrency
  round: needs the holder's permission to time benchmark programs there, built with `--heap-limit 2G`
  and each run through `host-run` (whose report would then carry the time), since the R6 rule today takes
  no timing from a host run and keeps benchmarks built without a limit contained; or (b) in the contained
  Linux image with Go, Node, Java, .NET and Python added to a benchmark image: no rule changes, but its
  numbers are Linux's under Docker and not comparable with the 2026-10-19 macOS table. Recommended: (a),
  for the comparison with the earlier rounds, and (b) later for the million-connection run, which is
  Linux in Docker by decision (c) anyway.
  **Decided (a) (the copyright holder, 2026-11-29: "continue next with your recommendations"):** benchmark programs built with `--heap-limit 2G` are timed on the macOS host,
  one at a time through `host-run`, in a quiet window; programs built without a limit stay contained.
- **H2 — a correction, not a choice.** `release-0-12-0`'s item 1 gives fan-in as 845 ms; the code it
  describes measured 365.9 ms median (244.7–798.3) after the same day's fix. The proposal's text is the
  holder's to correct; this change starts from 366 ms.
