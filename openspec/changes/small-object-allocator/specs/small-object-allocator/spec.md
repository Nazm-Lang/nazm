## ADDED Requirements

### Requirement: A box is one block
A compiled `Box[T]`, except one of a record laid out field by field, SHALL be a single allocation of
`8 + size(T)` bytes holding its reference count and its value, and SHALL behave exactly as before:
the same output, failures, exit status and memory report on every backend.

#### Scenario: A deep chain of boxes is freed
- **WHEN** a program builds a list of a million nodes linked by `Box` and drops it
- **THEN** it is freed without exhausting the stack, and the memory report shows every sequence reclaimed

#### Scenario: Boxes compare by what they hold
- **WHEN** two different boxes holding equal values are compared with `==`
- **THEN** the result is `true`, as before

### Requirement: Small objects need no header
In a hosted program built with no heap limit that calls no C, a box of up to 256 bytes SHALL be
allocated from a per-thread free list of its size class without a per-block header, and a thread
of a program with more than one thread SHALL keep at most two batches of freed blocks per class.

#### Scenario: Built without a heap limit
- **WHEN** a box program is built without `--heap-limit` and run with `NAZM_MEMORY_REPORT=1`
- **THEN** its output, status and memory report equal the seed's build of the same program

### Requirement: The heap limit is unchanged
Under a heap limit, every byte a box holds SHALL be reserved through the counted heap before it
exists, and an allocation past the limit SHALL stop the program with `N0406` and status 2, as before.

#### Scenario: A box past the limit
- **WHEN** a program built with `--heap-limit 256M` allocates boxes without bound
- **THEN** it stops with `error[N0406]` naming the limit, status 2

### Requirement: The runtime revision says so
The toolchain's runtime ABI revision SHALL be 52 wherever the toolchain states it (object keys, the
runtime digest, `capabilities`, `reload --check`), and `docs/user/stability.md` SHALL say what 52 is.

#### Scenario: A runtime artifact of revision 51
- **WHEN** an object or runtime built under revision 51 is in the cache
- **THEN** a build under 52 does not find it under its key and makes its own
