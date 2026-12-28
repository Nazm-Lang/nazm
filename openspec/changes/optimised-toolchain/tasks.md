## 1 — Is it worth it

- [x] 1.1 `nazm build` of hello and words, cold, at `-O0` and `-O2`, by the toolchain built at each level (2026-12-29, performance log): at `-O1`, words 43% faster at `-O0` and 28% at `-O2`, hello 10 to 11%
- [x] 1.2 The level: `-O2` stopped the macOS self-build (the linker's memory), so `-O1`

## 2 — The change

- [x] 2.1 `SELFBUILD_LEVEL` in the macOS, Linux and Windows self-build scripts, for the shipped programs only

## 3 — The same answers

- [ ] 3.1 Objects, diagnostics and exit statuses of both toolchains over the corpus
- [ ] 3.2 The self-build's peak memory stays within `host-run`'s limit

## 4 — The gate

- [ ] 4.1 macOS self-build: stages 1 to 3 byte-identical
- [ ] 4.2 Windows self-build: reproducible, answers agree
- [ ] 4.3 Contained `selfbuild`
