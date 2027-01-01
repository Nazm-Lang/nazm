# Design: stuck tasks

## A. Standard input
- **Ready first.** `nz_os_in_ready` asks whether a read would answer at once (`poll`; on Windows a file always, a pipe
  by `PeekNamedPipe`, a console never). Ready, the task reads where it is: files and full pipes cost one call more.
- **Not ready.** One detached thread per wait makes the read into the caller's buffer, under standard input's one-reader
  lock. The time it takes to make a thread is small beside a wait for a person or another program.
- **Deadlock count.** The pending read is counted as live before its thread is made, and counted out after the woken
  worker is counted in, so `N0417` is neither early nor lost after the input's end.
- **Not chosen.** A non-blocking descriptor: the flag is shared with the parent's terminal. The reactor: `kqueue` and
  `epoll` refuse some of what standard input can be, and Windows has neither.
- **Left.** A named pipe or a device opened by path still holds its worker; a killed task's read is still not observed.

## B. A stuck group
A channel has no owner, so "who could still wake this task" has to be known before a group can be named with certainty.

1. **Who can reach a channel.** A task can reach a channel it made, one in its captures, and one it received. The first
   two are known where the task is spawned. A program that sends channels through channels is where it stops being known.
2. **The rule.** Take every waiting task. Remove one whose wait has a deadline, or is on a socket, a child, input or C.
   Remove one whose channel can be reached by a task that is not in the set (running, or removed). Repeat until nothing
   is removed. What is left can only be woken by itself: it is stuck. Any channel whose reach is not known counts as
   reachable, so an unknown never makes a report.
3. **`main` and scopes.** A scope's joiner waits for its tasks: it is in the set while one of them is. `main` holds the
   channels it made, so a group is found while `main` waits at the scope's end, the common shape of a worker pool.
4. **When.** Never on a send, a receive or a spawn's fast path: SV8 was held to 1% there and failed four rounds. The
   monitor looks when a wait is older than one second, at most once a second.
5. **What it costs.** A spawn block must keep the list of channels it captured; the compiler knows it. To be measured on
   `fanin`, `pingpong` and `channels`, 1% at most, before it is on by default.

Open until built: what the interpreter reports, and whether a report once per group is enough.
