## 1. The lookup

- [x] 1.1 `objcache.nz` `shipped_identity` and `pipeline shipped`: the tool identity and configuration of a
      shipped unit (D2)
- [x] 1.2 `build.nz`: the shipped store (`bd_precompiled_root`, `NAZM_PRECOMPILED`), the lookup after the stores and
      before clang for the shared units, a refused entry counted as rejected (D3)
- [x] 1.3 `NAZM_PRECOMPILE_TO`: a build files the shared units it compiled under the shipped identity (D5)

## 2. The release

- [x] 2.1 `scripts/precompile-runtime.sh` (D5)
- [x] 2.2 `scripts/release-archive.sh --precompiled`, `scripts/verify-selfbuild.sh`, and their test on a synthetic
      store (`toolchain/selfbuild/tests/release-archive.sh`, 2026-12-08: passes on arm64 macOS) (D6)
- [x] 2.3 The store made and shipped by the release (a macOS `host-run` and the Linux contained run), with its size
      and entry count written here — at release
  - Done 2026-12-12 for macOS only, on the release commit 5978f94b: `scripts/precompile-runtime.sh` from each host self-build's stage 3 (`host-run`), 72 builds, 68 entries, 1.1 MB (aarch64) and 1.0 MB (x86_64), shipped by `release-archive.sh --precompiled`. The script refuses under macOS `/bin/bash` 3.2 (an empty `"${flags[@]}"` under `set -u`); the stores were made by a copy with that expansion guarded, kept outside the tree, and the script's fix follows the release. Linux: not shipped in 0.12.0, since `cargo xtask contained run` exports nothing (decisions log, 2026-12-12)

## 3. Tests

- [x] 3.1 `toolchain/commands/tests/precompiled.sh`: byte-identical executable with and without the shipped units,
      fewer units compiled, a changed entry refused and compiled, another level and a services set the store lacks
      compiled, a missing store, `--no-cache`; run by `linux-selfbuild.sh`
  - Done 2026-12-08: `cargo xtask contained --profile p4t4 run` (seed-built nazm, pl, cg): 9 passed, 0 failed (fresh, make, shipped byte-identical with 2 of 4 units reused, stale, level, services, services-shipped, missing, off).
- [x] 3.2 The Linux self-build still reaches its fixpoint with the change (`cargo xtask contained linux-selfbuild`)
  - Done 2026-12-08: `cargo xtask contained linux-selfbuild` passed (1286 s): stages 1 to 3 byte-identical, 68 corpus programs agree, 70 interpreter agreements, nazm-check agrees, L1 user builds pass.
- [x] 3.3 The macOS self-build and the archive's `verify-selfbuild.sh` with a real store — at release
  - Done 2026-12-12: both macOS self-builds passed (stages 1 to 3 byte-identical); `verify-selfbuild.sh ARCHIVE OUT` ok for both archives, the 68 precompiled units each held to its digest; `clean-install-test.sh` ok for both

## 4. Measurement (a quiet window the copyright holder chooses; never by the building agent)

- [ ] 4.1 `contained bench`: the cold `build-O0`/`build-O2` rows of arith, calls, sequences, sieve, strings and
      channels against `baseline-linux-aarch64.json`; re-save the baseline lower only on that evidence
