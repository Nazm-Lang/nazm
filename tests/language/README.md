# Language the seed does not have

Programs that use what the toolchain's language gained after the Rust seed was frozen (semantic epoch 92 on), so the
suites that compare the two cannot hold them. `run.sh NAZM` runs each case of `cases/`:

- `NAME.nz` with `NAME.out`: interpreted, and built with each backend, it writes exactly that and ends with status 0;
- `NAME.nz` with `NAME.err`: `nazm check` refuses it with exactly these errors, one `CODE LINE:COLUMN` a line.

Every `NAME.out` case is also held to be written as `nazm fmt` writes it.
