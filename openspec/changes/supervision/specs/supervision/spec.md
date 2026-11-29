## ADDED Requirements

### Requirement: A task's end is a value
A task started with `task_spawn`, `task_spawn_linked` or `task_spawn_trapped` from a `TaskStart` SHALL
end with exactly one exit reason — normal, failed (with the failure's code and message), cancelled, or
killed by a link (with the linked task's id and the original failure) — readable through its
`TaskHandle` after it ends, under the interpreter and under both schedulers alike
(`docs/user/spec.md`, *Supervision*, to be added; `design.md` §4).

#### Scenario: A failure is contained and read
- **WHEN** a handle task fails with an integer overflow and its spawner calls `task_wait` on its handle
- **THEN** `task_wait` answers `2`, `task_exit_code` answers `"N0400"`, and the program continues

#### Scenario: An unobserved failure is not lost
- **WHEN** a handle task fails and nothing waits for it, monitors it or traps it before its scope's closing brace
- **THEN** the program ends at that brace with the task's diagnostic and status 2, as a `spawn` task's failure does

#### Scenario: `spawn` is unchanged
- **WHEN** a program that uses only `spawn` has a task that fails
- **THEN** the program ends at the scope's closing brace with that diagnostic, running no deferred block, as before this change

### Requirement: A start is checked as a spawn
`task_start(f, args…)` SHALL be accepted exactly when `spawn f(args…)` would be, and SHALL refuse a
first argument that is not a named function written by name with `N0638`.

#### Scenario: A closure is refused
- **WHEN** a program calls `task_start(fn(x: Int) -> Int { x }, 1)`
- **THEN** `nazm check` reports `N0638` naming the closure

#### Scenario: An argument that may not cross is refused
- **WHEN** a program calls `task_start(work, xs)` with `xs` a `Vec[Int]`
- **THEN** `nazm check` reports `N0321`

### Requirement: Cancellation unwinds at a wait
`task_kill` SHALL cancel a task at its next wait or `task_cancelled()` call; the task SHALL unwind,
releasing its values, running its deferred blocks, and killing or cancelling the tasks of every scope it
leaves before joining them (`design.md` §5).

#### Scenario: A parked receiver is killed
- **WHEN** a handle task blocked in `chan_recv_of` on an empty channel is killed
- **THEN** its exit is cancelled, its deferred blocks have run, and the memory report is balanced

#### Scenario: A failure during cleanup is reported
- **WHEN** a deferred block fails while a cancellation unwinds its task
- **THEN** the task's exit is failed with that failure, not cancelled

### Requirement: Links follow the scope tree
A link SHALL exist only between a task and a child it started with `task_spawn_linked` or
`task_spawn_trapped`; a linked child's abnormal end not caused by the spawner SHALL kill the spawner,
and the spawner leaving the child's scope abnormally SHALL kill the child before the join. No task SHALL
outlive the scope it was started in (`design.md` §6).

#### Scenario: A linked failure kills the group
- **WHEN** one of three children started with `task_spawn_linked` fails
- **THEN** the spawner is killed by the link, its other two children are killed as its scope is left, and each exit names its cause

#### Scenario: A trapped child is reported, not fatal
- **WHEN** a child started with `task_spawn_trapped(tasks, s, exits)` fails
- **THEN** its id arrives on `exits` and the spawner keeps running

### Requirement: Monitors deliver without waiting
`task_monitor(t, c)` SHALL deliver `t`'s id on `c` exactly once when `t` ends, at once if it has ended,
and the delivery SHALL never make the ending task wait, whatever `c`'s room.

#### Scenario: Delivery into a full channel
- **WHEN** a task monitored through a full channel of capacity 1 ends
- **THEN** it ends at once, and its id is received after the value already queued

### Requirement: Supervisors restart within an intensity
`@std/supervise`'s `sup_run` SHALL restart children by their policy and strategy (one-for-one,
one-for-all, rest-for-one), and SHALL, when a restart would exceed `max_restarts` within `period_ms`,
stop its children in reverse start order and fail with `N0418` (`design.md` §10).

#### Scenario: One-for-one
- **WHEN** a permanent child of a one-for-one supervisor fails once
- **THEN** that child alone is started again from its `TaskStart`, on fresh copies of its arguments

#### Scenario: Escalation
- **WHEN** a child fails four times within 5,000 ms under the default intensity
- **THEN** the supervisor stops its other children in reverse order and fails with `N0418`, which its own supervisor, or `main`, sees as a failure

### Requirement: Deadlock is reported, not hung (candidate)
If adopted (`proposal.md`, Q3), a program in which every task and `main` wait on channels, selects
without a deadline, joins or `task_wait`, with no timer, socket, child-process or foreign wait pending,
SHALL fail with `N0417` naming where each waits, under every scheduler and the interpreter
(`design.md` §11).

#### Scenario: Two tasks wait for each other
- **WHEN** two tasks each receive from a channel only the other sends on, and `main` joins them
- **THEN** the program ends with status 2 and `N0417`, listing the two receives and the join

#### Scenario: A pending timer is not a deadlock
- **WHEN** every task waits but one waits in `chan_select_until` with a deadline
- **THEN** no `N0417` is reported
