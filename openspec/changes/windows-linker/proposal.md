# The Windows archive's own compiler and linker

## Why
On Windows, `nazm build`, and `run` and `test` without `--interpret`, start `clang` from `PATH`, and no Windows PC has
one for MinGW-w64. A user has to find llvm-mingw, unpack 750 MB and change `PATH` before the first native program (fix
plan, step 5). macOS and Linux have a one-line answer; Windows does not.

## What changes
- **A. One choice.** A single function, `toolchain/commands/cc.nz`, says which C compiler driver `nazm` starts: the one
  `NAZM_CLANG` names, else on Windows the archive's own, else `clang` on `PATH`. The object cache key, the provenance
  record and `nazm doctor` name the one used.
- **B. The Windows archive carries it**, at `libexec/nazm/cc/`: clang, LLD, the C runtime's start files and import
  libraries, 70 files of llvm-mingw's 9,053. `scripts/release-archive.sh --windows-cc ZIP` copies them from llvm-mingw's
  release, whose SHA-256 is pinned, and nothing else. Their licences go with them.
- **C. Tests** on Windows with nothing but `System32` on `PATH`.

## What does not change
macOS and Linux, and a Windows `nazm` outside an archive, start the same `clang` as before when `NAZM_CLANG` is not set.
No program's meaning, no language rule, no runtime ABI. Microsoft's SDK is still not used. Nazm still does not compile C:
the archive has no C headers.
