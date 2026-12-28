## Why

The language study (`docs/internal/language-study.md`, 3.4) measured a one-file build at 7x C's, and found that the
warm user cache was no faster than a cold build. Decision H2 (2026-12-19) made `nzcg`, Nazm's own code generator, the
default for `-O0`: it is the lever on compile time, `-O0` is what a person types while writing, and LLVM stays for
`-O1` and above where its optimiser is the point. 0.13 milestone M2.

Two things stood in the way. `nazm build` still defaulted to LLVM at every level. And the cache lookup cost about as
much as it saved: every stage run that keyed an object (`nazm-pipeline ... build`, `backend`, `put`) wrote the whole
runtime's text for six targets and hashed it to get the runtime's contract (`runtime_digest_of`, a quarter of a second
of CPU), and hashed the code generator's whole image; a warm LLVM build did that once, a warm `nzcg` build twice and a
cold one three times, which is more than compiling the four small runtime units at `-O0` costs.

## What Changes

- **The default.** `nazm build` without `--backend` generates with `nzcg` for a large program (at least 256 KiB of
  Core IR) that is a plain executable or library at `--opt-level 0` for a target `nzcg` carries, and with LLVM
  otherwise (a small program, where `nzcg`'s fixed cost exceeds what it saves): `--opt-level 1` and up, `--debug`,
  `--release`, `--emit-ir`, `--link`, `--runtime`, `--board`, a target `nzcg` does not carry (WASI, boards), or an
  installation with no `nzcg`. A refusal is never the price of the default: a build the explicit `--backend nazm`
  would refuse stays on LLVM.
- **The escape hatch.** `--backend llvm` (existing), and `NAZM_BACKEND=llvm` (new, the same question asked by the
  environment; `nazm` is the other value, anything else is a usage error, 5). The flag beats the variable.
- **The warm cache.** The driver asks the pipeline for the runtime's contract once per stage file and remembers it
  in the user cache (`stage-memo/`, keyed by the file's canonical path, size and modification time), as it does the
  BLAKE3 digest of the `nzcg` image; stages are handed them with `pipeline --abi` and `--generator-id` and compute
  neither. Without a user cache each stage makes its own, as before.
- **`NAZM_BUILD_TRACE=1`**: one line on standard error for every process a build starts and for each memo answer,
  so what a build ran and what it skipped is counted, not timed.
- **Help and docs.** `nazm build --help` describes the choice (the option no longer prints `[default: llvm]`);
  the guide says so.

## Not in this change

- The timing target (cold `-O0` at least 2x faster than LLVM `-O0`): measured by the main session in a quiet window.
- `nazm run` already uses `nzcg`; it is unchanged. `nazm test`, `nazm bench` and `nazm profile` keep their own choices.
- The seed (`crates/nazm-cli`) is frozen and keeps LLVM as its default; the comparison harness runs the Nazm side with
  `NAZM_BACKEND=llvm` where it compares command lines that name no backend.
