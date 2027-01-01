# The bootstrap: how the toolchain is built, and what that trusts

**One document for the whole subject.** It says how the Nazm toolchain is built from the frozen
Rust seed, why a release can be trusted to be what its source says, and what that does not
establish. `capability-matrix.md` is the authority on what is implemented; `runbook.md` owns how to
run any of this safely.

---

## 1. The chain

**The Rust implementation (`crates/`) is frozen as the seed.** It is stage 0: it is never shipped, and
it changes only by a recorded exemption (*The seed gate* below). Everything a release ships is built by
Nazm.

```
seed (Rust nazm, LLVM backend, --release)
  └─ stage 0 builds nazm, pl, cg               (the builder: `nazm build`, the pipeline, the code generator)
       └─ stage 1: the stage-0 builder builds the nine programs of toolchain/selfbuild/programs.txt
            └─ stage 2: the stage-1 builder builds the nine
                 └─ stage 3: the stage-2 builder builds the nine      stage 1 = stage 2 = stage 3, byte for byte
```

**The nine programs** (`toolchain/selfbuild/programs.txt`, read by both self-build scripts): `nazm`
(`toolchain/commands/nazm.nz`), `pl` (pipeline), `cg` (code generator), `fe` (`compiler/diagnose.nz`),
`mcp`, `mutate`, `jtool`, `interp`, `check`. A release ships four of them (`nazm`, `mcp`, `pl`, `cg`: `bin/nazm`,
`bin/nazm-mcp`, `libexec/nazm/nazm-pipeline`, `libexec/nazm/nzcg`); the other five are built and compared by the
self-build and are the harness's and front end's own programs.

| Step | What it is | Where it runs |
| --- | --- | --- |
| `toolchain/selfbuild/host-selfbuild.sh aarch64\|x86_64 OUT` | seed, then stages 1 to 3, every Nazm-built step one `host-run` (2 GiB counted heap at most, one at a time); x86_64 under Rosetta. Writes `OUT/fixpoint.txt` last, only when every check passed | macOS host (`runbook.md`, *The macOS self-build*) |
| the comparisons inside it | the fixpoint whole; Core IR of the last stage's front end against the seed's, nine documents; the corpus built by the last stage and by the seed and run both ways (programs with no counted heap are counted apart, not run on the host); the interpreter built by the chain against the seed's `run --interpret`; `nazm-check` byte for byte; the 256 MiB heap probe, which stops with N0406 | same |
| `toolchain/selfbuild/selfbuild.sh` | the same chain on Linux aarch64; **internal**, contained only (`cargo xtask contained selfbuild`); no Linux target is released at the cut-over | the contained container |
| `toolchain/selfbuild/windows-selfbuild.sh HOST OUT` | a passed macOS stage 3 builds the nine for `x86_64-pc-windows-gnu` twice (the two builds compared) and for the Mac (the reference); the Windows programs run on the Windows host only through `win-run.ps1`; writes its own `fixpoint.txt` naming its builder. There is **no Windows-native fixpoint**: Windows programs are built by the macOS stage 3 | macOS builds, a Windows host runs |
| `scripts/release-archive.sh [--windows-cc ZIP] [--kits DIR [--cross-lld TARBALL] \| --no-cross] TRIPLE RECORD_DIR OUTDIR` | packages the four shipped programs of a passed self-build of this commit (macOS: stage 3; Windows: the first of its two builds) as `nazm-TRIPLE.tar.gz` by `scripts/reproducible-tar.py`, with `SELFBUILD.txt`, and rewrites `SHA256SUMS`. Refuses unless the record passed for this commit, this build-input digest and a clean tree; has no code path that copies a seed binary. Windows needs `--windows-cc`, llvm-mingw's release as `scripts/windows-cc/FILES.txt` pins it: the archive's own clang and linker. Every archive needs `--kits`, which `scripts/cross-kits/make.py CLANG LLD OUT --windows CC` makes (CC from `scripts/windows-cc/copy.py`), and all but Windows `--cross-lld`, llvm-mingw's release as `scripts/cross-kits/LLD.txt` pins it | host |
| `scripts/verify-selfbuild.sh ARCHIVE [OUT]` | unpacks and reads, running nothing: each shipped file is its recorded digest, the last stage, and equal to the stage before; with a reader's own `OUT` of the same commit, the same bytes as its stage 3. `scripts/sign-release.sh` runs it on every archive first | host |

