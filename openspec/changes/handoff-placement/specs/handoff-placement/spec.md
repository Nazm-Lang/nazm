## ADDED Requirements

### Requirement: Placement keeps every program's meaning
Where a pool task runs SHALL change no program's output, status or memory report: a program built by the
Nazm `nazm` SHALL agree with itself under `NAZM_SCHEDULER=threads` and `NAZM_SCHEDULER=pool`, at every
`NAZM_WORKERS` from 1 to the processors online, before and after this change.

#### Scenario: The scheduler suite on the shipped runtime
- **WHEN** the programs of `toolchain/commands/tests/sched.sh` are built at `-O0` and `-O2` with each back end and run under both schedulers at 1, 2, 4 and the default number of workers
- **THEN** every run of a program agrees with every other on output, status and memory report

#### Scenario: One worker
- **WHEN** a program runs with `NAZM_WORKERS=1`
- **THEN** no task is stolen and no helper is woken (the trace's `stolen` and `help` are 0)

### Requirement: Tasks that hand values to each other stay together
Two tasks started together by `main` that pass values through a channel SHALL run on one worker in
nearly every run: a worker whose tasks run a channel at more than about 64 operations in 20 µs is not
robbed of its unstarted tasks.

#### Scenario: A producer and a consumer
- **WHEN** `placement pair 50000` and `placement pingpong 50000` run 20 times each at the default number of workers under `NAZM_SCHED_TRACE=1`
- **THEN** the trace's `wake_across` is at most 10 in at least 18 runs of each (`sched-placement.sh`)

#### Scenario: Producers a task spawns
- **WHEN** `placement fanin 8` runs 20 times (a task spawns eight producers that send 200,000 values into one channel `main` drains)
- **THEN** the trace's `stolen` is 0 in at least 15 runs

### Requirement: Work still spreads
Unstarted tasks that would wait SHALL still be taken by idle workers: a backlog of 64 or more at once, and
a worker's queued tasks once its tasks leave its activity count at rest for 20 µs while it runs one; a
sleeping worker SHALL be woken to help when no worker spins and work may wait.

#### Scenario: Tasks that compute
- **WHEN** `placement barrier 4` runs 20 times (the pool started and asleep, `main` spawns four tasks that each wait for all four on an atomic)
- **THEN** the program ends with every task arrived, and the trace's `stolen` is at least 3 in at least 18 runs

#### Scenario: A million spawns
- **WHEN** `bench/compare/nazm/spawn.nz` runs at the default number of workers
- **THEN** its tasks run on every worker and its instruction count is no higher than before the change
