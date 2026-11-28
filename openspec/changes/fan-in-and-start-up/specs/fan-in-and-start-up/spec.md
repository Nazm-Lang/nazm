## ADDED Requirements

### Requirement: The scheduler's changes keep every program's meaning
A program built by the released `nazm` SHALL print the same output, end with the same status and write
the same memory report under `NAZM_SCHEDULER=threads` and `NAZM_SCHEDULER=pool`, at every
`NAZM_WORKERS` from 1 to the processors online, before and after this change.

#### Scenario: The scheduler suite on the shipped runtime
- **WHEN** the programs of the scheduler, pool, select, concurrency and generic-channel tests are built by the Nazm `nazm` at `-O0` and `-O2` with each back end and run under both schedulers at 1, 2, 4 and the default number of workers
- **THEN** every run of a program agrees with every other on output, status and memory report

#### Scenario: One worker keeps its order
- **WHEN** a program runs with `NAZM_WORKERS=1`
- **THEN** no task is stolen, no worker spins and no task is preempted, and two runs print the same output in the same order

### Requirement: A channel stays one first-in, first-out queue
A channel SHALL deliver the values of each sender in the order that sender sent them and SHALL keep one
queue for all senders: no value is received before a value whose send completed before it began. A
close SHALL refuse every later send, refuse every parked sender without receiving its value, and end a
parked receiver only once the values queued before the close are received.

#### Scenario: Many producers into one channel
- **WHEN** 1 to 64 producers each send an increasing sequence into one channel of capacity 1, 2, 3, 64 or 1,024 and one or three receivers take them, 50 times at 2 and 10 workers
- **THEN** every value is received exactly once, the sum is right, and each producer's values arrive in the order sent

#### Scenario: A close while senders are parked
- **WHEN** senders are parked on a full channel and it is closed
- **THEN** each parked send returns false, none of their values is received, and the values queued before the close are all received

### Requirement: Joins and failures are unchanged
A scope SHALL join every task it started before it returns and SHALL report the first failure by the
order the tasks were started, whatever order they ended in.

#### Scenario: A failing task among a million
- **WHEN** a scope starts 1,000,000 tasks of which a few fail, and the later-started failures end first
- **THEN** the scope returns after all 1,000,000 have ended and reports the failure of the earliest-started failing task

### Requirement: Memory per blocked task does not grow
Each task blocked on a channel SHALL hold no more resident memory than before this change: at most
1,215 bytes measured as the `idle` program's resident size at 100,000 tasks against 1,000.

#### Scenario: One hundred thousand parked tasks
- **WHEN** `bench/compare/nazm/idle.nz` runs with 100,000 and with 1,000 tasks
- **THEN** the difference in peak resident memory divided by 99,000 is at most 1,215 bytes

### Requirement: The counted heap still counts everything
A program built with `--heap-limit` SHALL count every allocation the scheduler and the channels make,
cached task records included, and SHALL stop with `N0406` at its limit.

#### Scenario: Spawning past the limit
- **WHEN** a program built with `--heap-limit 256M` spawns parked tasks without end
- **THEN** it stops with `N0406` and status 2, its peak resident memory within the limit's margin

### Requirement: Speed is claimed only from a quiet window
Any statement that spawn or fan-in became faster SHALL cite a measurement made in a quiet window the
copyright holder chose, as an interleaved A/B against the merge base and then the full concurrency
round, with the load before each number recorded.

#### Scenario: The result is reported
- **WHEN** the change's numbers are written into `docs/internal/performance-log.md`
- **THEN** each carries its median, minimum, maximum and every run, the host and the load, and the A/B's base commit
