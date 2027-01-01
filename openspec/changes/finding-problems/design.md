# Design: finding problems

## A. `nazm profile`
- **The counts** the seed prints (`nazm.profile/2`), by the Nazm toolchain, held to the seed's.
- **Sampling is the program's own.** A build for profiling has one more runtime unit, which stops each running thread 99 times a second of its
  processor time and keeps the addresses of its calls: by `SIGPROF` and a timer on macOS and Linux, by a thread that suspends the others on Windows.
  Not chosen: `perf`, `sample` and ETW, three formats, each needing rights or an installation that many machines lack.
- **Walking calls** is by frame pointers, which a build for profiling keeps (`"frame-pointer"="all"`). Each step stays inside the stack the thread is
  on, a task's own in the pool, and goes only upwards, so a walk through C built without them ends early and never faults.
- **In the handler** nothing is allocated or locked: a sample is written to a ring made at the start. One that finds it full is counted as lost, and the report says so.
- **Names** come from the executable's own debug information, read by the command after the run, not by the program.
- **What it prints:** `nazm.profile/3` with each stack and its count; `--folded FILE`, the lines other tools read; `--flame FILE`, one SVG with its text in it and no script or link.
- **Blocked time** is not in it: a parked task uses no processor. The list of tasks (C) says what waits.

## B. Heap
- `nazm profile --heap`: one allocation in about 512 KiB is kept, with its calls, until it is freed; the chance is by bytes, so each stack's total is an estimate without bias,
  and the report says it is one. Two answers: what was allocated in all, and what was still held at the largest moment.
- The hook is where `--heap-limit` has its own: the calls of `malloc`, `realloc` and `free` in the program's text and the runtime's. C's own calls are not seen, and the report says so.

## C. The tasks of a running program
- `nazm build --tasks-on-signal`: `SIGQUIT` (`Ctrl-\`), on Windows `Ctrl-Break`, prints every task: where it was spawned, running, ready or waiting,
  for what and how long. The program goes on.
- The handler only notes the request. The monitor prints, under the locks it tries for the stuck report; a lock that is held leaves that task's line as "busy".
- Without the option, the signal ends the program as it always has.

## D. Debuggers
- `--debug` describes every type of variable a program can have: numbers, text, records, enums with their variant, handles and arrays.
- Tried live, by a script that stops at a line and prints variables: `gdb` on Linux, `lldb` on macOS, `gdb` on Windows, each in CI.

## E. Crash reports
- `NAZM_CRASH_REPORT=DIR`, read at the start: a failure or a fault writes one file there, `nazm.crash/1`: the code and place, the calls, the task, the system, the
  program's name and the digest of its build. No values, arguments, paths of the user's or environment: a report can be given to somebody else.
- A fault in C (`SIGSEGV`, `SIGBUS`, `SIGILL`, `SIGFPE`, `SIGABRT`; an unhandled exception on Windows) is written on a stack of its own with calls that are safe there, and then ends the program as it would have.
- A program without `IoCap` writes one too, since it is the person who runs it that asks. Under `--sandbox` the folder must be one the program may write.

## Order
A, B, C, E, then D, which needs no runtime.
