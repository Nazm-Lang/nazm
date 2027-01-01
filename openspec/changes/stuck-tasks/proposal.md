# Stuck tasks

## Why
Two hangs are left in programs whose tasks wait (fix plan, step 3; `docs/user/limitations.md`).
1. A task that reads standard input held its worker in the system's read. The tasks that had started on that worker have
   their frames there and cannot move, so they waited for the input too. Measured 2027-01-01: 60 runs of 60.
2. `N0417` reports a program in which nothing can happen again. Tasks that wait on each other while one other task runs,
   or a timer is pending, are not reported: a server that loses its workers this way keeps answering "alive".

## What changes
- **A. Standard input** (built): a task whose read would wait is parked, and a thread made for that read wakes it. A
  second reader parks; it span at full speed. Runtime ABI 70.
- **B. A stuck group** (designed, not built): `N0420`, a report on standard error that names a group of waiting tasks
  none of which can be woken by anything outside the group, where each waits, while the program goes on. Under a
  supervisor the same finding may end the group's scope; that is a later decision.

## What does not change
No program's meaning. A group is reported only when it is certain: a program that is merely slow is never named.
