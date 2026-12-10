## Context

`nazm build` (`toolchain/commands/build.nz`) asks the pipeline for the program's LLVM units and the
runtime's (`pipeline build`, `rtgen.nz` `runtime_units`), then `bd_llvm_objects` gives every unit an
object: looked up in the project's store and, for the units every project shares, the user cache
(`~/Library/Caches/nazm`, `~/.cache/nazm`), by the key `object_key(llvm_input(text), tool, config)`
(`objcache.nz`, `crates/nazm-cache`); on a miss compiled by clang and filed. `tool` and `config` come
from a `clang -###` probe of the user's compiler (`backend_of`): its banner and every argument it
resolved, so an object is another object under another compiler or another flags.

Which units are shared (`bd_plan(plan, "shared")` plus every runtime unit but `entry`), and what each
text depends on (`rtgen.nz`, `runtime_units`):

| unit | text depends on | program-independent |
| --- | --- | --- |
| `runtime` | the services the program uses (`Needs`: tasks, channels, sequences, io, join, strings, shims, stack, closures, foreign, numbers, files, net, wide, tls, single, boxes, atomics, supervise) | per services set |
| `switch` (tasks or channels), `init`, `stack`, `errno` (foreign or files), `os` (files), `tls` | the target only (and, under the small heap, the renamed allocator calls) | yes |
| `box`, `sv` | `small`, `single`, the program having a box or supervising | per flags |
| `small` | `needs.single` (one-thread builds) | per flag |
| `heap` | the heap limit | per limit (not shipped) |
| `entry` | the program's `main`, roots, stack size | no: the program's own, never shipped |
| `m0`, `gN` | the program | no |

Of these, every unit but `runtime` has a handful of variants per target. `runtime`'s text is a
function of the services set; the sets real programs reach are few (the benchmarks, the toolchain's own
programs and the tasks programs reach under ten). Hence shipping is by *text*, over the sets a corpus
reaches, not by unit name: a set not in the corpus misses and is compiled as now.

The self-build builds with `--no-cache`, so it never consults a store; a shipped store changes none of
its bytes.

## D1 The store, and where it lives

`libexec/nazm/objects/` beside `nazm-pipeline` and `nzcg` (`ut_libexec`, `release-0-12-0` 2.4), laid
out exactly as the object store is: `native/KE/KEY.nzo`, so the pipeline's `llvm-get` reads it with
no new reader (`store_get`, `entry_read`: the whole entry validated against its key, its recorded
inputs and its object's digest; any failure a miss). It is read-only to `nazm`: a build never writes
there. `PRECOMPILED.txt` beside it is the manifest (D6). `NAZM_PRECOMPILED=DIR` names another store,
`NAZM_PRECOMPILED=` (empty) turns the shipped store off; neither is documented for users beyond
`nazm doctor`-style debugging, they are what the test and the release step use.

One store holds every level and the archive's own target; a macOS archive does not ship the Linux
units. A build for a target the store has no entries for (`--target` another triple) simply misses.

## D2 The key: the unit's text, under the target and the arguments, not the compiler

An entry made by the release's compiler and read by a user's cannot be keyed by the user's `clang
-###` report: Apple clang and distribution clangs differ per machine, so almost no user would hit.
The shipped identity (`objcache.nz` `shipped_identity`, `pipeline shipped`) is therefore

    tool   = framed("nazm.shipped-tool/1", [target])
    config = codegen_config(compile arguments ++ [runtime_abi])

with the compile arguments exactly those `bd_compile_args` hands clang (`-O N`, `-Wno-override-module`,
`-c`, the target flags, `-ffunction-sections -fdata-sections` on ELF, `-flto=thin` for a macOS
`-O2` whole-program build) and `runtime_abi` the revision and digest every object key already carries
(`runtime_abi_of`). The input is `llvm_input(text)`: the unit's exact text. So a unit is another key
when its text, its optimisation level, its flags, its target or the runtime's generators change, and
never matches an entry made for another. No entry names a path or a time.

What is *not* in the key is the compiler. A user whose clang is not the builder's links objects the
builder's clang made for the same text and flags. This is the one trade of the design (decision
logged, 2026-12-08): the objects are position-independent code for the same triple and linked by
the user's own linker; the build's other units are the user's compiler's. Recorded in
`PRECOMPILED.txt` is the builder's `clang --version`; `nazm doctor` is not changed. If the holder
prefers the stricter rule (a hit only when the user's compiler banner equals the builder's), it is one
comparison in `bd_llvm_objects` and costs the hit for every user on another clang.

