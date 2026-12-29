## ADDED Requirements

### Requirement: Optimised shipped programs
The programs of a release archive SHALL be built at `--opt-level 1`.

#### Scenario: a macOS self-build
- **WHEN** `toolchain/selfbuild/host-selfbuild.sh aarch64 OUT` runs with no `SELFBUILD_LEVEL`
- **THEN** every program of stages 1 to 3 is built with `--opt-level 1`, no step passes `host-run`'s memory limit, and the stages are byte-identical

### Requirement: The level changes no answer
A toolchain built at `-O1` SHALL write the same objects, diagnostics and exit statuses as the same source built at `-O0`.

#### Scenario: the corpus
- **WHEN** both toolchains build and check every program of the corpus
- **THEN** each pair of outputs is the same, byte for byte
