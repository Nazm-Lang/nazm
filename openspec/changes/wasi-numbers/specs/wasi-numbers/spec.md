## MODIFIED Requirements

### Requirement: The Nazm-built nazm builds WASI modules
The Nazm-built `nazm` SHALL build `wasm32-wasip1` objects as the seed does — with its runtime defining
every symbol its units read — and refuse by name, before writing anything, a program that reaches
tasks, channels, networking, C, a process or a 128-bit integer. A program that formats or parses a
`Float` or an unsigned integer, or uses the atomic built-ins, SHALL build, and SHALL print what the native
build prints, byte for byte.

#### Scenario: A Float is printed
- **WHEN** a program prints `0.1 + 0.2`, `1.0e22`, `5.0e-324` and a `Float` read from the text `"2.5e-3"` and is built for `wasm32-wasip1` and run
- **THEN** it prints `0.30000000000000004`, `1e+22`, `5e-324` and `0.0025`, as the native build does

#### Scenario: An atomic
- **WHEN** a program that never starts a task uses `Atomic` and is built for `wasm32-wasip1`
- **THEN** it builds, the module has no instruction of WebAssembly's threads proposal, and it prints what the native build prints

#### Scenario: What WASI preview 1 has not got
- **WHEN** a program that spawns a task, or uses a 128-bit integer, is built for `wasm32-wasip1`
- **THEN** the build exits 1 saying the target "is WASI preview 1, one thread and no sockets" and names the part, and writes no objects
