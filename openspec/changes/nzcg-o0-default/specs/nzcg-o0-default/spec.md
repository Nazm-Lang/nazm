## ADDED Requirements

### Requirement: `nzcg` is the default generator at `-O0` for a large program
`nazm build` without `--backend` SHALL generate with `nzcg` for an executable or library at `--opt-level 0` for a
target `nzcg` carries when `nzcg` is installed and the program's Core IR document is at least 262144 bytes, and with
LLVM in every other case, and `NAZM_BUILD_TRACE=1` SHALL record the choice with the size and the threshold; it SHALL never refuse a build for
that choice that `--backend llvm` would build.

#### Scenario: A small program
- **WHEN** `nazm build hello.nz` runs on a host with `nzcg` installed
- **THEN** the provenance document names the backend `llvm`

#### Scenario: A large program
- **WHEN** `nazm build words.nz` (773,367 bytes of Core IR) runs on a host with `nzcg` installed
- **THEN** the provenance document names the backend `nazm`

#### Scenario: A level where LLVM's optimiser is the point
- **WHEN** `nazm build --opt-level 1 hello.nz` runs
- **THEN** the backend is `llvm`

#### Scenario: A build `nzcg` does not carry
- **WHEN** the build asks for `--debug`, `--release`, `--emit-ir`, `--link`, `--runtime`, a board, or WASI
- **THEN** the backend is `llvm`

### Requirement: There is a way back to LLVM
`--backend llvm`, and `NAZM_BACKEND=llvm` where no `--backend` is given, SHALL build with LLVM at `-O0`; a
`NAZM_BACKEND` naming neither backend SHALL be a usage error.

#### Scenario: The flag beats the variable
- **WHEN** `NAZM_BACKEND=llvm nazm build --backend nazm hello.nz` runs
- **THEN** the backend is `nazm`

### Requirement: The programs agree
A program built by the default and by `--backend llvm` SHALL write the same standard output and standard error and
end with the same status.

### Requirement: A filled cache does less work
A build repeated with the caches filled SHALL start no code generator and compile no unit, SHALL make the runtime's
contract no more than once per stage file, and SHALL start fewer processes than the build that filled them.

#### Scenario: The second build
- **WHEN** `hello.nz` is built twice with `NAZM_BUILD_TRACE=1`
- **THEN** the second trace has no `spawn nzcg`, no `clang ... -c -o`, no `runtime-abi made`, and fewer `spawn` lines than the first
