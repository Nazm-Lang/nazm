## W1 — the pipeline lowers for `wasm32-wasip1`

- [ ] 1.1 `target_supported` admits `wasm32-wasip1`; the refusal's list names it
- [ ] 1.2 The pointer width from the target (D1): a handle's layout, `argv`'s stride, a data relocation's width, the LIR document's `data_layout`; LP64 unchanged
- [ ] 1.3 The LLVM text for wasm32: the failure bit, inline probes, the plain section (D2); `pipeline build` writes the program's units and no runtime units until W2
- [ ] 1.4 Evidence: `run.sh` with `TARGET=wasm32-wasip1` (MIR, tables, ops, document, `--debug` agree with `nazm lir --target wasm32-wasip1`; runtime units unexecuted); `tests/wasm.sh` (program units' LLVM text agrees with the seed's `--emit-ir`); the default run and `TARGET=aarch64-unknown-linux-gnu` unchanged

## W2 — the WASI runtime in the toolchain

- [x] 2.1 `runtime_text.py` reads `wasi.rs` and `wasm.rs`; `rtext.nz` regenerated; the hosted texts and the runtime digest unchanged
- [x] 2.2 `rtgen.nz`: the WASI runtime (`emit_runtime`, `emit_entry`), with `nz.stack_limit` defined (D3)
- [x] 2.3 The refusals of what WASI preview 1 has not got, in the seed's words (tasks, channels, networking, C, processes)
- [x] 2.4 Evidence: `units.py` against the seed's units for programs without a stack check; `expected.txt` for the toolchain's own — 2026-12-02, `NAZM=target/debug/nazm TARGET=wasm32-wasip1 toolchain/pipeline/tests/run.sh` over the full set: runtime units 858 agree, 0 differ (222 inputs with LIR that `nazm build` refuses for WASI), program units as LLVM text 858 agree (1609 units), MIR 1552, tables, ops, document and `--debug` 1080 agree, 0 differ, the runtime digest agrees (unchanged). The default run (no `TARGET`): runtime units 1054 and object cache 1054 agree, 0 differ, and `tests/expected.txt` 13 of 13 agree, with the three `runtime-wasi` lines (the box unit and the stack check defining `nz.stack_limit`, D3) the toolchain's own

## W3 — the driver builds WASI objects

- [x] 3.1 `bd_carried` admits `wasm32-wasip1` for `--objects`; clang `-target wasm32-wasip1 -mbulk-memory`; no dead-strip flags, no libraries; `link.txt` and `wasi.mjs` as the seed writes them
- [x] 3.2 `N0381` for a C pointer on a 32-bit target; `--backend nazm`, `--release`, `--stack-size`, `--heap-limit` refused with the seed's words (`--backend nazm`: the seed's sentence, the toolchain's list; decisions-log 2026-11-30)
- [x] 3.3 `nazm runtime build --profile wasm` decided (ported or refused by name): refused by name (decisions-log 2026-11-30)
- [x] 3.4 Evidence: `toolchain/commands/tests/build.sh` WASI lines agree with the seed; the contained self-build carries them — 2026-12-02: `BUILD_MODES="wasi wasi-O2 wasi-debug" BUILD_ARGS=1 build.sh` over the 125 default inputs: 321 agree, 0 differ, 0 refused, 54 the toolchain's own (48 a runtime defining `nz.stack_limit` and agreeing in every other file, 6 a box unit); the args part 149 agree, 9 refused by name, 18 differ, the same 18 as at 732dac12 before this change (the frozen seed's runtime ABI 51 against the toolchain's 59, and the box unit), the six WASI lines among the agreeing. `cargo xtask contained --profile p4t4 linux-selfbuild` at afe3598c (tree clean): passed, stages 1 to 3 byte-identical, and L1's driver `linux-build: 10 passed, 0 failed`, its `wasm` line built by stage 3 (WebAssembly objects, `link.txt` naming `wasm-ld`, `wasi.mjs`, `bounds.json`)

## W4 — linked and run, contained (needs the holder's image decision)

- [ ] 4.1 `docker/contained.Dockerfile` gains `lld-19` and `nodejs`; image rebuilt
- [ ] 4.2 `cargo xtask contained wasi-run`: stage 3 builds the WASI programs, `wasm-ld` links, Node runs them: the tour at `-O0` and `-O2`, status 2 on failure, the sleep, every import WASI's
- [ ] 4.3 The corpus programs inside WASI's subset agree with their native answers; the rest refused by name, counted

## W5 — `nazm build` links and `nazm run` runs (only if the holder decides it)

- [ ] 5.1 The spec's *WASI* section changed first (constitution before code)
- [ ] 5.2 `nazm build --target wasm32-wasip1 -o app.wasm` links when `wasm-ld` is found; `nazm run --target wasm32-wasip1` runs under the runner (D6)

## W6 — the claim

- [ ] 6.1 `support.md`'s `wasm32-wasip1` row, `limitations.md`, the spec's *WASI* section, the capability matrix, from W1–W4's evidence
- [ ] 6.2 `rewrite-in-nazm` 4.2b and `r3-pipeline` 8.3 updated; `release-0-12-0` 1.2 ticked when W4 has passed
