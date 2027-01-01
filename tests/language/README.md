# Language the seed does not have

Programs that use what the toolchain's language gained after the Rust seed was frozen (semantic epoch 92 on), so the
suites that compare the two cannot hold them. `run.sh NAZM` runs each case of `cases/`:

- `NAME.nz` with `NAME.out`: interpreted, and built with each backend, it writes exactly that and ends with status 0,
  the built ones having given back every sequence, string, channel and closure they allocated (`NAZM_MEMORY_REPORT`);
- `NAME.nz` with `NAME.err`: `nazm check` refuses it with exactly these errors, one `CODE LINE:COLUMN` a line;
- `NAME.nz` with `NAME.interface`: `nazm interface` prints exactly that, which is what a module that imports it is checked again for.

With `NAZM_PIPELINE` set, the MIR validator must also catch every mutant of a `NAME.out` case's program.
Every `NAME.out` case is also held to be written as `nazm fmt` writes it.

## The thread sanitizer

Handles have counts that are not atomic, so `give` and `chan_give` must leave nothing to the giver. `give-tasks.nz` is the
program to check that with, on a machine with clang: `nazm build --emit-ir give-tasks.nz --out T` leaves the program's and the
runtime's LLVM text beside `T` (`T.*.ll`); add `sanitize_thread` to every `define` (before `section`), but for those of `T.switch.ll`;
compile each with `clang -x ir -O1 -fsanitize=thread -c`, link them with `clang -fsanitize=thread`, and run with
`NAZM_SCHEDULER=threads`. It must report nothing. The same program with `release` and `acquire` made `monotonic` in
`T.runtime.ll` and `T.sv.ll` must report races: else the run shows nothing. Run on macOS 27 (arm64), 2027-01-01.
