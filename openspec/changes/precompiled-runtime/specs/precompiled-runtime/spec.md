## ADDED Requirements

### Requirement: Shared runtime units are linked from a shipped store when it holds exactly them
`nazm build` SHALL, for a shared runtime unit that neither the project's nor the user's object store holds,
look the unit up in the toolchain's shipped store (`libexec/nazm/objects/`, or `NAZM_PRECOMPILED`), keyed by
the digest of the unit's text under the target, the compile arguments and the runtime's ABI, and SHALL
link the object found instead of compiling the unit.

#### Scenario: A unit the store holds is not compiled
- **WHEN** a program is built at `--opt-level 2` with a shipped store made for that level and that program's services
- **THEN** the executable is the same bytes as the build that compiled every unit, and the build report counts fewer units compiled

### Requirement: A unit that is not exactly the one shipped is compiled
`nazm build` SHALL compile, as it does without a store, every unit whose entry is missing, whose store is
missing, whose entry fails its digest, or that was made for another optimisation level, target or runtime.

#### Scenario: A changed entry
- **WHEN** one byte of a shipped object is changed
- **THEN** the build counts the entry as rejected, compiles that unit, and the executable is unchanged

#### Scenario: Another level
- **WHEN** a store made for `--opt-level 2` is offered to a `--opt-level 0` build
- **THEN** no unit comes from it

### Requirement: `--no-cache` reuses nothing
A build with `--no-cache` SHALL NOT use the shipped store.

### Requirement: The archive ships a store it has verified
`scripts/release-archive.sh --precompiled DIR` SHALL refuse a store whose manifest is not for the archive's
target, commit and build-input digest, or whose files are not the manifest's, and
`scripts/verify-selfbuild.sh` SHALL refuse an archive holding a precompiled unit `SELFBUILD.txt` does not list or whose digest differs.
