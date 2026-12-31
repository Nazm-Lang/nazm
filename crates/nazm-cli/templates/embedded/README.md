# {{name}}

A freestanding program for `aarch64-unknown-none` (QEMU's `virt` board): no heap, no C library.

- `nazm check .` checks the whole program.
- `nazm test tests` checks the pure part on this machine.

It uses the board's registers, so `nazm run .` and `nazm build .` refuse it on this machine. Building
it for the board, the command at the top of `src/main.nz`, is not in this release of `nazm` yet.
