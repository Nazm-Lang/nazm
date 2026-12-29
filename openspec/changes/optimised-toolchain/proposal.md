# The shipped toolchain is built at -O1

## Why

The programs in a release archive are built by the self-build scripts with `--release` and no `--opt-level`, so at the
default, `-O0`. `--release` hardens and strips; it does not optimise. Every command a user runs is therefore slower than
it needs to be.

## What changes

- The self-build scripts build the shipped programs at `--opt-level 1` in every stage a Nazm-built builder builds
  (`SELFBUILD_LEVEL`, 1 by default; 0 is what 0.12.0 did).
- Stage 0, the corpus programs, the probes and the contained `selfbuild` stay as they are.

No change to the language, the runtime ABI or any command's options.

## Why not -O2

At `-O2` a macOS build optimises the whole program in its link. For `nazm` the linker then peaks at 3.1 GB (2.7 GB with two
threads), past the 2 GiB and margin a macOS step may use: the first self-build at `-O2` was stopped for it on 2026-12-29.
`-O1` has no such link, peaks at 1.2 GB, and keeps nearly all of the speed.

## Accepted only when

1. a build is clearly faster with the `-O1` toolchain (tasks 1);
2. the `-O0` and `-O1` toolchains write the same bytes and the same diagnostics over the corpus (tasks 3);
3. the stages are byte-identical on macOS, and the Windows builds reproduce and agree (tasks 4).
