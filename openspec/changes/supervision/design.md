# Design — supervision: exit reasons, cancellation, links, monitors and `@std/supervise` (0.12.0, 3.2)

Written before the code, 2026-11-29, on branch `supervise-spec` from `5d943e66`. Specification and
design only: nothing here is implemented, timed or run. The form is the copyright holder's
(`release-0-12-0`, decision (b)): a library, `@std/supervise`, over links, monitors and exit
reasons; no new syntax; no epoch for the supervisors themselves. Every detail below is decided on
recommendation and logged in `docs/internal/decisions-log.md` (rows dated 2026-11-29, `supervision`);
the questions only the holder can answer are in `proposal.md`.

## 1. Context: what exists

From `docs/user/spec.md` and `docs/internal/architecture.md` at `5d943e66`:

- **Tasks.** `spawn f(args);` is a statement, only inside `scope { … }` (`N0320`); `f` is a named
  function; its arguments must be values that may cross into a task (`N0321`): `Int`, `Bool`, `Str`,
  the numbers, `Chan`, `Chan[T]`, `Atomic`, `OsHandle`, capabilities, and records and enums of them.
  A function value may not cross (`N0321`, *Function values*, **Tasks**); neither may `Vec`, `Bytes`,
  `Box`, `Chain` or `Select`. A task's result is discarded: results travel through channels.
- **Joins.** A `scope` does not finish until every task spawned in it has; nothing is detached
  (*Scopes and tasks*, **Joining**). The closing brace waits even when the body failed.
- **Failure.** A run-time failure (`N04xx`) in a task ends **the whole program**, at the scope's
  closing brace, with exit status 2; the first failure by start order is reported, and the body's
  wins over a task's (*Scopes and tasks*, **Error propagation**; *How the compiled program does
  this*). On the hosted LLVM targets a failure is a forced unwind (`nz.raise`, architecture's
  failures section, 4.2): every frame that owns something lands once and releases it, and a task's
  body is entered through an `invoke` whose landing pad stops the unwind at the task's entry. The
  other backends keep the failure bit and an extra exit per function, which releases the same values.
- **Cancellation** is closing a channel, observed where a task waits; "a sibling's failure cancels
  nothing" (*Select, deadlines and cancellation*, **Cancellation**).
- **`defer`** runs on every way out of its block — end, `return`, `?`, `break`, `continue` — and not
  on a failure: "A failure that stops the program runs no deferred block" (*`defer`*, **What it is
  not**).
- **The scheduler** (§7.84, §7.107): by default a pool of workers, a task pinned to its worker, a
  waiting task parked; `NAZM_SCHEDULER=threads` gives a thread per task; the interpreter runs a
  thread per task. The scheduler never changes what a program means. `main` is not a task: its waits
  block its own thread.
- **Authority.** `spawn` needs a `SpawnCap` held at the site and has the `spawn` effect; authority
  enters a task only as an argument; capabilities are shareable and unrevocable.
- **Handles a scope keeps.** The thread model's `nz.spawn` appends each task to the scope's handle
  list (`nz.arr_grow`), and the joiner frees each record at the closing brace
  (`fan-in-and-start-up` design §3, S3), so a scope that lives as long as the program keeps every
  task it ever started until it closes.

## 2. Why it is not enough

A server is one long-lived scope. Today one handler's overflow ends every connection; a handler
blocked on a peer that never answers cannot be stopped except by closing a channel it does not
wait on; nothing restarts an acceptor whose listener hiccuped; and the scope's handle list grows
with every connection served. None of this is fixable in a library over today's primitives: a
library cannot observe a task's end, cannot contain its failure, and cannot stop it.

## 3. What must not change

- **Every existing program means what it meant.** `spawn` keeps its rules; a plain task's failure
  still ends the program at the join, running no deferred block; a scope whose body fails still
  waits for its plain tasks. Everything new is reached only through new built-ins.
- **Structured concurrency.** No task outlives the scope it was started in (§6.3).
- **The scheduler does not change meaning.** Pool, threads and interpreter agree on output, ending
  and memory report for every new built-in, at every worker count.
- **Authority stays visible.** Starting a task needs a `SpawnCap`; nothing new is ambient.
- **No syntax.** Only built-ins, two built-in type names and a library.
- **Memory per blocked plain task** (1,215 B, `fan-in-and-start-up`) does not grow by more than the
  one word §12 names, measured.

## 4. Task handles and exit reasons

### 4.1 A start, then a spawn

A library cannot name the user's function in a `spawn` statement, and a function value may not
cross into a task. The restart recipe is therefore a value of its own, Erlang's `{M, F, A}`:

- `task_start(f, a1, …, an) -> TaskStart` — `f` written by name; checked **exactly as
  `spawn f(a1, …, an)` is**: `f` a named, non-generic, non-foreign function (else `N0638`, below);
  the arguments its parameters' types; each argument a value that may cross into a task (`N0321`);
  authority as for a `spawn` of `f` (a function without a declared set needs its effects' authority
  where the start is made, `N0369`). Making a start starts nothing, needs no `SpawnCap` and has no
  effect.
- A `TaskStart` holds `f` and a copy of each argument (values copied, handles shared, as a `spawn`'s
  argument block). It is a counted handle with an atomic count, like `Chan`: it may cross into a task
  and through a channel, has no equality, and is immutable — there is nothing to race on.
- `task_spawn(tasks: SpawnCap, s: TaskStart) -> TaskHandle` starts a task running `f` on **fresh
  copies** of the start's arguments (each retained again), inside a `scope` written in the same
  function (`N0320`, the same meaning: a task started outside a scope). It has the `spawn` effect and
  needs the `SpawnCap` passed — the same authority as `spawn`. One start may be spawned any number of
  times; that is what a restart is.

Why not `let t = spawn f(x)`: it is new syntax (`spawn` is a statement), and it still would not
give a library a recipe it can run again. Why not a closure: it cannot cross into a task, and a
nested supervisor runs in its own task. Why a built-in type and not `fn() -> Int`: a function type
cannot say "captures nothing and every argument may cross", and the checker can only prove that where
the function is named.

### 4.2 The handle

`TaskHandle` is a counted handle (atomic count) to the task's **exit block**: the task's id, its
state and, once it has ended, its exit reason. It may cross into a task and through a channel, has
no equality (`N0304`) and no representation a program can read. It is the authority over that task:
whoever holds it may wait for it, read its exit, monitor it and kill it (§9). It outlives the task:
after the join it is a record of how the task ended, freed with its last copy.

**Ids.** `task_id(t) -> Int` and `task_self() -> Int`: a number per task, unique for the life of the
process and never reused (a 64-bit counter); `main` is `0`; plain `spawn` tasks have ids too. An id is
data, not authority: it identifies a task in a message and can kill nothing. Handles have no `==`, so
a supervisor matches deliveries to children by id.

