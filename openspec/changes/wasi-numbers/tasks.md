## N1 — findings

- [x] 1.1 Why each of the 16 numbers and 4 atomics programs is refused, and what the WASI runtime lacks — 2026-12-03: proposal *Why*; the refusal is `wasi_unhosted` (`rtgen.nz`), the symbols named by the registry's `Numbers` and `Base` parts, which `emit_wasi_runtime` never defines

## N2 — the constitution

- [ ] 2.1 `docs/user/spec.md` *WASI* says what a module has (numbers, atomics) and has not (128-bit integers); `docsdata.nz` regenerated

## N3 — the runtime

- [ ] 3.1 `rt_wasi_NUMBER_LIBC` (`snprintf`, `strtod`, `strtof`, `atoll`), `wasi-number/` with its source and checker; `OWN`
- [ ] 3.2 `emit_wasi_runtime` includes the number runtime and the atomics where reached; `Needs.atomics`; the declaration de-duplication
- [ ] 3.3 Evidence: `make.sh check` bad 0; `run.sh` default and `TARGET=wasm32-wasip1`; the module run under Node and wasmtime for a Float, an exponent, a subnormal, a parse and an atomic

## N4 — the corpus

- [ ] 4.1 `cargo xtask contained --profile p4t4 wasi-run`: the new table; newly built programs agree with native byte for byte
