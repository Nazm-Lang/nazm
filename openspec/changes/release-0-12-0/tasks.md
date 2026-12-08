## 0. The holder's decisions (proposal.md, *Decisions for the holder*)

- [x] 0.1 Scope: all five items are in 0.12.0 (the copyright holder, 2026-11-28)
- [x] 0.2 Supervision's form: a library over links, monitors and exit reasons (2026-11-28)
- [x] 0.3 The million-connection host (this Mac, Docker Linux, capped); the token benchmark on the Claude subscription; the study as desk research (2026-11-28)

## 1. Platforms (decided 2026-11-05)

- [x] 1.1 Linux `x86_64` and `aarch64`: the Nazm-built toolchain, ELF from Nazm's code generator, a release archive — `linux-toolchain` L1–L5 all done (2026-11-28; #61, fb6cd88e, 07949add): aarch64 self-build release grade, x86_64 cross-built and run under emulation only, archives with clean-install tests in Debian 13, the claim in support.md/getting-started.md
- [x] 1.2 `wasm32-wasip1` through the Nazm-built toolchain — `wasm-toolchain` W1–W4 (W4 PR #85, 2026-12-02): stage 3 of a byte-identical contained `linux-selfbuild` builds WASI modules, linked by `wasm-ld` (LLD 19) and run under Node's `node:wasi`; the tour at -O0 and -O2, every import `wasi_snapshot_preview1`; corpus 69 of 69 comparable programs agree with native, 0 differ, 31 refused by name, 1 stopped by the 1 MiB stack. W5 (`nazm build` links, `nazm run` under wasmtime or Node) and W6 (the claim) follow in PRs #87 and #88
- [ ] 1.3 Windows TLS run on a Windows host; `httpd` agrees with the Mac

## 2. Carried from 0.11.0

- [ ] 2.1 R8 11.1 and 14.1: the open refusals and defects their text names
- [ ] 2.2 R1.5 8.1 (a faster linker in the contained image) and 8.4 (the mutate baseline across `--resume`)
- [ ] 2.3 Cheaper cold builds: the shared runtime units precompiled per optimisation level
- [x] 2.4 A program's own path: an installed `nazm` started by a full path finds its stages (#97, a247bd11: `/proc/self/exe` on Linux, the shell's `_` elsewhere; a non-shell start on macOS/Windows still needs `NAZM_LIBEXEC`, limitations.md)

## 3. The five gaps (in 0.12.0, 0.1)

- [ ] 3.1 Fan-in and task start-up fixed and re-measured; then 1,000,000 connections on a small Linux host, published with the method
- [ ] 3.2 Supervision: links, monitors and exit reasons in the spec and runtime; `@std/supervise`; diagnostics, tests; deadlock detection considered in the same design
- [ ] 3.3 Desk study: sources and aspects, the cross-language comparison, novice mistakes as Nazm programs, findings turned into diagnostic and guide changes
- [ ] 3.4 Token benchmark: the driver for `research/evaluation.md` over `claude -p`, paced and resumable; the 5-task trial, then the full run
- [ ] 3.5 One-block box, size-class allocator, move-aware MIR; binary-trees re-measured in a quiet window

## 4. Release

- [ ] 4.1 The 0.11.0 release gate plus the Linux legs; notes, archives, nazm.dev, homebrew-tap
