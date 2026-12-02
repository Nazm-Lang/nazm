## Context

The seed's WASI target is the reference (`docs/user/spec.md`, *WASI*). Read from the code on
2026-11-29:

| Piece | The seed | The Nazm toolchain today |
| --- | --- | --- |
| Target | `Target::parse("wasm32-wasip1")` = `(Arch::Wasm32, Os::Wasi)`; `DataLayout::WASM32` (4-byte pointer, 8-byte `Int`, a `Str` still 24 bytes at 0/8/16) | `target_supported` refuses it; every layout LP64 |
| Lowering | `lower_unit(…, DataLayout::of(target))`: a handle (`Ints`, `Strs`, `Vec`, `Chan`, a function, a select) is `Lay(p, p)`; `argv`'s stride is `p`; LLVM data after a relocation resumes at `off + p` | `lay` (`lir.nz`): `word` is 8; `ops.nz` `iconst(fx, 8)` for `argv`; `llvm.nz` `at = off + 8`; `lir_document` `"pointer":8` |
| Failures | `Failures::Bit` on WASI (no unwinder), `Probes::Inline`, `Code::Plain` | `ll_module(t, unwind, platform, code)` has all three; Windows already takes the bit |
| Runtime | `runtime::wasi::emit_runtime(&needs)`: 17 `wasi_snapshot_preview1` imports, its base, `wasm::multi3`, a stack check, `core::board_heap_parts` and `heap_shims`, `IO`, the files part over WASI, `without_declarations_of_definitions`, the import attributes; `emit_entry` (`_start`) | hosted runtime only (`rtgen.nz`, `switch_target` answers `""` for wasm32) |
| Refusals | `freestanding_refusals`: a symbol the WASI runtime does not define, by part: tasks, channels, networking, C, … with "is WASI preview 1, one thread and no sockets" | the driver refuses the whole target (`bd_carried`) |
| Driver | `--objects DIR` only: `link.txt` (`libraries none; wasm-ld --stack-first -z stack-size=1048576 --export=_start -o module.wasm`), `wasi.mjs`; clang `-target wasm32-wasip1 -mbulk-memory`; no `--gc-sections`, no `-lm`, no LTO | refused (`build.nz`, `buildrt.nz` picks the `wasm` runtime profile but refuses the target) |
| Run | Node's `node:wasi` under `wasi.mjs` in `nazm-wasm:n64` (ignored tests) | none |

What a 32-bit pointer changes, measured: `nazm lir --ops` for `wasm32-wasip1` against
`aarch64-unknown-linux-gnu` over the 155 programs of `corpus`, `tests/compat/v1` and `examples`:
130 identical, 25 differ, only in constants (`const i64`), slot sizes, `zero` and `copy` widths — the
sizes of records and enums holding a handle. Data lines are identical (a `Str` constant's pointer is
at offset 0 either way); their LLVM printing differs, because four bytes of padding follow a 4-byte
pointer.

## Goals / Non-Goals

**Goals:** the toolchain written in Nazm builds `wasm32-wasip1` modules that the seed built, with the
seed's words for every refusal, held to the seed's text wherever the seed is right; run-verified in
the contained runner.

**Non-goals:** `wasm32-unknown-unknown` (unless the holder adds it, question 1), threads, tasks or
channels on WebAssembly, WASI preview 2 or sockets, the toolchain running as a module, `--backend
nazm` for wasm32, `--release` hardening for wasm32, a release archive.

## Decisions

**D1 — the pointer width is the pipeline's, from the target.** One integer, 8 or 4, carried in the
lowering context (`Lx`) and the LLVM printer (`LlMod`), set from `--target`. Every LP64 target
keeps 8, so no existing byte changes (the run over macOS and Linux shows it). The alternative, a
second lowering for 32 bits, duplicates what the seed did with one `DataLayout`.

**D2 — the failure bit, as on Windows.** WASI has no unwinder and no C personality; the seed's
`failures()` is `Bit` there. `llvm_unit` already chooses by target; wasm32 joins Windows' choice
(`unwind = false`), with inline probes and the plain section.

**D3 — the WASI runtime is ported as text, then owned.** As the hosted runtime was: `runtime_text.py`
reads `wasi.rs` and `wasm.rs`'s constants into `rtext.nz`, and `rtgen.nz` ports `emit_runtime` and
`emit_entry` by hand. The seed's runtime does not define `nz.stack_limit`, which every unit with a
stack check reads (defect, proposal item 2). The toolchain's WASI runtime defines it (a plain global,
the module being one thread) and its stack check uses it as the hosted one does; that function joins
`runtime_text.py`'s `OWN` list, and the WASI runtime is held to the seed's units for every program
without a stack check and to `expected.txt` for the ones with one.

