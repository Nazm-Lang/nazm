## ADDED Requirements

### Requirement: A check is removed only when it cannot fail
The range analysis SHALL remove an overflow or bounds check only when it proves, from the function's own
LIR, that the check's condition always takes the successor that does not fail. It SHALL NOT move a check.
Every program SHALL print, fail and exit the same with and without the analysis, at `-O0`, at `-O2` and
on nzcg: a failing program fails at the same index, the same position and with the same diagnostic.

#### Scenario: An index at the length still fails
- **WHEN** `toolchain/commands/tests/range/atlen.nz` (a loop to 6 over an array of 5) is built at `-O2`
  with and without the analysis, on nzcg with and without it, and at `-O0`
- **THEN** all five print the same lines and fail with `N0405` (index 5, length 5) at the same position

#### Scenario: Overflow at the largest and least Int still fails
- **WHEN** `wrap.nz` (an addition from eight below the largest `Int`) and `minimum.nz` (a subtraction
  from two above the least) are built so
- **THEN** each fails with `N0400` on the same turn as without the analysis

#### Scenario: A length changed by a call keeps its check
- **WHEN** `sequence.nz` takes values off a sequence inside the loop that indexes it
- **THEN** the check stays and fails with index 3, length 3, as without the analysis

### Requirement: Provable checks are removed
In a loop counted over a fixed array, or over a sequence's length with nothing written to memory in the
loop, the analysis SHALL remove the index checks and the counters' overflow checks.

#### Scenario: n-body's loops
- **WHEN** `bench/compare/nazm/nbody.nz` is built at `-O2` with nzcg, or with LLVM and `--range-hoist`
- **THEN** no index check and no overflow-checked operation is left in `energy` and `advance`

### Requirement: The seed's text at -O0
`nazm build` at `-O0`, on the LLVM backend without `--range-hoist`, and any build with `--no-range-hoist`, SHALL write every unit as it did before
this change.

#### Scenario: -O0 is untouched
- **WHEN** a program is built at `-O0` with and without `--no-range-hoist`
- **THEN** every unit's text is the same, byte for byte
