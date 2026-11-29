## ADDED Requirements

### Requirement: The pipeline lowers for wasm32-wasip1 as the seed does
The Nazm-written pipeline SHALL accept `--target wasm32-wasip1` and lower a program with 4-byte
pointers and an 8-byte `Int` (`docs/user/spec.md`, *WASI*), its MIR and LIR byte for byte the frozen
seed's `nazm lir --target wasm32-wasip1`, and every 64-bit target's output unchanged.

#### Scenario: A program with handles in its records
- **WHEN** `pipeline --target wasm32-wasip1 ops` runs on a program whose records hold a sequence
- **THEN** its record sizes and copy widths are the seed's for wasm32, and the same program's text for `aarch64-unknown-linux-gnu` is unchanged

#### Scenario: The LLVM text of a WASI unit
- **WHEN** `pipeline --target wasm32-wasip1 --llvm build` writes a program's units
- **THEN** each program unit's LLVM text is the seed's `nazm build --target wasm32-wasip1 --emit-ir` text, failures carried by the failure bit

### Requirement: The Nazm-built nazm builds WASI modules
The Nazm-built `nazm` SHALL build `wasm32-wasip1` objects as the seed does — with its runtime defining
every symbol its units read — and refuse by name, before writing anything, a program that reaches
tasks, channels, networking, C or a process.

#### Scenario: A WASI module runs
- **WHEN** `nazm build --target wasm32-wasip1 --objects DIR tour.nz` runs, `DIR`'s objects are linked by the `wasm-ld` line of `DIR/link.txt`, and the module runs under `node wasi.mjs module.wasm ROOT x y z`
- **THEN** it prints the tour's expected lines, writes its files beneath `ROOT` only, exits 0, and imports only from `wasi_snapshot_preview1`

#### Scenario: What WASI preview 1 has not got
- **WHEN** a program that spawns a task is built for `wasm32-wasip1`
- **THEN** the build exits 1 saying the target "is WASI preview 1, one thread and no sockets" and names tasks, and writes no objects
