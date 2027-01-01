# Design: stuck tasks

## A. Standard input, and the other calls that wait
- **Ready first.** `nz_os_in_ready` asks whether a read would answer at once (`poll`; on Windows a file always, a pipe
  by `PeekNamedPipe`, a console never). Ready, the task reads where it is: files and full pipes cost one call more.
- **Not ready.** One detached thread per wait makes the read into the caller's buffer, under standard input's one-reader
  lock. The time it takes to make a thread is small beside a wait for a person or another program.
- **Deadlock count.** The pending read is counted as live before its thread is made, and counted out after the woken
  worker is counted in, so `N0417` is neither early nor lost after the input's end.
- **Not chosen.** A non-blocking descriptor: the flag is shared with the parent's terminal. The reactor: `kqueue` and
  `epoll` refuse some of what standard input can be, and Windows has neither.
- **The others** (ABI 73). `nz.os_away(f, a, b, c)` makes one call on a detached thread while its task is parked, by the same
  wait as standard input's. A lock is tried first without waiting, and a child is asked whether it has ended, so only a
  call that would wait costs a thread. Three programs under `toolchain/commands/tests/waiting-tasks/` hang with the
  runtime before it, two of them with four workers as well.
- **Which files.** What a path names is asked when it is opened (one `stat` more per open, in programs with tasks); a
  pipe or a device gets a handle of state 11, asked by `poll` before each read and write. A file's reads and writes are as
  they were. A write of more than 512 bytes to a pipe always leaves, since room in a pipe is promised for no more.
- **Left.** A killed task's wait of this kind is still not observed. A file on a slow disk or network still holds its worker.

## B. A stuck group
A channel is reference counted, so who could still wake a task can be answered by counting, without an owner.

1. **The rule.** Take every task parked with no deadline on a channel, or joining a scope. Remove one that waits on a
   channel holding more references than the tasks still in the set account for. Remove a joiner none of whose unended
   tasks is in the set. Repeat until nothing is removed. What is left can be woken only by itself: it is stuck.
2. **What is accounted for.** A spawn block's own reference to each channel it was given, and the channels a frame owns
   while it joins a scope. Any other reference (in a struct, in a message, in a frame that is not joining) is not
   accounted for, so its channel counts as reachable: the report can be missed, and is never false.
3. **Why it is never false.** A task outside the set that can use a channel has a reference to it, or borrows from a frame
   that has one; frames are not shared between tasks. So the count is above what the set accounts for. What is accounted
   for must never be more than what is held: each is read from a place that owns, and a moved or dropped local is null.
4. **Where the lists are.** The offsets of a spawn's channels are a constant of its site. The spawn leaves its address in
   the block's failure length, a word it wrote as zero and which is read only once the task has failed. A join that waits
   shows its frame's channels, as a copy for a pool task, whose frames are moved off its worker's stack while it is parked.
5. **Not searched.** A program that supervises (a kill wakes a waiter) and a thread per task (no monitor). Waits on
   sockets, children, input, a select or C are not in the set, so nothing that depends on them is.
6. **When.** The monitor, once a second by the clock. (First it counted 100 of its 10 ms naps; on a busy Mac those take
   far longer, and a group that waited 2.6 s was not named: CI run 53101313868.) The locks a waker takes are tried, never waited for; one that is held ends the
   look. With all of them held the group cannot change, so no waiting time is asked for. At most 4,096 waiters.
7. **What it does.** `N0420` on standard error, once for a group; the program goes on, and its status is its own.
8. **Cost.** Nothing on a send, a receive or a spawn. To be measured on `fanin`, `pingpong`, `channels` and a scope in a
   loop, 1% at most.

Not chosen: following which tasks can reach a channel from where each was spawned. It loses the answer as soon as a
channel is sent through a channel, and needs a list kept at each spawn.

Left out, documented: the interpreter, and a pool of one worker, which has no monitor.
