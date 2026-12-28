# The shipped toolchain is built at -O2

## Why

The programs in a release archive are built by the self-build scripts with `--release` and no `--opt-level`, so at the
default, `-O0`. `--release` hardens and strips; it does not optimise. Every command a user runs is therefore slower than
it needs to be.

## What changes

- The self-build scripts build the shipped programs at `--opt-level 2` in every stage a Nazm-built builder builds
  (`SELFBUILD_LEVEL`, 2 by default; 0 is what 0.12.0 did).
- Stage 0, the corpus programs, the probes and the contained `selfbuild` stay as they are.

No change to the language, the runtime ABI or any command's options.

## Accepted only when

1. a build is clearly faster with the `-O2` toolchain (tasks 1);
2. the `-O0` and `-O2` toolchains write the same bytes and the same diagnostics over the corpus (tasks 3);
3. the stages are byte-identical on macOS, and the Windows builds reproduce and agree (tasks 4).
