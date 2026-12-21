## D1. Where the choice is made

In `build_command` (`toolchain/commands/build.nz`), after the command line is read: `bo_backend_given` says whether
`--backend` was typed; if not, `bd_default_backend` answers. The option's own default is gone (it printed
`[default: llvm]`), so `Opts.backend` is `""` until then. `nazm run` sets its backend itself and does not pass here.

The answer is `NAZM_BACKEND` when set (`llvm` or `nazm`; another value is `exit 5`), else `nazm` only when every one of
these holds, else `llvm`: `--opt-level 0`; none of `--debug`, `--release`, `--emit-ir`, `--link`, `--runtime`,
`--board`, `--stack-watermark`; the target is one `bd_carried` names and not a board; `nzcg` is installed
(`NAZM_NZCG`, or `libexec/nazm/nzcg`). Each exclusion is a build the explicit `--backend nazm` refuses or does not
carry (`--debug`, `--release`, WASI, boards) or one the differential suites have not run on `nzcg` (the LLVM text,
foreign objects, a runtime artifact). Widening it later is a change to this list, not to the default.

An explicit `--backend nazm` (or `NAZM_BACKEND=nazm`) keeps the refusals it always had. A build whose backend the driver
chose (`Opts.implicit`) and whose generator then refuses a construct (`nzcg: refused: ...`, status 3) is started again on
LLVM, so the default is never a new refusal; the generator's crash, or a refusal that names nothing, is still a failure.
`default-backend.sh` holds both with a generator stage that refuses every program.

## D2. Why the warm cache was not faster

A build that uses the object stores asks, in this order: the pipeline for MIR and LIR (`build`, keyed lookups of the
generator's units when `nzcg`), `clang -###` for the C compiler's identity, the pipeline for the backend line
(`backend`), the pipeline for the units already stored (`llvm-get`). Each stage that keys an object needs the
runtime's contract, `nazm-runtime-abi=REVISION+DIGEST`, whose digest is BLAKE3 over the text of the runtime, entry,
heaps and every target's switch, errno, os, stack, init and TLS units (`runtime_digest_of`). It is a function of the
pipeline's own code, constant for a given `nazm-pipeline`, and every process recomputed it: 0.24 s of CPU each time in
an unoptimised stage, against a few milliseconds for a `clang -O0` of a small unit. `--no-cache` asked for none of it,
so a "cold" build (no cache) beat a "warm" one (cache filled). The `nzcg` path added a BLAKE3 of the generator's whole
image to each of `build` and `put`.

## D3. The memo

`bd_abi_memo` and `bd_generator_memo` (driver): key = kind, canonical path, size, modification time (nanoseconds) of the
stage file; file = `USER_CACHE/stage-memo/<first 32 hex of BLAKE3(key)>`, holding the key on its first line (checked on
reading, so a hash collision or a half-understood file is a miss) and the value on its second; written to a temporary
file and renamed. A rebuilt stage has another size or time, so another key. The value is handed to stages as
`--abi nazm-runtime-abi=R+D` and `--generator-id HEX`; a stage given neither computes it, so every direct use of the
pipeline (the test suites, `nazm runtime`) is unchanged. `--no-cache`, WASI (which keys nothing) and a disabled user
cache skip the memo.

The weakness is the one every size-and-time key has: a different file with the same size and the same nanosecond
modification time. A stage is a build output, and a build output rebuilt has a new time. `toolchain/pipeline/tests/run.sh`
holds `--abi` handed the true contract to produce exactly the unflagged identities, and another contract to produce
another.

## D4. Evidence is work, not time

`NAZM_BUILD_TRACE=1` prints `build-trace: spawn PROGRAM FIRST-ARGS` per process (`--abi` and `--generator-id` values
elided) and `build-trace: runtime-abi made|remembered`, `generator digest made|remembered`. `default-backend.sh` counts
them: the first build of `hello.nz` with empty caches starts the generator once, compiles the runtime's units
(8 for `nzcg`, 4 for LLVM), files them, and makes the contract once; the second starts no generator, compiles nothing,
files nothing, makes nothing, and starts 5 processes against 17 (`nzcg`) or 11 (LLVM).

## D5. The default's runtime is what the program reaches

The Nazm backend's runtime was every part of it (`NazmCodegen::baseline`, which the seed's build and so `build.sh`'s
comparison use): 8 units, compiled by clang on a cold cache, against the LLVM backend's 4, and larger text to write,
hash and look up on every build. The pipeline takes `--reached` (the LLVM backend's rule: the needs the lowering
recorded, and the program's own `single`); the driver passes it when it chose the backend itself, so an explicit
`--backend nazm` keeps the baseline and `build.sh` still compares byte for byte with the seed. Measured on `fib.nz`
(CPU, one loaded machine): the first build with empty caches compiles 3 units, not 8; `default-backend.sh` holds 62
programs equal in output, error and status to LLVM's. What is left over LLVM on a tiny program is fixed cost the
backends share or nzcg adds once: the stage admissions (the 1.4 MiB `nzcg` image is scanned, about 0.04 s CPU, a
host-run rule that is not memoised), the generator's image digest (first build only) and the generator process.
Per program the generator is the cheaper: over `toolchain/pipeline/main.nz` (24 MB of LLVM text, 17.5 MB of LIR)
`nzcg` took 1.93 s CPU where `clang -O0` took 4.70 s; over `words.nz`, 0.12 s against 0.45 s.

## D6. The default is chosen by the program's size

Quiet timing (`VERDICT2.md`, with a precompiled store) showed `nzcg` 0.14 s slower than LLVM on hello and fib (cold 0.591
against 0.451 s, 0.597 against 0.459) and faster on larger programs (words 1.666 against 1.908 s, the pipeline's `main.nz` 27.7
against 34.1 s). The fixed cost is a process, the generator's digest and the admission scan of its image; the saving is about 0.9 s of CPU per MB of
LIR over `clang -O0`. So the implicit choice (no `--backend`, no `NAZM_BACKEND`) is made after the front end by the size of the
program's Core IR document with sources (`bd_sized_threshold`, 262144 bytes): it is available before any stage runs, deterministic,
counts the library modules the program reaches, and is about 1.5 times the LIR. Crossover: the saving 0.9 s/MB x 0.64 MB LIR per MB of Core IR
equals 0.14 s at about 240 KB; hello (4,190 bytes) and fib (6,358) sit far below, words (773,367) well above. A build the driver
sends to `nzcg` and `nzcg` refuses still falls back to LLVM. The generator is not looked for, nor its image scanned, until the size says `nzcg`.