## D3 The lookup, and the fallback

In `bd_llvm_objects`, after the stores' `llvm-get` and before clang: for the shared units that missed,
and only when the build reuses objects (`--no-cache` reuses nothing, a WASI build keeps its frames from
clang's own output), `pipeline llvm-get SHIPPED_TOOL SHIPPED_CONFIG work ROOT NAME...` with the
shipped root. A `hit` fills `NAME.o`; every other line (`miss`, `rejected`, a stage that fails to
start, a store that does not exist) leaves the unit to be compiled by the next loop, as before. A
shipped hit counts as `reused` in the build report, a refused entry as `rejected`. Nothing is written to the
user cache for a shipped hit: reading the entry costs less than the digest of an entry written.

## D4 What is not shipped

`entry`, `m0`, the generic instances: the program's. `heap`: the heap limit is a number, and a
program is rarely built with one. WASI: its units are not objects the shipped store keeps, and its
stack bound reads clang's frame report. Targets other than the archive's own. A build with `--debug`
shares the keys by text, so debug units, whose text carries metadata, do not match and are compiled.

## D5 Making the store

`NAZM_PRECOMPILE_TO=DIR` (an environment variable, as `NAZM_LIBEXEC` is) makes `bd_llvm_objects` file
the shared units it compiled under the shipped identity in `DIR` (`pipeline llvm-put`). It is an
internal step, not an option of `build`. `scripts/precompile-runtime.sh BIN OUT [TRIPLE]` builds, with
`--no-cache`, the benchmark programs, a hello and the tasks program at `--opt-level` 0, 1, 2, 3, plain
and `--release`, collects `OUT/native/` and writes `OUT/PRECOMPILED.txt`
(`schema nazm.precompiled-runtime/1`, triple, commit, build-input digest, builder's clang, the number
of entries and each entry's SHA-256). It runs Nazm-built programs, so it runs where one may run: in
the contained runner on Linux, through `host-run` on macOS. The corpus is the list of programs in the
script; the services sets they reach are what ships.

## D6 Reproducible builds and the release archive

The entries are the deterministic bytes of the object and its header, so the store is the same files
for the same compiler and tree; `scripts/release-archive.sh --precompiled DIR` refuses unless
`PRECOMPILED.txt` is a `nazm.precompiled-runtime/1` for this triple, this commit and this tree's
build-input digest, every listed file is the file on disk and no other file is in `native/`; it copies
`native/` and the manifest to `libexec/nazm/objects/`, lists every file in `SELFBUILD.txt` as
`precompiled PATH SHA256`, and the archive stays the same bytes for the same inputs
(`reproducible-tar.py`). `verify-selfbuild.sh` checks each such file's digest and that the archive
holds no unlisted unit. The *stage* binaries are unchanged: the store is not an input of the
self-build, whose fixpoint it cannot move. Without `--precompiled` an archive is as before.

## Risks

- *A stale unit linked.* By construction not: the key is the unit's text digest under the arguments and
  the runtime's digest, and `entry_read` rechecks the key from the header and the object's digest.
- *A corrupt or truncated file.* A miss (`rejected`), compiled; test 4.2.
- *The builder's compiler differs from the user's.* D2: accepted, logged; the objects are what any clang
  of the same triple makes for that text.
- *Size.* One entry is the unit's object, tens of kilobytes at most; the corpus yields at most a few
  hundred entries per archive (measured when the step first runs, task 3.2).
- *A services set outside the corpus.* Misses for `runtime`; the other units still hit; the build is
  compiled as today for that unit.