**D4 — one thread, no scheduler.** The task asked whether the scheduler runs on one thread. It cannot
without switching stacks, and WebAssembly has no instruction to switch them: the toolchain's pool
switches with per-architecture assembly (`emit_switch`), and a WASI preview 1 host has no threads to
run workers on. The ways round are a whole-program transform (Binaryen's Asyncify, not in any image
here) or the stack-switching proposal (not in Node 20 or wasmtime's defaults). So the seed's rule
stays: a program reaching tasks or channels is refused by name (question 2).

**D5 — no WASI libc.** The seed's runtime defines every C function its parts call; a module imports
only `wasi_snapshot_preview1`. `wasi-libc` (Debian `wasi-libc`) and `libclang-rt-19-dev-wasm32` are
not needed and not installed. The link is `wasm-ld` alone.

**D6 — the runner.** Node's `node:wasi` is the seed's reference host, `wasi.mjs` is written beside the
objects, and Debian trixie packages `nodejs` 20.19.2 — so W4's evidence uses it. `wasmtime` is not in
Debian trixie (checked 2026-11-29: no candidate) or Homebrew's installed set here; it would be a
pinned upstream download. If W5 is taken, `nazm run` prefers `wasmtime` on `PATH` and falls back to
`node` with the reference host (question 4).

**D7 — contained.** The image cannot mount `/Volumes/Dev`, so as for Linux the workload runs from the
`src` tree the runner copies in. W4 adds `lld-19` (provides `wasm-ld-19`; `/usr/lib/llvm-19/bin/wasm-ld`)
and `nodejs` to `docker/contained.Dockerfile`, and a workload `wasi-run` that takes stage 3 of a
passed `selfbuild` record (or builds stage 1 from the seed when run alone), builds each WASI program
with it, links with `wasm-ld`, runs under `node --no-warnings wasi.mjs`, network none.

## Tools (checked 2026-11-29, nothing installed by this change)

| Tool | This Mac | `nazm-contained:1.98.1` |
| --- | --- | --- |
| clang with the wasm32 target | Apple clang 21.0.0 (`-print-targets`: wasm32, wasm64) | Debian clang 19.1.7 (wasm32, wasm64) |
| `wasm-ld` | not on `PATH`; Homebrew `lld@22` 22.1.8 (keg-only) has `/opt/homebrew/Cellar/lld@22/22.1.8/bin/wasm-ld` | missing; Debian `lld-19` provides it |
| Node with `node:wasi` | Node 24.13.0 (nvm) | missing; Debian `nodejs` 20.19.2 |
| `wasmtime` | missing | missing; not packaged by Debian trixie |
| WASI sysroot | not needed (D5) | not needed (`wasi-libc` packaged, unused) |
| `nazm-wasm:n64` (the seed's test image) | not present | — |

## Testing

- **W1, host:** `toolchain/pipeline/tests/run.sh` with `TARGET=wasm32-wasip1` through `host-run`:
  MIR, LIR tables, ops, the whole document and `--debug` against `nazm lir --target wasm32-wasip1`;
  the runtime-units comparison is `unexecuted` for this target until W2. A new
  `toolchain/pipeline/tests/wasm.sh` compares `pipeline --target wasm32-wasip1 --llvm build`'s program
  units with `nazm build --target wasm32-wasip1 --objects --emit-ir`'s, byte for byte. The default
  run (no `TARGET`) and `TARGET=aarch64-unknown-linux-gnu` must not change.
- **W2:** `units.py` against the seed's runtime units, and `expected.txt` for the toolchain's own.
- **W3:** `toolchain/commands/tests/build.sh` gains the WASI lines; the contained self-build carries
  them.
- **W4:** contained only (`cargo xtask contained wasi-run`), records `passed` with the module's
  answers; never timed.

## Risks

- The pointer width touches every record and enum layout: a missed site would make wasm32 layouts
  disagree with LLVM's. The 25 programs whose LIR differs are the check, and LP64 is held unchanged.
- `rtext.nz` grows by the WASI texts; the runtime digest (`objcache.nz`, `runtime_digest_of`) is
  made of the hosted units and must not move, which `run.sh`'s digest line checks; whether the WASI
  units join it (they are keyed by their text either way) is decided in W2.
- The seed's WASI runtime is the reference only where it is right (D3); where the toolchain departs,
  the evidence is a run (W4), not agreement.
- Node 20's `node:wasi` is marked experimental; the seed's reference host suppresses the warning.

## Questions for the holder (answered 2026-11-30)

The holder took every recommendation on 2026-11-30: WASI only (1); tasks and channels stay
refused (2); `lld-19` and `nodejs` join the contained image (3); Node's `node:wasi` is the only
runner (4); `nazm build` links a `.wasm` and `nazm run` runs it once W4 passes (5); the toolchain's
WASI runtime defines `nz.stack_limit` (6). The questions as asked:

1. Scope: `wasm32-wasip1` only (0.12.0 tasks 1.2), or `wasm32-unknown-unknown` too (the plan's A1
   and `r3-pipeline` 8.3 name both)? Recommended: WASI only for 0.12.0; the freestanding module is a
   smaller follow-up (`wasm.rs`, 227 lines).
2. Tasks and channels under WASI: keep the seed's refusal (recommended), or fund a one-thread
   scheduler through Asyncify (a Binaryen pass over every module, a new tool)?
3. The contained image: add Debian's `lld-19` and `nodejs` to `contained.Dockerfile` and rebuild
   `nazm-contained:1.98.1` (W4)? Recommended: yes; both are Debian trixie packages, unpinned as the
   Dockerfile's other packages are.
4. The runner: Node's `node:wasi` only (recommended for the evidence), or also `wasmtime` (a pinned
   upstream binary in the image, and `brew install wasmtime` on this Mac, a system-wide install)?
5. W5: should `nazm build` link a `.wasm` and `nazm run` run it, changing the spec's "never linked
   by `nazm build`"? Recommended: yes for 0.12.0 if W4 passes, with `--objects` kept.
6. The seed defect (`nz.stack_limit`): accept that the toolchain's WASI runtime departs from the
   frozen seed there (D3), with a run as its evidence? Recommended: yes; the seed stays frozen.