`fixpoint.txt` (`nazm.selfbuild-record/1`) names the commit, whether the tree was clean, the build-input digest
(`scripts/source-digest.sh`, taken at the start and the end of the run), the seed's SHA-256, the environment's,
one `sha256 STAGE NAME DIGEST` line per built file, and ends with `result passed`. Any later commit
invalidates it, so the archives of a release are made last, from self-builds of the release commit.

**What is recorded, and what is not.** Recorded in `openspec/changes/r8-cut-over/tasks.md` (16.3, 16.4, 17.1, 18.1a):
aarch64 and x86_64 self-builds passed on the host with stages 1 to 3 identical; the Windows set built twice
identically and run on a Windows host with the shortfalls stated there; a dry-run archive for
`aarch64-apple-darwin` reproduced byte for byte and verified. **Not yet done** (18.1b, the release gate): the
archives of all three targets from the release commit, signing, publishing. The macOS fixpoint is a claim about
the chain on that host's SDK and clang; reproducing across machines or toolchains is not claimed
(`environment.txt` names them). Nothing here times anything.

**The seed gate.** `cargo xtask check` includes *seed freeze* (`xtask/src/seed.rs`). The seed's paths are the
crates `nazm-cli` builds with (the closure of its normal and build dependencies under `crates/`, read from the
manifests) and `Cargo.toml`, `Cargo.lock`, `rust-toolchain.toml`, `.cargo/config.toml`. `xtask/`, `fuzz/` and the
crates outside that closure are tests and tools of the seed, not the seed. `docs/internal/seed-freeze.txt` holds
the digest of those files; a change to any of them fails the gate until the copyright holder appends
`exempt DATE | PATH | REASON | NEW-DIGEST` to it. The gate cannot tell who edited the record; that is a review
rule. The seed changes only to keep building the toolchain (`rewrite-in-nazm` decision 4).

---

## 2. What backs the chain, besides the fixpoint

The fixpoint says the toolchain reproduces itself; it does not say the toolchain is right. Two
corpora say what it must do, and both are run by the Nazm-built `nazm`, not only compared with the seed.

- **The conformance corpus** (`compiler/conformance/`): `modules/NAME/` are multi-module programs whose
  `main.nz` must print `expected`, and `refused/NAME.nz` are programs that must be refused with the code
  named on their first line (`// expect: CODE`). A case is changed only with the rule it tests.
- **The parity probes** (`toolchain/conformance/parity/`): 21 programs, one per language feature
  (closures, tasks, contracts, effects, failures, FFI, modules, syntax, traits, types), each with a
  `NAME.expected`. `helper.nz` is the module `modules-files.nz` imports. `nazm run` builds each natively,
  and its output, and its exit status for a run-time failure, must equal the expectation. The
  self-build's corpus legs build the same probes with the last stage and with the seed and compare.

`toolchain/commands/tests/conformance.sh` runs both. The selfhost suite
(`crates/nazm-cli/tests/selfhost.rs`, contained only) still holds `compiler/lexer.nz` and
`compiler/parser.nz` against the seed's lexer and parser, token for token and node for node, on every
source in the tree. Differential agreement finds disagreement; it cannot find a mistake both sides
share, which is why the expectations are also written by hand.

## 3. What this does **not** establish

- **Not correctness.** A fixpoint is reproducibility of the toolchain by itself. The corpora and the
  differential tests speak to correctness, against the seed and against written expectations.
- **Not independence from the seed.** The seed is the one trusted starting point: stage 0 is the
  Rust `nazm`, and a defect it shares with the toolchain would survive every comparison. It is frozen and
  changes only by a recorded exemption; it is never shipped.
- **Not independence from external tools.** `clang`, the macOS SDK and libc are inputs. The macOS
  fixpoint is a claim about that host's SDK and clang; reproducing across machines or toolchains is not claimed.
- **Not a second machine's word.** Until the rebuild of section 4 has run, one machine says all of this.
- **Not a Windows fixpoint.** Windows programs are built by the macOS stage 3 and run on a Windows host.

## 4. Reproducing it

