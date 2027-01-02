# Design: finding problems

## A. `nazm profile`
- **The counts** the seed prints (`nazm.profile/2`), by the Nazm toolchain, held to the seed's.
- **Sampling is the program's own.** A build for profiling has one more runtime unit. On macOS and Windows a thread of its own wakes 99 times a second,
  stops each thread that is running, reads its registers and lets it go; on Linux a timer of the process's processor time sends `SIGPROF` to the thread that used it.
  Not chosen: `perf`, `sample` and ETW, three formats, each needing rights or an installation that many machines lack; `SIGPROF` on macOS, which need not reach the thread that ran.
- **Walking calls** is by frame pointers, which a build for profiling keeps (`"frame-pointer"="all"`). Each is read by the system on the program's behalf
  (`mach_vm_read_overwrite`, `process_vm_readv`, `ReadProcessMemory`), which answers with an error for an address that is not there: a walk through C
  built without frame pointers, or on a task's own stack, ends early and cannot fault. It goes upwards only, 126 calls at most.
- **Where samples go:** a file mapped into memory, made by `nazm profile` and named in the environment. Nothing is allocated, locked or written out at the end, so what was
  sampled is there however the program ends. It holds 65,536 samples; those after are counted as lost, and the report says so.
- **Names** come from the executable's symbol table, read by the command after the run (Mach-O, ELF, COFF): C's functions have theirs too, and no other tool is needed. A call
  that was inlined counts as its caller's. What lies outside the executable is `[system]`.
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

**As built** (`toolchain/pipeline/tasklist.nz`). No handler, and not the monitor, which a program of one worker does not have: a thread of the list's own waits for the
signal, which is blocked everywhere else, so no call is cut short. Each started task keeps an entry on a list (its function's name, what it waits for, since when) under a
lock of the list's, in such builds only. The line names the task's function and where it waits, not where it was spawned. Tasks alike are one line.
It showed at once that a sleeper behind a computing task did not wake when due; the monitor now queues those that are due before it looks for what to interrupt.

## D. Debuggers
- `--debug` describes every type of variable a program can have: numbers, text, records, enums with their variant, handles and arrays.
- Tried live, by a script that stops at a line and prints variables: `gdb` on Linux, `lldb` on macOS, `gdb` on Windows, each in CI.

**As built, D.** The lowering describes each type once per unit (`dtype`, from the layouts the code itself uses), and `lldebug.nz` makes DWARF of it that both debuggers
read without a plug-in: a handle is a pointer, so `xs->data[1]` and `b->value.x` are what one types; an enum is its tag and a union with a member for each variant
that has fields (`s.Circle.r`), and one without a tag has its one full variant, whose null pointer is the empty one. The texts compared with the seed's are as they were.

## E. Crash reports
- `NAZM_CRASH_REPORT=DIR`, read at the start: a failure or a fault writes one file there, `nazm.crash/1`: the code and place, the calls, the task, the system, the
  program's name and the digest of its build. No values, arguments, paths of the user's or environment: a report can be given to somebody else.
- A fault in C (`SIGSEGV`, `SIGBUS`, `SIGILL`, `SIGFPE`, `SIGABRT`; an unhandled exception on Windows) is written on a stack of its own with calls that are safe there, and then ends the program as it would have.
- A program without `IoCap` writes one too, since it is the person who runs it that asks. Under `--sandbox` the folder must be one the program may write.

**As built** (`toolchain/pipeline/crash.nz`, `toolchain/commands/crashes.nz`). An option of the build, `--crash-reports`, as the other tools of this change are: a program
without it is as it was, and who ships one decides that it may write a file. The report has places and no names, since a shipped program has none; `nazm crash` names them from the same build,
known by the linker's identity. A failure's calls are noted when it is recorded, because reporting comes after they are unwound, often on another thread. The task is not
named apart: the outermost call is its function. On Windows a fault is an
exception: the last handler the system asks reports it, and for a task of the pool, whose stack does not lead there, the first one does if no function on the way out has a
handler. Calls are found by the tables every function has (`RtlVirtualUnwind`), for samples on a copy of the stopped thread's stack.

## Order
A, B, C, E, then D, which needs no runtime.
