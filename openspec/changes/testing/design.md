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

## E. Schedules
`nazm test --schedules N`: each `@test` of a program with tasks is run N more times by the interpreter, each in another order.

- **The order** comes from a seed. A failure names it, and `--schedule SEED` runs that order again, exactly.
- **Where tasks change.** Tasks share nothing but channels, atomics and the outside, so changing anywhere else can't be observed. The
  interpreter changes tasks only there, which makes few runs worth many.
- **Not claimed:** that every order was tried, or anything about the runtime's own locks, which are F's.

## F. Sanitizers
- **The runtime:** every program of the scheduler and compatibility suites under address, and apart, thread: `toolchain/commands/tests/sanitize.sh NAZM OUT
  runtime`; in CI on Linux. The runtime is LLVM text, not C, so the undefined-behaviour checks, which clang puts in from C's source, have nothing in it.
- **Its shape:** a sanitized program takes the runtime of one that calls C: a system thread for each task, C's `malloc` for each block, no regions. The
  pool's own stack changes stay unchecked.
- **A program's C:** `nazm build --sanitize address|thread|undefined`, refused with `--release` and with the code generator that has none.

## G. Longer fuzzing
`nazm test --fuzz-time 60s`: new inputs, from a seed that is printed, until the time is up, keeping those that reach a branch D has not seen.

## Order
A and B, then C, E, D, F, G: each is of use without the next.