`runbook.md` (*The macOS self-build*) owns the commands and the memory ceiling. The scripts refuse to run
without one: a stage written in Nazm allocates without bound and reaches the machine rather than the
process, and setting `NAZM_CONTAINED=1` on the host to satisfy a refusal is exactly the mistake the
refusal exists to prevent.

**On another machine** (`openspec/changes/release-trust/`). `scripts/rebuild-compare.sh` builds the two Linux targets
of a release again, in the container, from the commit the archive names, and compares every byte;
`.github/workflows/rebuild.yml`, started by hand, does it on a GitHub arm runner. **It has not run yet**, so nothing is claimed
from it. The macOS and Windows programs are left out: Apple's clang and SDK, and Homebrew's MinGW-w64, are not pinned
here, and other versions write other bytes.

## 5. History

Until December 2026 the repository also held a first-generation compiler written in Nazm
(`compiler/analyse.nz`, `emit.nz`, `module.nz`, `check.nz`, driven by `compiler/bootstrap.sh`), built
as a bootstrap: the Rust compiler built it (C1), it built itself (C2), and that built itself again (C3), with
C2 and C3 compared. It showed that Nazm could express a compiler, and it was the first fixpoint. It
covered a subset of the language, with a declared list of built-ins it did not carry, and from the cut-over
(R8, 2026-11-05) it was no longer the release path: what ships is the toolchain in `toolchain/`, built by
the chain above.

It was removed in bootstrap removal steps R3 and R4 (commits `4c1fcc9d` and `abe29094`, 2026-12-19)
because the toolchain's own self-build had replaced what it established, and keeping a second compiler
meant keeping a second copy of the runtime text and of the built-in table in step with the seed. Its 21
parity probes were kept and moved to `toolchain/conformance/parity/`, each with an expected output; the
repository map's roots became `parser.nz` and `lexer.nz`; the bench cell "build the whole compiler"
became the series `compiler-diagnose`. The measurements and design notes it left are history, in
`performance-log.md`, `decisions-log.md` and the archived OpenSpec changes.

**The memory model it was designed under.** The first compiler was designed to need only `Int`, `Bool`, `Str` and
growable arrays of `Int` and `Str`, in parallel arrays addressed by index. Its memory model was stated as a
limitation, not discovered as a bug: storage was allocated from a process-lifetime region that is never freed,
because a compiler reads input, writes output and exits. The consequence was named at design time: peak memory
grows with input size and with the number of intermediate strings, so string building uses an array and one join
rather than repeated concatenation. On 2026-09-21 three stage drivers built strings with `str_concat` in a
loop anyway, and the quadratic retention took the machine down three times. `runbook.md` carries the incident and the
containment rules it produced; those rules apply to every stage written in Nazm and are not relaxed. The
memory model has since changed: storage is reclaimed under `docs/user/spec.md`'s memory constitution, and a loop
of appends to a `let mut` string is linear. The containment rules stay because a stage that allocates without
bound still reaches the machine rather than the process.

## 6. The provenance statement

Each archive has a statement beside it, `nazm-TRIPLE.tar.gz.intoto.json`: an in-toto Statement v1 with the SLSA
provenance v1 predicate, written by `scripts/release-archive.sh` and listed in the signed `SHA256SUMS`. It is made from the
archive's `SELFBUILD.txt` and from nothing else, so `scripts/release-provenance.py check ARCHIVE STATEMENT` makes it
again and compares the bytes. The first release to carry one is the one after 0.13.2.

### Nazm self-build v1

The `buildType`: the chain of section 1. `externalParameters` are the source commit, the target and the version;
`internalParameters` the self-build's script, backend, heap limit, build-input digest and tools; `resolvedDependencies`
the source, the seed and, for a target that is cross-built, the builder; `byproducts` the digests of the self-build's
records. The precompiled runtime units of the macOS archives are built after the chain by its last stage, and are listed in
`SELFBUILD.txt`. If what any field means changes, the type becomes v2.

### The release builder

The `builder.id`: the maintainer's own machine, running the repository's self-build scripts (in the contained runner for
Linux). It is not a hosted build service, and nobody but the maintainer says what it did. **No SLSA level is claimed**:
level 2 needs a hosted platform that signs the provenance itself. What a reader can do without trusting that machine is
build the programs again (section 4).