### 4.3 Exit reasons

| Kind (`task_exit_kind`) | When | `task_exit_code` / `task_exit_message` | `task_exit_by` |
| --- | --- | --- | --- |
| `0` running | not ended yet | `""` / `""` | `-1` |
| `1` **normal** | `f` returned | `""` / `""` | `-1` |
| `2` **failed** | a run-time failure in the task, `fail_with` among them | the code (`"N0400"`) / the diagnostic's text, location included, as the program would have printed it after `error[…]: ` | `-1` |
| `3` **cancelled** | `task_kill`, or a cancellation of the scope it was in (§5.4) | `""` / `""` | `-1` |
| `4` **killed by a link** | a linked task ended abnormally (§6) | the **original** failure's code and text, carried along the links | the id of the linked task whose end killed it |

`task_wait(t) -> Int` waits until `t` has ended and answers its kind; `task_exit_kind(t)` answers at
once, `0` while running. The normal result is not carried: results travel through channels, the one
mechanism (*Scopes and tasks*, **Result propagation**), and an exit reason is about how a task ended,
not what it computed.

**In Nazm types.** The built-ins speak `Int` and `Str`, as the `os_` built-ins do and `@std/ioerror`
types them; `@std/supervise` gives the type:

```nazm
pub enum TaskExit {
    Normal,
    Failed(code: Str, message: Str),
    Cancelled,
    Killed(by: Int, code: Str, message: Str),
}
pub fn sup_exit(t: TaskHandle) -> Option[TaskExit]   // None while it runs
pub fn sup_await(t: TaskHandle) -> TaskExit          // waits
```

It may cross into a task. No reserved name enters the prelude (`N0363` would forbid a program's own
`Exit` or `TaskExit`), and a program that never imports `@std/supervise` sees no new type but the two
built-in names.

### 4.4 Containment, and no lost failure

A handle task's failure ends **that task**, not the program — its exit is *failed* — provided the
failure is **observed**: by `task_wait`, or `task_exit_kind` or `sup_exit` answering *failed*, on its handle, by a monitor's
delivery (§7), or by a trapped link's delivery (§6). At the scope's closing brace a handle task that
failed and was never observed is reported exactly as a plain task's failure is: it ends the program
with its diagnostic, the first by start order. So a program that starts handle tasks and ignores
them behaves as one that used `spawn`, and no failure is silently lost.

### 4.5 A failure on purpose: `fail_with`

`fail_with(message: Str) -> Int` fails the calling task — or `main` — with `N0418`, *a task failed:
MESSAGE*. It never returns; like `exit_with` it is written `Int`. It is an ordinary failure: it
unwinds, ends the program from `main` or a plain task, and is a *failed* exit from a handle task. No
effect and no capability: a trap is not an effect (*Effects*, **Not effects**). A supervisor
escalates with it (§10.5). Holder question Q2.

## 5. Cancellation

### 5.1 Who and how

`task_kill(t: TaskHandle) -> Bool` requests that `t` be cancelled: `true` if it had not ended,
`false` if it had (nothing happens). No capability beyond the handle and no effect, as `chan_close`
needs none for its channel. It does not wait; `task_wait(t)` after it waits for the end.

### 5.2 Where it is observed

A request sets a bit in the task's state word and wakes the task if it is parked. The task observes
it at its **next wait or at once if it is waiting**: a channel send or receive (both kinds), a select
(`chan_select_of`, `chan_select_until`, `sel_wait`, `sel_wait_until`), a scope's join, `task_wait`,
`time_sleep_ms`, a socket, file or child-process wait that parks, and `task_cancelled()`, which
answers `true` without unwinding so a task that computes can stop itself at a point of its choosing.
A task that computes without waiting is not interrupted (holder question Q1). These are exactly the
places a closed channel is observed today, plus the join and the sleep.

### 5.3 What it does

An observed cancellation **unwinds** the task from the wait, as a failure does: the wait does not
return; every frame releases what it owns (the failure edge, §1); every deferred block registered on
the way runs (§5.5); every `scope` the unwind leaves cancels its children and joins them (§5.4); the
task ends *cancelled* (or *killed by a link*, §6). A socket wait is withdrawn from the reactor and a
parked channel wait record taken off its list, as a close does; a value a cancelled send held is
released, never sent.

**Waits inside the cleanup.** Once a task is unwinding, its waits — in a deferred block, or a scope's
join — are not cancelled again: cleanup may send a last message or close a socket. A deferred block
that then waits forever holds the task forever, as any blocked task does; the supervisor's shutdown
waits for it (§10.4).

**A failure during the unwind wins.** If a deferred block fails while a cancellation unwinds, the
exit is *failed* with that failure: a failure is never hidden behind the cancellation that led to it.

### 5.4 Cancellation and scopes

When a task's body leaves a `scope` abnormally:

| leaving by | linked and trapped children (§6) | other children (`spawn`, `task_spawn`) |
| --- | --- | --- |
| a failure | killed (*killed by a link*, carrying the failure), then joined | joined, as today (holder question Q5) |
| a cancellation or a kill | killed, then joined | cancelled, then joined |

