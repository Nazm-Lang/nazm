# Language the seed does not have

Programs that use what the toolchain's language gained after the Rust seed was frozen (semantic epoch 92 on), so the
suites that compare the two cannot hold them. `run.sh NAZM` runs each case of `cases/`:

- `NAME.nz` with `NAME.out`: interpreted, and built with each backend, it writes exactly that and ends with status 0,
  the built ones having given back every sequence, string, channel and closure they allocated (`NAZM_MEMORY_REPORT`);
- `NAME.nz` with `NAME.err`: `nazm check` refuses it with exactly these errors, one `CODE LINE:COLUMN` a line.

With `NAZM_PIPELINE` set, the MIR validator must also catch every mutant of a `NAME.out` case's program.
Every `NAME.out` case is also held to be written as `nazm fmt` writes it.
