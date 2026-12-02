## N1 — findings

- [x] 1.1 Why each of the 16 numbers and 4 atomics programs is refused, and what the WASI runtime lacks — 2026-12-03: proposal *Why*; the refusal is `wasi_unhosted` (`rtgen.nz`), the symbols named by the registry's `Numbers` and `Base` parts, which `emit_wasi_runtime` never defines

## N2 — the constitution

- [x] 2.1 `docs/user/spec.md` *WASI* says what a module has (numbers, atomics) and has not (128-bit integers); `docsdata.nz` regenerated

## N3 — the runtime

- [x] 3.1 `rt_wasi_NUMBER_LIBC` (`snprintf`, `strtod`, `strtof`, `atoll`), `wasi-number/` with its source and checker; `OWN`
- [x] 3.2 `emit_wasi_runtime` includes the number runtime and the atomics where reached; `Needs.atomics`; the declaration de-duplication
- [x] 3.3 Evidence: `make.sh check` bad 0; `run.sh` default and `TARGET=wasm32-wasip1`; the module run under Node and wasmtime for a Float, an exponent, a subnormal, a parse and an atomic — 2026-12-03: `make.sh check` 10,121,481 cases, 0 differ (random doubles of every exponent, ties, subnormals, floats, strings to 1100 digits); a 30,000-iteration program (120,007 lines of `Float64`/`Float32` text, fixed and exponent forms, parses back) built for WASI and run under wasmtime 51 is identical to the native build; `values.nz` has no atomic instruction in its module; `run.sh` contained (`TARGET=wasm32-wasip1`, full set): runtime units 858 agree, 0 differ, program units as LLVM text 858 agree, MIR 1552, ops/document/`--debug` 1080 agree, runtime digest agrees; `tests/expected.txt` 13 of 13 agree

## N4 — the corpus

- [x] 4.1 `cargo xtask contained --profile p4t4 wasi-run`: `cargo xtask contained --profile p4t4 wasi-run` at 787402d5 (tree clean; the builder stage 1 built in the run from the seed, because the `linux-selfbuild` record, passed at 2348530a, is of the tree before the stray-file removal): passed, the tour at `-O0` and `-O2`, the failure and the three refusals as before; corpus 101 programs: 81 agree byte for byte (was 69), 0 differ, 1 stopped by the 1 MiB stack (`fail_defer.nz`), 19 refused by name (was 31): 128-bit integers 3, C library 2, C pointer 2, TLS 1, channels 12, networking 1, tasks 13; numbers 0 (was 16) and hosted base 0 (was 4)