A cancellation thus reaches the whole subtree below the cancelled task, and nothing below it is left
running: structured cancellation, as Trio and Kotlin define it
([Trio](https://trio.readthedocs.io/en/stable/reference-core.html#cancellation-and-timeouts),
[Kotlin](https://kotlinlang.org/docs/cancellation-and-timeouts.html)). A failure keeps today's
meaning for plain children, so no stable program changes.

### 5.5 Deferred blocks on the way out

| a task ends by | deferred blocks |
| --- | --- |
| returning, `?`, `break`, `continue` | run (unchanged) |
| a failure of `main` or of a plain task — the program will end | **do not run** (unchanged) |
| a failure of a handle task | **run** — the program goes on, and the socket it holds must be closed |
| a cancellation or a kill, of any task or of `main` | **run** |

The failure edge's work gains the deferred blocks of the blocks it leaves, behind one runtime query,
`nz.task_unwinds_defers()`: true in a handle task and in any task (or `main`) being cancelled or
killed. A function without `defer` is unchanged; one with `defer` pays a call on the failure edge
only. Why not run them on every failure: a plain task's failure ends the program, and running its
deferred blocks first would print or write what today's programs never did.

### 5.6 `main`

`main` has no handle, so only a link can kill it (§6.2). It observes a kill at its waits as a task
does, unwinds running its deferred blocks, kills or cancels its children per §5.4, and the program
ends with **status 2 and the original failure's diagnostic**, printed once — the same ending a plain
task's failure gives today.

## 6. Links

### 6.1 Only between a task and the children it spawned

- `task_spawn_linked(tasks, s) -> TaskHandle`: as `task_spawn`, and the child is **linked** to its
  spawner in both directions, made atomically with the start (no window in which the child can end
  unlinked).
- `task_spawn_trapped(tasks, s, exits: Chan[Int]) -> TaskHandle`: as `task_spawn_linked`, with the
  **child side trapped**: the child's end, whatever its kind, is delivered as its id on `exits` instead
  of killing the spawner.

There is no `link(a, b)` between arbitrary tasks and no `unlink`. A link is fixed at the spawn and
joins exactly the edge a `scope` already has, so the link graph is the scope tree and cannot form a
cycle; there is no per-task "trap exits" mode (Erlang's `process_flag(trap_exit, true)`) that one
library could set behind another's back — trapping is visible at the spawn that asks for it.

### 6.2 What travels along a link

| event | effect on the other end |
| --- | --- |
| a linked child ends normally | nothing |
| a linked child ends abnormally (failed, cancelled, killed), other than by its spawner's own `task_kill` or abnormal leave | the spawner is **killed**: *killed by a link*, `by` the child, carrying the root failure (a plain task's or `main`'s end then follows §5.6 and §4.4) |
| a trapped child ends, any kind | its id is delivered on `exits` (§7.2); nothing else |
| the spawner ends abnormally (its body leaves the scope by failure, cancellation or kill) | every linked and trapped child of that scope is **killed**, `by` the spawner, before the join (§5.4) |
| the spawner's body reaches the closing brace normally | nothing: the scope joins the children, as always |

A kill along a link is a cancellation with a reason: observed and unwound as §5. "Abnormal" is
failed, cancelled or killed — as in Erlang, every reason but `normal`
([Erlang reference manual, *Processes*: links and exit signals](https://www.erlang.org/doc/system/ref_man_processes.html)).
A kill does not travel back to the task that caused it: a linked child the spawner cancels with
`task_kill`, or kills by leaving abnormally, ends without killing the spawner (Erlang differs: there an
`exit(Pid, shutdown)` on a linked process comes back unless the caller traps). `@std/supervise` still
spawns trapped, not linked, because it must survive its children's failures.

### 6.3 A linked task does not outlive its spawner's scope (decided)

A linked task — like every task — is joined at the closing brace of the `scope` it was started in.
Erlang's processes are unstructured: a linked process outlives the function that spawned it, and
supervision is how such processes are kept in check. Nazm keeps the opposite law and gets the same
behaviour from it:

1. **The scope is what makes a failure reportable and memory bounded.** The join is the
   happens-before edge through which a task's failure reaches its parent (*How the compiled program
   does this*) and after which its record is freed. A detached task would need a second reporting
   path and a second owner.
2. **A supervisor is a scope that does not close.** `sup_run` runs in its caller's task, opens one
   `scope`, and starts, watches and restarts its children inside it until it is stopped; it then kills
   them in reverse order and closes the scope. A long-lived server is a long-lived scope — already
   true of every Nazm server — so nothing Erlang supervision does needs a task to escape.
3. **The supervision tree is the scope tree.** A child supervisor is a child task whose function calls
   `sup_run`, so the nesting of supervisors is the nesting of scopes, links follow the same edges
   (§6.1), and a cancellation reaches every descendant through the scopes it leaves (§5.4).
4. **Nothing is gained by escaping.** A handle may outlive the scope as a record of the exit, which is
   all a holder can use once the task has ended.

The price: a task that should live longer than its starter must be started by something that lives
that long — a supervisor's dynamic children (§10.3), not a task started from a short-lived request.

## 7. Monitors and delivery

### 7.1 Monitors

`task_monitor(t: TaskHandle, c: Chan[Int]) -> Bool` asks for `task_id(t)` to be delivered on `c` once
when `t` ends — at once if it has already ended; `false` if `c` is closed. Any holder of the handle may
monitor, any number of times, from any task; a monitor is one-way and changes nothing about how `t`
ends. There is no `demonitor`: closing `c` refuses the delivery and releases it, as closing is
cancellation everywhere else in the language. The delivered id says *which* task; its handle says
*how* (`task_exit_*`, `sup_exit`). A monitor's delivery counts as observing a failure (§4.4).

### 7.2 A delivery never waits

The ending task's runtime delivers the id with the channel's ordinary send if there is room;
otherwise it puts a wait record **with no task** on the channel's list of parked senders, holding the
value, as a parked sender's record holds its value since ABI 48 — so the id enters in order when room
appears, and a close releases it. An ending task never waits on a slow or forgotten observer, and the
extra memory is one wait record per pending delivery, bounded by the monitors and trapped links that
exist. Why not wait: a child that cannot finish ending until its supervisor drains a channel would
make the supervisor's own scope join wait on it — a deadlock the program did not write.

## 8. Long-lived scopes free what has ended

A scope **reaps** a task — frees its record and drops it from the scope's list — once it has ended
and has nothing left to report: it ended normally, or it is a handle task whose exit was observed or
that was cancelled or killed. A failed plain task, or a failed handle task not yet observed, stays
listed, so the join still reports the first unobserved failure by start order (§4.4). Reaping is done
when the list would grow (compaction, amortised over the spawns) and costs nothing at the join. A
handle keeps its exit block alive after the record is freed. This also serves
`fan-in-and-start-up` §9 (a million connections): an accept loop's scope stops growing with every
connection served. It changes no meaning: what the join reports is unchanged, and only memory moves.

## 9. Capabilities and authority

| act | needs | effect |
| --- | --- | --- |
| `task_start(f, …)` | what a `spawn` of `f` needs of authority for `f`'s own effects (`N0369`), nothing to make the start | none |
| `task_spawn`, `task_spawn_linked`, `task_spawn_trapped` | a `SpawnCap` passed | `spawn` |
| `task_wait`, `task_exit_*`, `task_id`, `task_monitor`, `task_kill` | the `TaskHandle` | none |
| `task_self`, `task_cancelled`, `fail_with` | nothing | none |

- **The handle is the authority** over its task, as a channel is over itself: it exists only as the
  result of a spawn, nothing constructs one (`N0370` for `TaskHandle()`), and authority to kill
  travels only by passing it. A handle passed to another task is an explicit grant, visible in the
  receiving function's parameters or the channel's type.
- **Who may restart** is whoever holds a `SpawnCap` and the `TaskStart`: a restart is a spawn.
  `@std/supervise`'s `sup_run` takes the `SpawnCap` as its first parameter, so a program's authority
  report (`authority:` after `nazm build`) shows supervision as the `SpawnCap` it already lists.
- **What a restarted child is given** is a fresh copy of exactly what its `TaskStart` was given when
  it was made — the same values and the same capabilities, no more and no fewer. Authority is fixed
  when the start is made, by the checker, at the `task_start` call; a supervisor cannot add any.
  Nothing passes from the dead incarnation: its locals are gone. Channels in the arguments are the
  same channels, so values queued for the old incarnation are received by the new one; a value the old
  one had received and not acted on is lost with it.
- **Profiles.** `no-spawn` refuses the three spawns through their `spawn` effect; `no-blocking`
  refuses `task_wait` by its call site, as it refuses a receive; `critical` and `embedded` therefore
  admit none of the spawning and all of the reading.

## 10. `@std/supervise`

Ordinary Nazm over §4–§7, `library/std/supervise.nz`, every function with its effects declared. A
sketch of its public surface (signatures, not code):

```nazm
pub enum Strategy { OneForOne, OneForAll, RestForOne }
pub enum Restart { Permanent, Transient, Temporary }
pub struct ChildSpec { id: Str, start: TaskStart, restart: Restart }
pub struct Intensity { max_restarts: Int, period_ms: Int }
pub enum SupEvent {            // what a supervisor tells an observer, if given a channel
    Started(id: Str, task: Int),
    Exited(id: Str, task: Int, exit: TaskExit),
    Escalated(reason: Str),
}
pub struct Supervisor { name: Str, control: Chan[SupControl], events: Option[Chan[SupEvent]] }

pub fn sup_child(id: Str, start: TaskStart) -> ChildSpec ! {}                  // permanent
pub fn sup_transient(id: Str, start: TaskStart) -> ChildSpec ! {}
pub fn sup_temporary(id: Str, start: TaskStart) -> ChildSpec ! {}
pub fn sup_default_intensity() -> Intensity ! {}                              // 3 in 5,000 ms
pub fn sup_new(name: Str) -> Supervisor ! {}
pub fn sup_reporting(s: Supervisor, events: Chan[SupEvent]) -> Supervisor ! {}
pub fn sup_run(tasks: SpawnCap, time: TimeCap, s: Supervisor, strategy: Strategy,
               limits: Intensity, children: Vec[ChildSpec]) -> Int ! { spawn }
pub fn sup_start_child(s: Supervisor, spec: ChildSpec) -> Bool ! {}             // from any task
pub fn sup_stop(s: Supervisor) -> Bool ! {}                                    // from any task
pub fn sup_exit(t: TaskHandle) -> Option[TaskExit] ! {}
pub fn sup_await(t: TaskHandle) -> TaskExit ! {}
```

`Supervisor`, `ChildSpec` and `SupControl` (`Start(spec)`, `Stop`) are records and enums of values
that may cross into a task, so a supervisor's value can be handed to its children and to other tasks.

### 10.1 Running

`sup_run` opens a `scope`, makes an `exits: Chan[Int]`, starts each child in order with
`task_spawn_trapped(tasks, spec.start, exits)`, and loops on a `Select` over `exits` and `s.control`.
Children are trapped, so their failures come to the supervisor as messages; the link's other
direction means that if the supervisor's own task is killed or fails, every child is killed before
its scope joins. It returns `0` after `sup_stop`, and never returns normally otherwise.

### 10.2 On a child's exit

Look up the child by id. A child the supervisor is itself stopping (a shutdown, or a restart of
another under one-for-all or rest-for-one) is not a fault and is not restarted. Otherwise:

| restart policy | restarted when it ends |
| --- | --- |
| `Permanent` | always, normal included (OTP's meaning) |
| `Transient` | only abnormally |
| `Temporary` | never; it is forgotten |

A restart is counted against the intensity first (§10.5), then:

- **one-for-one** — the exited child alone is started again from its `TaskStart`;
- **one-for-all** — every other running child is killed, in reverse start order, each waited for;
  then all are started again in their order;
- **rest-for-one** — the children started after the exited one are killed in reverse order and
  waited for; then it and they are started again in order.

**Why rest-for-one is included.** Children are ordered, and a later child can depend on the
incarnation of an earlier one that its arguments cannot express: a protocol whose sequence numbers
restart with the producer, or a cache built from what the earlier child published. One-for-all would
restart unrelated children too. It costs about forty lines of the library and nothing in the runtime,
and OTP has it ([OTP `supervisor`](https://www.erlang.org/doc/apps/stdlib/supervisor.html)); Akka and
suture have only the other two shapes.

### 10.3 Dynamic children

`sup_start_child(s, spec)` sends `Start(spec)` on `s.control` (capacity 64: an acceptor faster than its
supervisor waits, which is back-pressure, not loss) and answers `false` once the supervisor has
stopped. The supervisor starts it as it starts a listed one; it is appended to the order. A dynamic
child with `Temporary` is OTP's `simple_one_for_one` / Elixir's `DynamicSupervisor` shape
([Elixir `DynamicSupervisor`](https://hexdocs.pm/elixir/DynamicSupervisor.html)): its failure is
contained and reported, never restarted, and forgotten when it ends, so the supervisor's memory is its
live children (§8).

### 10.4 Stopping

`sup_stop(s)` sends `Stop`; the supervisor kills its children **in reverse start order**, waiting for
each, closes `exits` (releasing any delivery still parked) and leaves its scope. There is no shutdown
timeout: a kill is cooperative (§5.2), and a supervisor can do nothing more to a child that does not
wait (holder question Q1). If the supervisor's own task is cancelled, the same happens through §5.4 —
children are killed by the link and the scope joins them — so a whole tree stops from its root.

### 10.5 Restart intensity and escalation

The supervisor keeps the times (`time_now_ms`, hence the `TimeCap`) of its restarts within the last
`period_ms`. A restart that would make more than `max_restarts` in that window is not made: the
supervisor stops every child in reverse order, sends `Escalated` if it reports, and calls
`fail_with(f"supervisor {name}: more than {max} restarts in {period} ms; last: {id} {exit}")`.
Its own exit is then *failed*, `N0418`: a parent supervisor sees one failed child and applies its own
strategy and intensity — escalation up the tree — and at the root, `main`, the program ends with
status 2 and that message. The default is Elixir's, **3 restarts in 5,000 ms**
([Elixir `Supervisor`](https://hexdocs.pm/elixir/Supervisor.html)); OTP's default is 1 in 5 s. There
is no back-off between restarts, as in OTP: a child that fails at once reaches the limit at once,
which is the signal intended.

### 10.6 Reporting

A contained failure prints nothing — the program decides. `sup_reporting(s, events)` makes the
supervisor send `Started`, `Exited` (with the `TaskExit`, whose message carries the location) and
`Escalated` events, which a program logs as it likes (`@std/log`).

## 11. Deadlock detection (candidate)

### 11.1 What is detectable

**Global quiescence**: every task and `main` wait, each on something only another task could change —
a channel send or receive, a select with no deadline, a scope's join, `task_wait` — and nothing outside
the tasks could wake one: no timed wait (a select with a deadline, a sleep), no socket, file, standard
input or child-process wait, no thread running C code or a callback, and no task running or runnable.
Then nothing can ever happen, and the program fails with **`N0417`**, *every task is waiting and
nothing can wake one*, listing each waiter's wait and location (the first 16, then a count), exit
status 2. This is Go's `all goroutines are asleep - deadlock!` in shape
([Go runtime, `checkdead`](https://go.dev/src/runtime/proc.go)).

Not detected, and said so: a cycle among some tasks while others still run or a timer is pending — a
channel has no owner, so the runtime cannot tell which task would have sent; a wait in C; a program
that waits on a socket nobody will write to. Detection is a diagnosis of a hang, not deadlock
freedom; *What this model does not promise* keeps **No deadlock freedom**.

### 11.2 How, and what it costs

- **The pool (default).** A task that is not running or queued is parked, so quiescence is "all workers
  asleep, `main` blocked on an indefinite wait, no timers, no reactor registrations, no thread outside
  the pool running Nazm or C". The check runs only on the transition of the **last** worker to sleep —
  already a slow path — reading the workers' timer lists (`nz.pool_timers`' lists), the reactor's
  registration count, `main`'s wait flag (one store on `main`'s slow-path park) and a count of foreign
  calls in progress (a program that calls C runs threads per task, §7.107, so this is the threads
  case). The lock-free channel path is untouched. Expected cost: near zero; to be shown by the A/B.
- **Threads and the interpreter.** One process-wide count of threads not in an indefinite wait,
  decremented before such a wait and incremented **by the waker** before it wakes (so the count never
  reads zero while a wake is in flight). Every wait in these models already takes a mutex and a
  condition variable, so one atomic add on that path is small beside it, but it is a shared line;
  measured on `pingpong` and `fanin` under `NAZM_SCHEDULER=threads`. *As built, round 2 (2026-12-05)*:
  the report needs each waiter's site, so a thread about to block registers a record in a hashed table
  (a bucket lock) as well; the first build did so at every thread's end and every join too (an end
  marker, `malloc`'d, then found and freed by the join), which cost `spawn` under `threads` 3.1% in the
  A/B. A spawn, a thread's end and a join of an ended thread now touch no table: the end is one bit on
  the task's own spawn block, published before the thread counts out, and a check that finds a joiner
  of an ended thread stands down, as it does when the word moved — the joiner counts itself in on
  return. Per spawn the thread model adds two atomic adds on the shared count (the spawner's, the end's)
  and a store and a load on the block; the table is touched only by a thread that is about to sleep in
  the kernel (`architecture.md` §7.122, *As built (SV8)*).
- **Wait sites.** Each indefinite wait records its kind and source location in the waiter (task record
  or thread state, one word), which the report reads.
- **Agreement.** All three implementations detect the same states, since the rule is the program's,
  not the scheduler's: a deadlocked program ends with `N0417` under each. A wait record parked for a
  delivery with no task (§7.2) is not a waiter.

Accepted if the A/B (`fan-in-and-start-up` §8's protocol, in the holder's quiet window) shows no more
than 1% on `pingpong`, `fanin` and `spawn` under both schedulers; otherwise the design stays and the
check does not ship (holder question Q3).

## 12. The runtime: ABI and where the text goes

The toolchain's runtime ABI is 53 (`rb_abi_revision`, `toolchain/pipeline/rtbox.nz`); the seed's crate
is frozen at 51. Following `fan-in-and-start-up` D1 and the allocator change, the shipped runtime's
text is edited in `toolchain/pipeline/rtext.nz` (the pool, the thread model's task text, the channel)
and new parts go in `rtbox.nz`; `rtgen.nz`'s `pool_hooked` carries the pool's versions of the new
waits. `runtime_text.py`'s `OWN` list names every `rtext.nz` function this change edits, and the
seed-runtime path (`Needs.seed`) emits the seed's texts without them, as the trace did.

| part | change |
| --- | --- |
| task record | one word: a pointer to the exit block, null for a plain task; the cancel request a bit of the existing state word. Plain tasks pay 8 bytes at most (measured against 1,215 B) |
| exit block (new, `rtbox.nz`) | count, id, state, kind, code, message, `by`, the link (spawner record, trapped channel), the monitors' list; freed with the last handle |
| `nz.task_start`, `nz.task_spawn_h` | a start block (function, argument block, a generated copier that retains each argument into a fresh block); a spawn from it, linked or trapped |
| waits | `nz.cwait`'s callers and the pool's park look at the cancel bit before parking and after waking; a cancelled wait takes itself off its list (channel, select, reactor, joiner) and returns "cancelled", and the generated call raises the unwind |
| ending | the task entry's landing pad classifies the end (normal, failed, cancelled, killed), writes the exit block, runs the link rules (§6.2), delivers to monitors and the trapped channel (§7.2: `nz.chq_deliver`, a task-less wait record) |
| scopes | the abnormal leave of §5.4 (kill linked, cancel the rest on a cancellation), reaping (§8) |
| defer | `nz.task_unwinds_defers()` (§5.5) |
| deadlock | §11.2's flags and counts, the check at the last sleeper, the report |
| inventory | every new function in `rt_inventory_declarations` and `rt_inventory_debug` |

**One ABI bump per runtime slice**, numbers taken at merge after `fan-in-and-start-up`'s FS1–FS4 and
the allocator; each with its `stability.md` row (the toolchain's runtime ABI row) and an amendment to
§7.84. **Generated code** calls the new entries and gains the failure edge's deferred blocks (§5.5);
LIR's text and schema keep their shape (a call and a failure edge, both existing). **Platforms:** the
pool and thread model on macOS aarch64 and x86_64, Windows x86_64, Linux aarch64 and x86_64; both
failure conventions (unwinding, and the bit on Windows and the Nazm code generator where it keeps it).
**Boards and WebAssembly:** the built-ins are refused where `spawn` is, by name (the existing refusal),
except `fail_with`, which is a failure there as anywhere.

**Coordination.** `fan-in-and-start-up` and `small-object-allocator` edit the same texts. This change's
runtime slices start after FS4 has merged, and rebase on it; conflicts are expected in the task record,
the park and wake paths, the inventory, the globals and the ABI number.

## 13. The checker, the epoch and the codes

- **New built-ins** (prelude names, which a module's own function of the name hides, as `Select`'s
  are): `task_start`, `task_spawn`, `task_spawn_linked`, `task_spawn_trapped`, `task_wait`,
  `task_kill`, `task_monitor`, `task_id`, `task_self`, `task_cancelled`, `task_exit_kind`,
  `task_exit_code`, `task_exit_message`, `task_exit_by`, `fail_with`. **New built-in type names**:
  `TaskHandle`, `TaskStart` (`N0331` for a module's own type of either name; holder question Q4).
- **Codes.**
  - `N0638` `TASK_START_CALLEE` (new, checker): `task_start`'s first argument is not a named function
    written by name — a binding, a closure, a field, a generic, built-in or foreign function — naming
    it, with the fix "start a named function; pass what it needs as arguments".
  - `N0417` `DEADLOCK` (new, run time): §11.
  - `N0418` `TASK_FAILED` (new, run time): `fail_with`'s failure, its message the program's.
  - Unchanged meanings reused: `N0320` (a spawn built-in outside a `scope`), `N0321` (an argument that
    may not cross), `N0303` (a wrong argument type, a `Chan[Str]` given as `exits`), `N0304` (`==` on a
    handle or start), `N0331`, `N0369` (no `SpawnCap`; `f`'s authority), `N0370` (constructing a
    handle), `N0510` (a profile's refusal).
- **Epoch.** The new built-ins and the two type names move programs from refused to accepted and two
  type names from accepted to refused: the toolchain's semantic epoch moves **once, 91 → 92**, for the
  whole runtime layer (`toolchain/commands/capdata.nz`'s `semantic_epoch`, a new stability row "Semantic
  epoch of the toolchain written in Nazm", as the runtime ABI has). `@std/supervise` and the change to
  when `defer` runs in tasks that did not exist before move nothing further. The seed stays 91.
- **After the freeze.** `compiler/builtins.nz` is generated from the frozen seed's `Intrinsic`; this is
  the first change to add a built-in after the freeze, so the file becomes the source (the generator's
  check narrowed as `runtime_text.py`'s was), the seed's `NOT_CARRIED` test is left as it is, and the
  diagnostics registry (generated from `crates/nazm-diag`) gains its three rows from the toolchain's
  own code table. The seed refuses programs that use the new built-ins; each seed comparison that meets
  one (front-end dumps, `nazm-check`, the corpus against the seed) excludes the new cases by name, as
  `linux-toolchain` and the allocator did (holder question Q6).

## 14. Tests and mutants that prove it

All built by the Nazm-built `nazm`; run under the interpreter, `threads` and `pool` at `NAZM_WORKERS`
1, 2, 4 and the default, at `-O0` and `-O2`, `--backend llvm` and `nazm`; output, status and memory
report compared across all of them (the scheduler suite, `toolchain/commands/tests/sched.sh`). Contained
on Linux; macOS through `host-run`; Windows on `suad`.

**Checker** (conformance cases with expected diagnostics): `task_start` of a closure, a binding, a
generic and a built-in (`N0638`); of a `Vec` argument (`N0321`); `task_spawn` outside a scope (`N0320`)
and without a `SpawnCap` (`N0369`); `exits` of the wrong element (`N0303`); `==` on a handle (`N0304`);
`struct TaskHandle` (`N0331`); `TaskHandle()` (`N0370`); `no-spawn` and `no-blocking` refusing (`N0510`);
`--profile-report` naming the rule.

**Run time:**
1. Each exit kind, read by `task_wait`, `task_exit_*` and `sup_exit`; ids unique, `main` 0.
2. A handle task's failure contained when observed; unobserved, it ends the program at the join with
   its diagnostic, first by start order (with a plain task failing too).
3. Cancellation at every wait of §5.2 (send, receive, both selects, `sel_wait_until`, join, sleep, a
   socket accept and read, a child's pipe, `task_wait`); a computing task not interrupted until it
   waits or asks `task_cancelled`; a cancelled send's value released, never received.
4. The unwind: deferred blocks run on a handle task's failure, a cancellation and a kill, innermost
   first; not on a plain task's or `main`'s failure; a wait inside a deferred block not cancelled again;
   a failure in a deferred block during a cancellation gives *failed*.
5. Scopes left abnormally (§5.4's table, each cell), nested three deep; a cancellation reaching every
   descendant; `main` killed by a link: deferred blocks run, status 2, the root diagnostic once.
6. Links (§6.2's table, each row); trapped deliveries of every kind; no link outside parent and child.
7. Monitors: before and after the end, several on one task, from another task, a closed channel;
   delivery into a full channel of capacity 1 never waits and arrives in order; close releases it.
8. Memory: every memory report balanced after contained failures and kills (the unwind's releases);
   100,000 short handle tasks and 100,000 plain ones in one long scope, resident size flat (reaping);
   per blocked plain task still at most 1,215 + 8 B on `idle`.
9. Restarts: a restarted child's arguments are fresh copies — a `Str`'s count, a channel shared, a
   capability passed; no double release over 1,000 restarts.
10. `@std/supervise`: one-for-one, one-for-all, rest-for-one (who is restarted, in what order); the
   three restart policies; intensity at exactly `max_restarts` (allowed) and one more (escalation);
   escalation through two levels to `main` (status 2, `N0418`); stop in reverse order; dynamic
   children; events.
11. Deadlock: positives (two tasks waiting on each other; `main` joining a task that waits on a channel
   nobody holds; a select with no deadline); negatives that must not fire: a pending `chan_select_until`,
   a sleep, a socket accept, a child's wait, a thread in C, a task-less delivery record; the report's
   locations.
12. The worked example (§15) as an integration test on loopback: a connection's handler fails and the
   others carry on; a killed handler's socket is closed (the peer reads end of file); the acceptor
   failing is restarted on the same listener; intensity reached ends the program with `N0418`.

**Mutants** (`xtask/mutations/mutations.toml`, each with its killer from the lists above):
a linked child's abnormal end does not kill its spawner (6); the spawner's abnormal leave does not kill
linked children (5); a trapped link kills instead of delivering (6); a monitor on an ended task never
delivers (7); a delivery waits for room (7); the receive's park ignores the cancel bit (3); deferred
blocks skipped on a kill (4); deferred blocks run on a plain task's failure (4); a failure in cleanup
keeps *cancelled* (4); an unobserved failure reaped and lost (2, 8); a failed plain task reaped before
the join (2); a restart reuses the start's argument block without retaining (9); `task_start` accepts a
closure (checker); one-for-all restarts only the exited child (10); rest-for-one restarts an earlier
child (10); shutdown in start order (10); intensity compared with `>=` (10); deadlock check ignoring
timers (11); deadlock check ignoring `main`'s wait (11).

## 15. A worked example: a supervised TCP server

An echo server. The acceptor and the connection handlers are supervised separately: the acceptor is
permanent (restarted if accepting fails), each handler is a temporary dynamic child (contained,
reported, never restarted — the peer has gone). The tree:

```
main ── sup_run "server" (one-for-one)
         ├── "conns"    sup_run (one-for-one, dynamic, temporary children) ── echo …
         └── "acceptor" acceptor(listener, conns)
```

```nazm
use "@std/ioerror"
use "@std/net"
use "@std/supervise"

// One connection. Any failure here ends this task alone; the `defer` closes the socket on
// every way out — a return, a failure contained by the supervisor, or a kill at shutdown.
fn echo(s: TcpStream) -> Int ! { io } {
    defer { tcp_close(s); }
    let buf = bytes_new(4096)
    let mut open = true
    while open {
        match tcp_read(s, buf) {
            Ok(0) => { open = false },
            Ok(n) => { tcp_write(s, bytes_slice(buf, 0, n)); },
            Err(e) => { open = false },
        }
    }
    0
}

// Accepts for ever, handing each connection to `conns` as a temporary child. A failing accept
// fails this task, and its supervisor starts a fresh acceptor on the same listener.
fn acceptor(l: TcpListener, conns: Supervisor) -> Int ! { io } {
    while true {
        match tcp_accept(l) {
            Ok(s) => { sup_start_child(conns, sup_temporary("conn", task_start(echo, s))); },
            Err(e) => { fail_with(f"accept: {io_error_show(e)}"); },
        }
    }
    0
}

// The connections' supervisor: no listed children, only dynamic ones.
fn connections(tasks: SpawnCap, time: TimeCap, conns: Supervisor) -> Int ! { spawn } {
    sup_run(tasks, time, conns, Strategy.OneForOne, sup_default_intensity(), vec_new[ChildSpec]())
}

fn main(net: NetCap, tasks: SpawnCap, time: TimeCap) -> Int ! { io, spawn } {
    let l = match tcp_listen(net, "127.0.0.1:7070") {
        Ok(l) => l,
        Err(e) => { eprint(f"listen: {io_error_show(e)}\n"); return 1 },
    }
    let conns = sup_new("conns")
    let children = vec_new[ChildSpec]()
    vec_push(children, sup_child("conns", task_start(connections, tasks, time, conns)))
    vec_push(children, sup_child("acceptor", task_start(acceptor, l, conns)))
    sup_run(tasks, time, sup_new("server"), Strategy.OneForOne, sup_default_intensity(), children)
}
```

What happens:

- **A handler fails** (an index out of range on a malformed request, say): its exit is *failed*, its
  `defer` has closed its socket, its frames' values are released, `conns` forgets it. Every other
  connection carries on; nothing is printed unless the program asked for events.
- **Accepting fails** (`EMFILE` under a burst, say): `fail_with` fails the acceptor; `server` restarts
  it from its start — the same listener, the same `conns`. Three more failures within 5 s and `server`
  escalates: it kills `acceptor`, then `conns` — whose own scope kills every handler, each running its
  `defer` — and `main` ends with status 2 and `N0418`'s message.
- **Authority**: `main`'s signature says everything the server may do (`NetCap`, `SpawnCap`,
  `TimeCap`, and printing). The handler holds only its socket; the acceptor only the listener and the
  supervisor value; neither can listen on a new address or start a task.
- The order of the two children matters only for start-up: `conns` must exist before the acceptor
  sends to it, and since `sup_start_child` only sends on `conns`'s control channel, which exists before
  either is started, a restart of `conns` loses no connection already accepted but not yet started —
  the request waits in the channel for the new incarnation.

## 16. Compared

| | Nazm (this design) | Erlang/OTP | Akka (typed) | Go `errgroup` / suture | Rust tokio `JoinSet` |
| --- | --- | --- | --- | --- | --- |
| Structure | tasks joined by their scope; supervisors are scopes that do not close | unstructured processes; the supervision tree is the structure | actor hierarchy; a parent stops its children | errgroup: a group waited on (structured); suture: services run by a supervisor, no tree enforced | a set the owner awaits; dropping it aborts the rest |
| Exit reason | normal, failed (code, message), cancelled, killed by a link | any term; `normal`, `shutdown`, `killed`, crash reasons | `Terminated` signal; failure is an exception | the first non-nil `error`; suture: the panic or error | `JoinError`: panicked or cancelled, or the task's value |
| Links / monitors | parent–child links at spawn, trapped per link; monitors by handle | `link`, `spawn_link`, `monitor`, `trap_exit` per process | `watch` (death watch), supervision by the parent | context cancellation of the group | none; `abort` and `join_next` |
| Cancellation | cooperative at waits, unwinding, deferred blocks run | asynchronous exit signals; `kill` untrappable | `Stop`, `PostStop` signal | `context` checked by the code | `abort` at the next `.await`; destructors run |
| Restart policy | one-for-one, one-for-all, rest-for-one; permanent, transient, temporary; intensity | the same three (and `simple_one_for_one`); intensity, default 1 in 5 s | restart, resume, stop, with back-off | errgroup none; suture restarts with back-off and a failure threshold | none |
| Authority | starting needs `SpawnCap`; the handle is the authority to kill | any process with a pid may `exit` it | any holder of an `ActorRef` may `stop` only children | any code with the context | the `JoinSet` owner or an `AbortHandle` |

Sources: [Erlang supervision principles](https://www.erlang.org/doc/system/sup_princ.html),
[Erlang processes](https://www.erlang.org/doc/system/ref_man_processes.html),
[Akka fault tolerance](https://doc.akka.io/libraries/akka-core/current/typed/fault-tolerance.html),
[`errgroup`](https://pkg.go.dev/golang.org/x/sync/errgroup),
[suture v4](https://pkg.go.dev/github.com/thejerf/suture/v4),
[tokio `JoinSet`](https://docs.rs/tokio/latest/tokio/task/struct.JoinSet.html).

What Nazm takes: OTP's strategies, policies and intensity whole; OTP's exit-reason idea, narrowed to
four kinds a program can match on; errgroup's "a linked failure cancels the group" (a linked child);
tokio's and Trio's structured join, kept as the language's law. What it leaves: asynchronous kill (Q1),
general links between any two processes, per-process trap mode, Akka's `resume` (a task's state is
its stack: there is nothing to resume) and back-off (not in OTP; a later option of the library).

## 17. Considered and not done

- **`spawn` as an expression giving a handle** — new syntax, and still no restart recipe (§4.1).
- **Detached or escaping linked tasks** — §6.3.
- **General links and a per-task trap flag** — §6.1: the link graph would no longer be the scope tree,
  and trapping would be hidden state one library sets for another.
- **Exit reasons as a prelude enum** — reserves names in every program (`N0363`); the library types
  them instead (§4.3).
- **The normal result in the exit reason** — two ways to return a result; channels stay the one.
- **Cancelling plain children on a failure** — changes stable programs (Q5).
- **A blocking delivery** — §7.2.
- **A shutdown timeout and brutal kill** — needs asynchronous kill (Q1).
- **Wait-for-graph deadlock detection** — channels have no owner, so a partial cycle cannot be named;
  global quiescence is what can be told with certainty (§11.1).
- **A separate `@std/task` module for the exit type** — one module is enough; a program that only
  monitors imports `@std/supervise` for `TaskExit`.

---

## Appendix A — draft text for `docs/user/spec.md` (not yet applied)

The text below is proposed for the specification once the holder's questions are answered. Changes to
existing sections are given as replacements; the new section goes after *Select over channels of
different types*.

### A.1 *Scopes and tasks*, the **Error propagation** row — append

> A task started by `spawn` keeps this rule. A task started by `task_spawn` and its kin
> (*Supervision*, below) has a private failure mode: its failure ends that task, and ends the program
> only if nothing observed it by the closing brace.

### A.2 *What this model does not promise* — replace two bullets

> - **No deadlock freedom.** Two tasks that each wait for the other wait forever. When every task and
>   `main` wait and nothing — no timer, socket, child process or C code — could wake one, the program
>   fails with `N0417`, naming where each waits; a cycle among some tasks while others run is not
>   detected. *(If Q3 is answered no: unchanged.)*
> - **Cancellation is cooperative.** Closing a channel, and `task_kill` on a task's handle
>   (*Supervision*). A cancelled task stops at its next wait or when it asks `task_cancelled()`; a task
>   that computes without waiting is not interrupted.

### A.3 *Select, deadlines and cancellation*, the **Cancellation** row — replace

> Cooperative: close a channel the task selects on, or kill the task by its handle (*Supervision*).
> Observed only where a task waits; a sibling's failure cancels nothing unless the two are linked.

### A.4 *`defer`*, the **What it is not** row — replace

> Unwinding of the program. A failure that stops the program — of `main` or of a task started by
> `spawn` — runs no deferred block. A task started by `task_spawn` that fails, and any task or `main`
> that is cancelled or killed, runs its deferred blocks on the way out, innermost first; the program
> goes on. A `scope` waits for its tasks before its own deferred blocks run, since they are the block's.

### A.5 *Capabilities*, the `Spawn` row, and *Effects*, the `spawn` row — replace the cell

> a `spawn` statement, `task_spawn`, `task_spawn_linked` and `task_spawn_trapped`: starting a task

### A.6 New section

> ### Supervision: task handles, exit reasons, links and monitors — 0.12.0
> <!-- id: supervision -->
>
> A task can be started so that its end is a value: something to wait for, to be told of, and to
> survive. The `spawn` statement is unchanged; these are built-ins, and `@std/supervise` builds
> supervisors from them.
>
> | | |
> | --- | --- |
> | **`task_start(f, a…) -> TaskStart`** | A recipe: the named function `f` and a copy of each argument, checked exactly as `spawn f(a…)` is — `f` named (`N0638` otherwise), each argument one that may cross into a task (`N0321`), authority for `f` as for its `spawn`. Starts nothing. `TaskStart` is a built-in type: a counted handle that may cross into a task, with no equality |
> | **`task_spawn(tasks: SpawnCap, s) -> TaskHandle`** | Starts a task running `s`'s function on fresh copies of its arguments, inside a `scope` (`N0320`); the `spawn` effect. A start may be spawned any number of times |
> | **`task_spawn_linked(tasks, s)`** | The same, **linked** to the spawner: the child ending abnormally kills the spawner, unless the spawner caused it; the spawner leaving the child's scope abnormally kills the child |
> | **`task_spawn_trapped(tasks, s, exits: Chan[Int])`** | Linked, the child side trapped: the spawner leaving abnormally kills the child; the child's end, of any kind, is its id sent on `exits` |
> | **`TaskHandle`** | A built-in type: a counted handle to a task and, after it ends, to how it ended. May cross into a task; no equality; nothing constructs one. Holding it is the authority to wait for, monitor and kill the task |
> | **Exit reasons** | `task_exit_kind(t)`: `0` running, `1` normal (its function returned), `2` failed (`task_exit_code`, `task_exit_message`: the failure's code and text), `3` cancelled, `4` killed by a link (`task_exit_by`: the linked task's id; the code and text are the original failure's). `task_wait(t)` waits and answers the kind. `@std/supervise`'s `TaskExit` is the enum over them |
> | **Containment** | A handle task's failure ends that task. If nothing observed it — `task_wait`, `task_exit_kind`, a monitor's or a trapped link's delivery — by the closing brace, the scope reports it as a `spawn` task's failure: the program ends with it |
> | **`task_kill(t) -> Bool`** | Cancels `t`, `false` if it had ended. Observed at its next wait — a channel operation, a select, a join, `task_wait`, a sleep, a socket, file or child wait — or by `task_cancelled()`. The task unwinds: values released, deferred blocks run, every scope it leaves kills its linked children and cancels the others before joining them. A wait during that unwind is not cancelled again; a failure during it makes the exit *failed* |
> | **`task_monitor(t, c: Chan[Int]) -> Bool`** | `task_id(t)` is sent on `c` once when `t` ends, at once if it has; `false` if `c` is closed. A delivery never waits: when `c` is full it waits in `c`'s order, and closing `c` drops it |
> | **Ids** | `task_id(t)`, `task_self()`: unique for the life of the process, never reused; `main` is `0`. An id is data, not authority |
> | **`fail_with(message: Str) -> Int`** | Fails the calling task, or `main`, with `N0418` and `message`. Never returns |
> | **Scopes** | No task outlives the scope it was started in, linked or not. A scope frees a task that ended with nothing to report, so a scope that lives as long as the program holds only its live tasks and its unreported failures |
> | **`main`** | Killed only through a link: it unwinds as a task does, its deferred blocks run, and the program ends with status 2 and the original failure's diagnostic |
> | **Effects, authority, profiles** | The three spawns: the `spawn` effect and a `SpawnCap`. The rest: no effect and no capability beyond the handle. `no-spawn` refuses the spawns, `no-blocking` refuses `task_wait` |
> | **The scheduler** | Changes nothing above: the pool, threads and the interpreter agree |

### A.7 *The standard library* — a thirtieth module

> | `@std/supervise` | (0.12.0) supervisors over *Supervision*'s built-ins: `ChildSpec` (`sup_child`, `sup_transient`, `sup_temporary`: an id, a `TaskStart`, a restart policy), `Strategy` (`OneForOne`, `OneForAll`, `RestForOne`), `Intensity` (at most `max_restarts` in `period_ms`; `sup_default_intensity()` 3 in 5,000), `sup_run(tasks, time, s, strategy, limits, children)` (runs in the caller's task until `sup_stop`; past the intensity it stops its children in reverse order and fails with `N0418`, which its own supervisor sees), `sup_new`, `sup_start_child`, `sup_stop`, `sup_reporting` and `SupEvent`, and `TaskExit` with `sup_exit` and `sup_await` |

### A.8 *Open → Concurrency* — replace the third bullet

> - ~~What exactly does cancellation cancel, and what cleanup is guaranteed to run?~~ Settled for
>   0.12.0 by *Supervision*: a cancellation unwinds its task at a wait, cancels the scopes below it,
>   and runs every deferred block on the way. Asynchronous cancellation of a task that does not wait
>   stays open.
