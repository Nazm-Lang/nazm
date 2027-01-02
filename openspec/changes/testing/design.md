# Design: testing

## A. Typed inputs
`@fuzz fn sorts(xs: Vec[Int], deep: Bool) -> Result[Int, Str]`.

- **One mechanism.** Every value is read from a string of bytes. So generating, making smaller, saving and replaying are all done on
  bytes, for every type at once; a type needs only a reader. This is Hypothesis's design. A shrinker per type (QuickCheck's) can make
  a value its generator never would.
- **Types.** The integers, `Bool`, the floats, `Str`, `Bytes`, `Vec`, `Ints`, `Strs`, `Option`, tuples, and the records and enums of
  the same file, of these. Any other is `N0619`, naming the parameter. A first parameter that is `Bytes`, alone, is given the same
  inputs as now.
- **Edges.** A reader gives small numbers, zero, and the least and greatest values more often than chance does. Zero bytes, and no
  bytes, read as the smallest value, so fewer and smaller bytes are always a simpler input.
- **Depth.** A type that holds itself stops at a fixed depth, by its first variant that holds no other.

## B. Smaller and saved inputs
- **From outside.** A trap ends the process, so the one making the input smaller is `nazm test`, which runs the built program again
  with one input given. Bounded by tries, not time, so two runs give the same answer.
- **Same failure.** A smaller input counts only if it fails as the first did: the same trap code, or an `Err`.
- **Saved.** In `fuzz/STEM/NAME/`, beside the file, named by digest, and tried first on each run. Written only with `--save`: a test
  run that changes the tree without being asked would be a surprise in CI.
- **Replay.** `nazm test --filter STEM::NAME --input HEX`.

## C. Snapshots
`snapshot(out, "name", text)` of `@std/snapshot`: equal to `snapshots/STEM/FUNCTION/name.txt`, or the test fails with the first line that differs.

- **Accepting** is `nazm test --accept`, which writes what differs and lists it. No test writes one otherwise, and a missing one fails.
- **Authority.** The test only prints the text. `nazm test` compares and writes, so a test needs no authority over files. The name
  comes from the program and becomes a path: letters, digits, `_`, `-` and `.`, with no `.` first.
- **Where.** `library/preview/`, as `@std/iter`: the 1.0 library's list is not touched.

## D. Coverage
`nazm test --coverage`, and `--coverage-out FILE` in LCOV, which editors and CI services read.

- **Counted by the interpreter.** Each case already runs there. Counters are operations put in when the program is loaded, so a run
  without them is not slower. A build would need counters in both code generators and a file format; it can be added later.
- **What:** functions, lines, and both ways of each branch. Code that no case can reach by the interpreter (it calls C) is listed as
  not measured, never as uncovered.

### As built (2027-01-02)
- **How.** `OP_COUNT` adds one to a counter. It is put in when the program is loaded, only when asked for (`toolchain/interp/load.nz`,
  `cover.nz`). Each case leaves its counts in a file, and `toolchain/commands/coverage.nz` adds them up, the cases being processes of
  their own.
- **A place is its source span,** so the copies `settle.nz` makes of a generic function, and those of a `defer`, are one. A generic
  function nobody calls has no copy there, and is listed all the same.
- **A line** has the count of its most reached statement. A loop's line counts each time it asks whether to go on.
- **A branch** is an `if`, a loop that asks, a `match` (a way for each arm), `&&` and `||`. A `?` is none: whether the call fails is the
  called function's branch.
- **Left out:** the standard library, packages the program depends on (each has its own tests), `@test`, `@fuzz` and `@bench`
  functions, and the code the harness and `@derive` add.
- **Not measured** is a whole program's: one that calls C anywhere is refused by the interpreter. Such a function is listed by name,
  unless another case's program ran it, and LCOV, which has no word for it, leaves it out.
- **One run of each case** is counted, not the runs of `--schedules`.

## E. Schedules
`nazm test --schedules N`: each `@test` of a program with tasks is run N more times by the interpreter, each in another order.

- **The order** comes from a seed. A failure names it, and `--schedule SEED` runs that order again, exactly.
- **Where tasks change.** Tasks share nothing but channels, atomics and the outside, so changing anywhere else can't be observed. The
  interpreter changes tasks only there, which makes few runs worth many.
- **Not claimed:** that every order was tried, or anything about the runtime's own locks, which are F's.

### As built (2027-01-02)
- **How.** `OP_TURN` is put before each operation another task can see, when the program is loaded for a seed
  (`toolchain/interp/load.nz`, `orders.nz`); there the task hands over and the scheduler picks the next with `@std/random`. A program
  loaded without a seed has none of them and runs as before.
- **The end of a task** is such a place too: it is told later, so others may go on before it is seen. Without that, "it has sent
  its answer, so it has ended" was never wrong.
- **How often tasks change** differs by seed, from every chance to one in eight. Some mistakes need many changes, others one task
  that runs to its end first.
- **The clock** of a seeded run is its own: it stands still while any task can go on, apart from 10 µs for each reading, and goes to
  the next deadline when all wait. So a sleep takes no time and the same seed gives the same run. A wait on a socket is real.
- **Every kind of case** is tried, not only `@test`: a recorded output that depends on the order is a mistake as well.
- **Seeds are 1 to N**, not drawn: the same command gives the same answer, in CI too. `--schedule SEED` runs the interpreter only.
- **A case without tasks** is run once more, which finds that out, and not N times.
- **What the seed doesn't decide:** what comes from sockets, files, the date and random bytes.

## F. Sanitizers
- **The runtime:** every program of the scheduler and compatibility suites under address, and apart, thread: `toolchain/commands/tests/sanitize.sh NAZM OUT
  runtime`; in CI on Linux. The runtime is LLVM text, not C, so the undefined-behaviour checks, which clang puts in from C's source, have nothing in it.
- **Its shape:** a sanitized program takes the runtime of one that calls C: a system thread for each task, C's `malloc` for each block, no regions. The
  pool's own stack changes stay unchecked.
- **A program's C:** `nazm build --sanitize address|thread|undefined`, refused with `--release` and with the code generator that has none.

## G. Longer fuzzing
`nazm test --fuzz-time 60`: new inputs until the time is up, each made from one that reached a place no other had.

### As built (2027-01-02)
- **Who chooses.** The program itself: `guide_entry` (`toolchain/commands/fuzzgen.nz`) keeps the inputs worth keeping and changes one of
  them a little each time. They are bytes, as everywhere in A and B, so a failure is made small and saved as any other.
- **What is counted.** Not D's branches, which are the interpreter's, but places of the built program: clang's 8-bit counters and its
  comparisons (`-fsanitize-coverage`), answered by the runtime unit `guide` (`toolchain/pipeline/guide.nz`). The runtime itself is left out.
- **The input that runs** is in a file mapped into memory, so a trap or a signal does not lose it.
- **A seed is not printed.** The input is, and that is what runs the failure again.
- **Numbers** the program compares with go in the next inputs. Those a byte or two find by chance are left out: the readers' own
  comparisons would fill the table.


## Order
A and B, then C, E, D, F, G: each is of use without the next.
