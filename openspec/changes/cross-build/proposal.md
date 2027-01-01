# One command builds for every system

## Why
`nazm build --target T` compiles for every hosted target from every host, and then stops: "this host has no linker for
T". Only macOS links for the other Mac architecture, and Linux for the other Linux one where its cross libraries are
installed. The user is left with `--objects`, `link.txt` and another system's toolchain to find (fix plan, step 8).

## What changes
- **A. Kits.** A kit is what a target's link needs beside the objects: a start file, symbol lists of the system's own
  libraries, or MinGW-w64's import libraries. An archive carries the kits of the other hosted targets.
- **B. The link.** With a kit, `nazm build --target T` links with LLD itself and writes the program. Without one, the
  refusal stays, and says what is missing.
- **C. Tests.** Each target's program is linked on each host in CI and run on its own system, x86_64 Linux on a real
  x86_64 machine among them.

## What does not change
A build for the host's own target links as before, by the same `clang`. `--objects` stays. No program's meaning, no
language rule, no runtime ABI, nothing in `crates/`.
